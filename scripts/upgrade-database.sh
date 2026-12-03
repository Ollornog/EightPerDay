#!/usr/bin/env bash
# Moves the database of compose.yaml to a new PostgreSQL major version (dump and restore).
#
# Since PostgreSQL 18 the image keeps its cluster in /var/lib/postgresql/<major>/docker. A new major on an existing volume
# refuses to start ("there appears to be PostgreSQL data in /var/lib/postgresql/18/docker"). This script dumps the old
# cluster with its own server version, restores it into a new cluster in the same volume and compares the rows of every
# table. The old cluster stays where it is; going back means only putting the old image back into compose.yaml.
#
#   docker compose stop
#   scripts/upgrade-database.sh <volume> [<old image>]     # the volume is <project>_db, see `docker volume ls`
#   docker compose up -d
#
# The new image is the one compose.yaml names. The old image defaults to postgres:<old major>-alpine. POSTGRES_PASSWORD
# comes from the environment or from the .env next to compose.yaml; POSTGRES_USER and POSTGRES_DB default to eightperday.
# The dump stays in the current directory (mode 0600) until it is removed by hand.
set -euo pipefail
here="$PWD"
cd "$(dirname "$0")/.."

fail() {
    printf '✗ %s\n' "$1" >&2
    exit 1
}

[[ "${1:-}" != -h && "${1:-}" != --help ]] || { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }
[[ $# -ge 1 && $# -le 2 && "$1" != -* ]] || fail "usage: scripts/upgrade-database.sh <volume> [<old image>]"
volume="$1"
old_image="${2:-}"

new_image="$(sed -n 's/^[[:space:]]*image:[[:space:]]*\(postgres:[^[:space:]]*\).*/\1/p' compose.yaml | head -1)"
[[ -n "$new_image" ]] || fail "compose.yaml names no postgres image"
user="${POSTGRES_USER:-eightperday}"
database="${POSTGRES_DB:-eightperday}"
if [[ -z "${POSTGRES_PASSWORD:-}" && -f .env ]]; then
    POSTGRES_PASSWORD="$(sed -n 's/^POSTGRES_PASSWORD=//p' .env | tail -1)"
    POSTGRES_PASSWORD="${POSTGRES_PASSWORD%\"}"
    POSTGRES_PASSWORD="${POSTGRES_PASSWORD#\"}"
fi
[[ -n "${POSTGRES_PASSWORD:-}" ]] || fail "POSTGRES_PASSWORD is neither set nor in .env"

docker volume inspect "$volume" >/dev/null 2>&1 || fail "there is no volume $volume"
[[ -z "$(docker ps -q --filter "volume=$volume")" ]] || fail "a running container uses $volume; stop it first (docker compose stop)"

major_of() {
    docker run --rm --entrypoint sh "$1" -c 'echo "$PG_MAJOR"'
}
new_major="$(major_of "$new_image")"
[[ "$new_major" =~ ^[0-9]+$ ]] || fail "$new_image names no major version"

# The clusters in the volume: one line per <major>/docker that holds a PG_VERSION.
clusters="$(docker run --rm --entrypoint sh -v "$volume":/v "$new_image" -c \
    'for f in /v/*/docker/PG_VERSION; do [ -f "$f" ] && cat "$f"; done; true')"
old_major=""
for m in $clusters; do
    [[ "$m" =~ ^[0-9]+$ && "$m" -lt "$new_major" ]] && { [[ -z "$old_major" || "$m" -gt "$old_major" ]] && old_major="$m"; }
done
[[ -n "$old_major" ]] || fail "$volume holds no cluster older than $new_major (found: ${clusters:-none})"
[[ -n "$old_image" ]] || old_image="postgres:$old_major-alpine"
[[ "$(major_of "$old_image")" == "$old_major" ]] || fail "$old_image is not PostgreSQL $old_major"

! grep -qx "$new_major" <<<"$clusters" || fail "$volume already holds a $new_major cluster; it was moved before, or move it aside first"

run="epd-upgrade-$$"
cleanup() {
    docker rm -fv "$run-old" "$run-new" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# Ready means reachable over TCP: during its first start the image runs a server on the socket only.
wait_ready() {
    for _ in $(seq 1 240); do
        docker exec -e PGPASSWORD="$POSTGRES_PASSWORD" "$1" pg_isready -q -h 127.0.0.1 -U "$user" -d "$database" && return 0
        [[ "$(docker inspect -f '{{.State.Running}}' "$1")" == true ]] || { docker logs "$1" 2>&1 | tail -20 >&2; fail "$1 stopped"; }
        sleep 0.5
    done
    fail "$1 does not get ready"
}
# Exact row count per table, the same query on both sides.
rows() {
    docker exec -e PGPASSWORD="$POSTGRES_PASSWORD" "$1" psql -X -qAt -v ON_ERROR_STOP=1 -h 127.0.0.1 -U "$user" -d "$database" -c "
        select n.nspname || '.' || c.relname || ' ' ||
               (xpath('/row/n/text()', query_to_xml(format('select count(*) as n from %I.%I', n.nspname, c.relname), false, true, '')))[1]::text
        from pg_class c join pg_namespace n on n.oid = c.relnamespace
        where c.relkind in ('r', 'p') and n.nspname not in ('pg_catalog', 'information_schema') and n.nspname not like 'pg_toast%'
        order by 1"
}

dump="$here/$database-pg$old_major-$(date -u +%Y%m%dT%H%M%SZ).dump"
echo "• dumping the $old_major cluster with $old_image"
docker run -d --name "$run-old" -v "$volume":/var/lib/postgresql -e POSTGRES_PASSWORD="$POSTGRES_PASSWORD" "$old_image" >/dev/null
wait_ready "$run-old"
before="$(rows "$run-old")"
(umask 077 && docker exec -e PGPASSWORD="$POSTGRES_PASSWORD" "$run-old" \
    pg_dump -Fc -h 127.0.0.1 -U "$user" -d "$database" >"$dump")
docker stop "$run-old" >/dev/null

echo "• restoring into a new $new_major cluster with $new_image"
# Mounted elsewhere with PGDATA named, the image creates the new cluster in its place instead of refusing over the old
# one; after that it starts from /var/lib/postgresql/$new_major/docker as usual.
docker run -d --name "$run-new" -v "$volume":/mnt/volume -e PGDATA="/mnt/volume/$new_major/docker" \
    -e POSTGRES_USER="$user" -e POSTGRES_DB="$database" -e POSTGRES_PASSWORD="$POSTGRES_PASSWORD" "$new_image" >/dev/null
wait_ready "$run-new"
docker exec -i -e PGPASSWORD="$POSTGRES_PASSWORD" "$run-new" \
    pg_restore --exit-on-error --single-transaction -h 127.0.0.1 -U "$user" -d "$database" <"$dump"
docker exec -e PGPASSWORD="$POSTGRES_PASSWORD" "$run-new" psql -X -q -h 127.0.0.1 -U "$user" -d "$database" -c ANALYZE
after="$(rows "$run-new")"
docker stop "$run-new" >/dev/null
[[ -n "$before" && "$before" == "$after" ]] || {
    diff <(echo "$before") <(echo "$after") >&2 || true
    fail "the rows differ between $old_major and $new_major; compose.yaml can go back to $old_image, the old cluster is untouched"
}

echo "✓ $(wc -l <<<"$after") tables with the same rows in PostgreSQL $new_major. Start with: docker compose up -d"
echo "  Going back: the $old_major cluster stays in $old_major/docker of $volume; put $old_image back into compose.yaml."
echo "  Once all is well, remove the dump $dump and the old cluster:"
echo "  docker run --rm -v $volume:/v $new_image rm -rf /v/$old_major"
