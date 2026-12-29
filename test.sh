#!/usr/bin/env bash
# Starts the image, logs in, restarts it on the same data and logs in again. Usage: test.sh IMAGE
set -euo pipefail

image=$1
url=http://localhost:18080
jar=$(mktemp)
trap 'docker logs grocy-test 2>&1 | tail -40; docker rm -f grocy-test >/dev/null; docker volume rm grocy-test >/dev/null; rm -f "$jar"' EXIT

start() {
    docker rm -f grocy-test >/dev/null 2>&1 || true
    docker run -d --name grocy-test -p 18080:8080 -v grocy-test:/config "$image" >/dev/null
    # The first request to / creates or upgrades the database
    curl -fsSL -o /dev/null --retry 20 --retry-delay 2 --retry-all-errors "$url/"
}

login() {
    : > "$jar"
    curl -fsS -o /dev/null -c "$jar" --data-urlencode username=admin --data-urlencode password=admin "$url/login"
    page=$(curl -fsS -b "$jar" -w '\n%{http_code}' "$url/stockoverview")
    [ "$(tail -n1 <<<"$page")" = 200 ] || { echo "Stock page didn't load after login" >&2; exit 1; }
}

start; login
echo "ok: fresh start and login"

docker exec grocy-test test -s /config/data/grocy.db
docker exec grocy-test sh -c 'echo 0.0.0 > /config/data/.image-version'
start; login
docker exec grocy-test sh -c 'test -s /config/data/backups/grocy-before-*.db'
echo "ok: restart on existing data, database copy made"

[ "$(docker exec grocy-test id -u)" != 0 ]
echo "ok: not running as root"

# Without a login this has to redirect (302), and data must never be served
[ "$(curl -s -o /dev/null -w '%{http_code}' "$url/stockoverview")" = 302 ]
[ "$(curl -s -o /dev/null -w '%{http_code}' "$url/data/grocy.db")" != 200 ]
echo "ok: login is enforced"
