#!/usr/bin/env bash
# The gate before every push and merge: repository hygiene, the licenses shipped with the binary, then the Go part
# (gofmt, tidy, vet, staticcheck, govulncheck, tests with the race detector), the browser test and the residue check.
#
#   scripts/check.sh            everything
#   scripts/check.sh --fast     without govulncheck and the race detector (short loop while building)
#
# Repeatable: no state stays behind.
set -euo pipefail
cd "$(dirname "$0")/.."

FAST=0
[[ "${1:-}" == "--fast" ]] && FAST=1

step() { printf '\n\033[1m▸ %s\033[0m\n' "$1"; }
fail() { printf '\n\033[31m✗ %s\033[0m\n' "$1" >&2; exit 1; }

PY="$(command -v python3 || true)"
[[ -n "$PY" ]] || fail "python3 is missing (needed for the hygiene base)"
export PYTHONDONTWRITEBYTECODE=1

# Text fast path (kit): a text-only change runs just the hygiene including the text checks.
if grund="$(scripts/_nur_text.sh)"; then
    step "$grund"
    "$PY" tests/test_repo.py || fail "repository hygiene"
    exit 0
fi
step "$grund"

# Unused dependencies (kit 0.73.0, PO 2026-11-27): the app carries only what it uses. Allow list with reasons:
# .github/abhaengigkeiten.json. Fetches pinned tools (deptry, cargo-machete), so it runs here, not in the hook.
step "Unused dependencies (kit, scripts/_abhaengigkeiten.py)"
"$PY" scripts/_abhaengigkeiten.py || fail "unused dependencies (scripts/_abhaengigkeiten.py)"

step "Repository hygiene (kit)"
"$PY" tests/test_repo.py || fail "repository hygiene"

if command -v shellcheck >/dev/null; then
    step "shellcheck"
    shellcheck scripts/*.sh || fail "shellcheck"
fi

step "Third-party licenses in the binary"
scripts/third-party-licenses.sh --check || fail "third-party licenses"

# The Go tests run against the postgres image that compose.yaml pins (the major production runs), not against whatever the
# runner has installed: internal/pgtest fails on any other major. Without docker (or with EIGHTPERDAY_TEST_PG_URL set by
# hand) pgtest falls back to local server binaries, which then have to be that very major.
if [[ -z "${EIGHTPERDAY_TEST_PG_URL:-}" ]] && command -v docker >/dev/null && docker info >/dev/null 2>&1; then
    step "Test database (image of compose.yaml)"
    pg_image="$(sed -n 's/^[[:space:]]*image:[[:space:]]*\(postgres:[^[:space:]]*\).*/\1/p' compose.yaml | head -1)"
    [[ "$pg_image" == postgres:*@sha256:* ]] || fail "compose.yaml names no pinned postgres image"
    pg_name="epd-test-pg-$$"
    trap 'docker rm -fv "$pg_name" >/dev/null 2>&1 || true' EXIT
    docker run -d --rm --name "$pg_name" -e POSTGRES_USER=eightperday -e POSTGRES_PASSWORD=test \
        --tmpfs /var/lib/postgresql -p 127.0.0.1::5432 "$pg_image" -c fsync=off -c max_connections=300 >/dev/null \
        || fail "start the test database"
    for _ in $(seq 1 120); do
        docker exec "$pg_name" pg_isready -h 127.0.0.1 -U eightperday >/dev/null 2>&1 && break
        sleep 0.5
    done
    docker exec "$pg_name" pg_isready -h 127.0.0.1 -U eightperday >/dev/null 2>&1 || fail "the test database does not come up"
    pg_port="$(docker port "$pg_name" 5432/tcp | head -1 | sed 's/.*://')"
    export EIGHTPERDAY_TEST_PG_URL="postgres://eightperday:test@127.0.0.1:$pg_port/postgres?sslmode=disable"
fi

# The browser test sits behind a tag, so it also has to pass vet and staticcheck explicitly.
export GO_PRUEF_TAGS="browser"
if [[ $FAST -eq 1 ]]; then
    scripts/_go_check.sh --fast
else
    scripts/_go_check.sh
fi

# A real Chrome on the screen of a phone. A missing Chrome fails: a skipped browser test is not a green one.
step "Browser test (phone, touch, passkeys)"
go test -count=1 -tags browser ./web/browsertest/ || fail "browser test"

step "Residue check"
rc=0
scripts/_residue_check.sh check || rc=$?
case "$rc" in
    0) : ;;
    2) printf '\033[33m! residue undecidable (working tree was already modified)\033[0m\n' ;;
    *) fail "residue check" ;;
esac

printf '\n\033[32m✓ all green\033[0m\n'
