#!/usr/bin/env bash
# Starts the image the way compose.yaml does, logs in, restarts it on the same data and logs in again,
# then checks the security settings. Usage: test.sh IMAGE
set -euo pipefail
cd "$(dirname "$0")"

image=$1
url=http://localhost:18080
tmp=$(mktemp -d)
jar=$tmp/cookies
compose=(docker compose -p grocy-test -f compose.yaml -f "$tmp/test.yaml")
trap 'docker logs grocy-test 2>&1 | tail -40; "${compose[@]}" down -v >/dev/null 2>&1; rm -rf "$tmp"' EXIT

# start [UID:GID]: recreates the container, optionally as another user than the image's own
start() {
    local user=${1:-33:33}
    cat > "$tmp/test.yaml" <<YAML
services:
  grocy:
    image: $image
    container_name: grocy-test
    ports: !override ["127.0.0.1:18080:8080"]
    environment: {TZ: Asia/Tokyo}
    user: "$user"
volumes:
  grocy: {name: grocy-test}
YAML
    "${compose[@]}" up -d --force-recreate --pull never --quiet-pull
    # The first request to / creates or upgrades the database
    curl -fsSL -o /dev/null --retry 20 --retry-delay 2 --retry-all-errors "$url/"
}

login() {
    : > "$jar"
    curl -fsS -o /dev/null -c "$jar" --data-urlencode username=admin --data-urlencode password=admin "$url/login"
    page=$(curl -fsS -b "$jar" -w '\n%{http_code}' "$url/stockoverview")
    [ "$(tail -n1 <<<"$page")" = 200 ] || { echo "Stock page didn't load after login" >&2; exit 1; }
}

status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

start; login
echo "ok: fresh start and login, with a read-only root and no capabilities"

docker exec grocy-test test -s /config/data/grocy.db
docker exec grocy-test sh -c 'echo 0.0.0 > /config/data/.image-version'
start; login
docker exec grocy-test php -r '$copy = new SQLite3(glob("/config/data/backups/grocy-before-*.db")[0], SQLITE3_OPEN_READONLY);
    exit($copy->querySingle("SELECT COUNT(*) FROM users") > 0 ? 0 : 1);'
echo "ok: restart on existing data, database copy made"

weekly() { docker exec grocy-test sh -c 'cd /config/data/backups && ls grocy-weekly-*.db' | tr '\n' ' '; }
today=$(docker exec grocy-test date +%Y-%m-%d)
[ "$(weekly)" = "grocy-weekly-$today.db " ]
docker exec grocy-test sh -c 'cd /config/data/backups && mv grocy-weekly-*.db grocy-weekly-2020-01-09.db &&
    for day in 1 2 3 4 5 6 7 8; do cp grocy-weekly-2020-01-09.db grocy-weekly-2020-01-0$day.db; done &&
    touch -d "8 days ago" grocy-weekly-*.db'
start
[ "$(weekly)" = "$(printf 'grocy-weekly-2020-01-0%s.db ' 3 4 5 6 7 8 9)grocy-weekly-$today.db " ]
docker exec grocy-test php -r '$copy = new SQLite3($argv[1], SQLITE3_OPEN_READONLY);
    exit($copy->querySingle("SELECT COUNT(*) FROM users") > 0 ? 0 : 1);' "/config/data/backups/grocy-weekly-$today.db"
grep -qF "(image $(cat VERSION))" <<<"$(docker logs grocy-test 2>&1)"
echo "ok: weekly database copies, the newest 8 are kept"

[ "$(docker exec grocy-test id -u)" != 0 ]
[ -z "$(docker exec grocy-test sh -c 'command -v gcc make; find / -xdev -type f -perm /6000 2>/dev/null')" ]
echo "ok: not running as root, no compilers, no setuid files"

# Without a login this has to redirect (302), and data must never be served
[ "$(status "$url/stockoverview")" = 302 ]
[ "$(status "$url/data/grocy.db")" != 200 ]
echo "ok: login is enforced"

[ "$(curl -fsS -b "$jar" "$url/api/system/time" | jq -r .timezone)" = Asia/Tokyo ]
echo "ok: TZ is used"

headers=$(curl -sI "$url/login")
grep -qi '^x-frame-options: sameorigin' <<<"$headers"
grep -qi '^x-content-type-options: nosniff' <<<"$headers"
headers=$(curl -s -o /dev/null -D- -H 'X-Forwarded-Proto: https' --data-urlencode username=admin --data-urlencode password=admin "$url/login")
grep -qi '^set-cookie:.*; secure' <<<"$headers"
echo "ok: security headers and HTTPS cookie"

file=$url/api/files/userfiles/$(printf test.html | base64)
curl -fsS -b "$jar" -T <(echo '<script>alert(1)</script>') -H 'Content-Type: application/octet-stream' "$file"
headers=$(curl -fsS -b "$jar" -o /dev/null -D- "$file")
grep -qi "^content-security-policy: script-src 'none'" <<<"$headers"
head -c 70000000 /dev/zero > "$tmp/big"
[ "$(status -b "$jar" -T "$tmp/big" "$url/api/files/userfiles/$(printf big.bin | base64)")" = 413 ]
echo "ok: no scripts in uploaded files, uploads over 64 MB refused"

curl -s -o /dev/null "$url/api/system/info?GROCY-API-KEY=topsecret"
logs=$(docker logs grocy-test 2>&1)
grep -q /api/system/info <<<"$logs"
! grep -q topsecret <<<"$logs" || { echo "API key ended up in the log" >&2; exit 1; }
echo "ok: API keys stay out of the log"

for _ in {1..30}; do
    health=$(docker inspect -f '{{.State.Health.Status}}' grocy-test)
    [ "$health" != healthy ] || break
    sleep 2
done
[ "$health" = healthy ]
echo "ok: health check"

# Someone coming from linuxserver/grocy keeps their own user (PUID and PGID)
docker run --rm -u 0 -v grocy-test:/config --entrypoint chown "$image" -R 1000:1000 /config
start 1000:1000; login
[ "$(docker exec grocy-test id -u)" = 1000 ]
echo "ok: runs as another user"
