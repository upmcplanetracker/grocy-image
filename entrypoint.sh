#!/bin/sh
# Prepares /config on start, then hands over to Apache.
set -eu

data=$GROCY_DATAPATH
version=$(php -r 'echo json_decode(file_get_contents("/app/www/version.json"))->Version;')

if ! mkdir -p "$data/plugins" "$data/viewcache" "$data/backups" || ! [ -w "$data" ]; then
    echo "Can't write to $data. The folder has to belong to the user this container runs as (uid $(id -u))." >&2
    exit 1
fi

[ -e "$data/config.php" ] || cp /app/www/config-dist.php "$data/config.php"

# Grocy upgrades its database by itself, and that can't be undone. Keep a copy from before each new version.
previous=$(cat "$data/.image-version" 2>/dev/null || echo unknown)
if [ "$previous" != "$version" ]; then
    if [ -s "$data/grocy.db" ]; then
        cp -p "$data/grocy.db" "$data/backups/grocy-before-$version.db"
        echo "Saved a copy of the database to $data/backups/grocy-before-$version.db"
    fi
    echo "$version" > "$data/.image-version"
fi

echo "Starting Grocy $version"
exec docker-php-entrypoint "$@"
