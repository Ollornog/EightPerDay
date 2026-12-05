#!/usr/bin/env bash
# Builds the image and starts it hardened (read-only, no capabilities) next to the database image of compose.yaml: it
# has to get healthy, keep the link for the first account out of its log, make that link at the console (docker exec),
# and serve the sign-in and that link with its CSP. This is
# also the acceptance test for updates of the base images and of the database image. A database moved from the previous
# major with scripts/upgrade-database.sh has to keep its rows and a one-time link made before the move.
#
#   scripts/check-image.sh        (docker; if the docker group is not active in the shell yet: sg docker -c scripts/check-image.sh)
set -euo pipefail
cd "$(dirname "$0")/.."

run="epd-check-$$"
image="$run:image"
net="$run-net"
db="$run-db"
app="$run-app"
volume="$run-vol"
# The major before the one compose.yaml names. Raise it with each new major, so the step people take is the one tested.
previous_database_image="postgres:18.7-alpine3.24@sha256:b6972e1115a4ff8eba5d7f7d19184926d1e16d7d1136ae1e1a7ebf286da0f015"

fail() {
    printf '✗ %s\n' "$1" >&2
    docker logs "$app" 2>&1 | tail -20 >&2 || true
    exit 1
}
cleanup() {
    docker rm -fv "$app" "$db" "$run-app-old" "$run-db-old" "$run-app-new" "$run-db-new" >/dev/null 2>&1 || true
    docker volume rm "$volume" >/dev/null 2>&1 || true
    [[ -z "${dumps:-}" ]] || rm -rf "$dumps"
    docker network rm "$net" >/dev/null 2>&1 || true
    docker rmi -f "$image" >/dev/null 2>&1 || true
}
trap cleanup EXIT

database_image="$(sed -n 's/^[[:space:]]*image:[[:space:]]*\(postgres:[^[:space:]]*\).*/\1/p' compose.yaml | head -1)"
[[ "$database_image" == postgres:*@sha256:* ]] || fail "compose.yaml names no pinned postgres image"
secret="$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')"

docker build --quiet -t "$image" . >/dev/null
docker network create "$net" >/dev/null
docker run -d --name "$db" --network "$net" -e POSTGRES_USER=eightperday -e POSTGRES_DB=eightperday \
    -e POSTGRES_PASSWORD="$secret" "$database_image" >/dev/null
docker run -d --name "$app" --network "$net" --read-only --cap-drop ALL --security-opt no-new-privileges \
    -e EIGHTPERDAY_DATABASE_URL="postgres://eightperday:$secret@$db/eightperday?sslmode=disable" \
    -e EIGHTPERDAY_ORIGIN=http://localhost:8080 -p 127.0.0.1::8080 "$image" >/dev/null

# The database starts first; the program waits for it, then its health check turns healthy. 120 tries of half a second.
for _ in $(seq 1 120); do
    [[ "$(docker inspect -f '{{.State.Health.Status}}' "$app")" == healthy ]] && break
    [[ "$(docker inspect -f '{{.State.Running}}' "$app")" == true ]] || fail "the container stopped"
    sleep 0.5
done
[[ "$(docker inspect -f '{{.State.Health.Status}}' "$app")" == healthy ]] || fail "the container does not get healthy"

port="$(docker port "$app" 8080/tcp | head -1 | sed 's/.*://')"
base="http://127.0.0.1:$port"
# The answers go into variables first: with pipefail, grep -q could end curl early and fail the pipe at random.
head="$(curl -fsSI "$base/login")" || fail "the sign-in does not answer"
grep -qi '^content-security-policy:' <<<"$head" || fail "the sign-in has no CSP"
logs="$(docker logs "$app" 2>&1)"
# Whoever reads the log must not find a link that makes them the administrator; the log only says how to make one.
[[ "$logs" != *'token='* ]] || fail "the log holds a one-time link"
[[ "$logs" == *'eightperday link --admin'* ]] || fail "the log does not say how to make the first account"
made="$(docker exec "$app" /eightperday link --admin)" || fail "the console makes no link for the first account"
pattern='http://localhost:8080/setup\?token=[A-Za-z0-9_-]+'
[[ "$made" =~ $pattern ]] || fail "the console printed no link for the first account"
link="${BASH_REMATCH[0]}"
setup="$(curl -fsS "$base${link#http://localhost:8080}")" || fail "the one-time link does not answer"
[[ "$setup" == *'data-setup'* ]] || fail "the one-time link does not show the setup"
user="$(docker inspect -f '{{.Config.User}}' "$image")"
[[ "$user" == 65532:65532 ]] || fail "the image runs as $user"

# Baseline of the running container: the base image has to bring what the program takes for granted. There is no shell
# and no network here; the files are read out with docker cp, the user from the process table of the running container.
# The program loads Europe/Berlin from the system (no time/tzdata embedded) and trusts the system CA bundle.
uids="$(docker top "$app" -eo pid,uid | tail -n +2 | awk '{print $2}' | tr -d ' ' | sort -u | tr '\n' ' ')"
[[ "$uids" == '65532 ' ]] || fail "the process does not run as 65532 only (uids: ${uids:-none})"
zone="$(docker cp "$app":/usr/share/zoneinfo/Europe/Berlin - 2>/dev/null | head -c 600 | tr -d '\0')" || true
[[ "$zone" == *TZif* ]] || fail "the image has no time zone data for Europe/Berlin (LoadLocation would fail)"
roots="$(docker cp "$app":/etc/ssl/certs/ca-certificates.crt - 2>/dev/null | head -c 20000 | tr -d '\0')" || true
[[ "$roots" == *'BEGIN CERTIFICATE'* ]] || fail "the image has no CA certificates (TLS to the identity provider would fail)"
echo "✓ image: healthy, read-only, without capabilities, no link in the log, the first link from the console, the sign-in with its CSP, process 65532, Berlin zone data, CA bundle"

# Upgrade from the previous major. The old cluster gets the schema and a one-time link from the program; after
# scripts/upgrade-database.sh the new cluster runs the same program, which has to open that link (so it reads the moved
# data, not a fresh database) on the new major. A second run has to refuse, the new cluster being there.
major() { docker run --rm --entrypoint sh "$1" -c 'echo "$PG_MAJOR"'; }
old_major="$(major "$previous_database_image")"
new_major="$(major "$database_image")"
[[ "$old_major" -lt "$new_major" ]] || fail "previous_database_image ($old_major) is not older than compose.yaml ($new_major)"
start_pair() { # <suffix> <database image>
    docker run -d --name "$run-db-$1" --network "$net" --network-alias "$run-pg" -v "$volume":/var/lib/postgresql \
        -e POSTGRES_USER=eightperday -e POSTGRES_DB=eightperday -e POSTGRES_PASSWORD="$secret" "$2" >/dev/null
    docker run -d --name "$run-app-$1" --network "$net" --read-only --cap-drop ALL --security-opt no-new-privileges \
        -e EIGHTPERDAY_DATABASE_URL="postgres://eightperday:$secret@$run-pg/eightperday?sslmode=disable" \
        -e EIGHTPERDAY_ORIGIN=http://localhost:8080 -p 127.0.0.1::8080 "$image" >/dev/null
    for _ in $(seq 1 120); do
        [[ "$(docker inspect -f '{{.State.Health.Status}}' "$run-app-$1")" == healthy ]] && return 0
        [[ "$(docker inspect -f '{{.State.Running}}' "$run-app-$1")" == true ]] || fail "the program stopped on $2"
        sleep 0.5
    done
    fail "the program does not get healthy on $2"
}
docker rm -fv "$app" "$db" >/dev/null
docker volume create "$volume" >/dev/null
start_pair old "$previous_database_image"
made="$(docker exec "$run-app-old" /eightperday link --admin)" || fail "no link on PostgreSQL $old_major"
[[ "$made" =~ $pattern ]] || fail "no link printed on PostgreSQL $old_major"
old_link="${BASH_REMATCH[0]}"
docker rm -f "$run-app-old" >/dev/null
docker stop "$run-db-old" >/dev/null
docker rm -v "$run-db-old" >/dev/null
dumps="$(mktemp -d)"   # the script leaves its dump in the directory it is called from
upgrade="$PWD/scripts/upgrade-database.sh"
(cd "$dumps" && POSTGRES_PASSWORD="$secret" "$upgrade" "$volume" "$previous_database_image" >/dev/null) \
    || fail "scripts/upgrade-database.sh failed from $old_major to $new_major"
ls "$dumps"/eightperday-pg"$old_major"-*.dump >/dev/null 2>&1 || fail "the upgrade left no dump behind"
if again="$(cd "$dumps" && POSTGRES_PASSWORD="$secret" "$upgrade" "$volume" "$previous_database_image" 2>&1)"; then
    fail "scripts/upgrade-database.sh ran again over an existing $new_major cluster"
fi
[[ "$again" == *"already holds a $new_major cluster"* ]] || fail "the second upgrade failed for another reason: $again"
start_pair new "$database_image"
version="$(docker exec "$run-db-new" psql -X -qAt -U eightperday -d eightperday -c 'show server_version_num')"
[[ "${version:0:${#new_major}}" == "$new_major" ]] || fail "the moved database runs on $version, not $new_major"
port="$(docker port "$run-app-new" 8080/tcp | head -1 | sed 's/.*://')"
setup="$(curl -fsS "http://127.0.0.1:$port${old_link#http://localhost:8080}")" \
    || fail "the link made on $old_major does not answer on $new_major"
[[ "$setup" == *'data-setup'* ]] || fail "the link made on $old_major is gone on $new_major (the data did not move)"
echo "✓ upgrade: PostgreSQL $old_major → $new_major keeps the rows and the link made before; a second run refuses"
