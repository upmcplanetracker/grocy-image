#!/bin/sh
# Prepares /config on start, then hands over to Apache.
set -eu

# The database holds password hashes and API keys, config.php can hold an LDAP password.
# New files are for this container's user only.
umask 077

data=$GROCY_DATAPATH
version=$(php -r 'echo json_decode(file_get_contents("/app/www/version.json"))->Version;')

# Stops with an explanation if something in the data folder isn't writable.
need_writable() {
    [ -w "$1" ] && return
    echo "Can't write to $1. It has to belong to the user this container runs as (uid $(id -u))." >&2
    echo "How to fix that: https://github.com/upmcplanetracker/grocy-image/blob/main/CONFIGURATION.md#file-ownership" >&2
    exit 1
}

mkdir -p "$data/plugins" "$data/viewcache" "$data/backups" || need_writable "$data"
[ -e "$data/config.php" ] || cp /app/www/config-dist.php "$data/config.php" || need_writable "$data"
for f in "$data" "$data/viewcache" "$data/backups" "$data/storage" "$data/grocy.db"; do
    [ ! -e "$f" ] || need_writable "$f"
done

# Grocy 4.7 renamed its login classes, and refuses to start with the old names
if [ -z "${GROCY_AUTH_CLASS:-}" ] && grep -Eq '^[[:space:]]*Setting\(.AUTH_CLASS., *.Grocy\\+Middleware\\+[A-Za-z]+AuthMiddleware' "$data/config.php"; then
    printf '%s\n' "AUTH_CLASS in $data/config.php has a name from before Grocy 4.7, so Grocy will only show an error." \
        'In that line, change Grocy\Middleware\ to Grocy\Middleware\Auth\ and restart.' >&2
fi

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
