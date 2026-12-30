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

# "exit 1" is for other reasons, such as a full disk. mkdir and cp have said which.
mkdir -p "$data/plugins" "$data/viewcache" "$data/backups" || { need_writable "$data"; exit 1; }
if [ ! -e "$data/config.php" ]; then
    # In two steps, so a full disk can't leave half a config.php that is then kept
    { cp /app/www/config-dist.php "$data/config.php.part" && mv "$data/config.php.part" "$data/config.php"; } ||
        { need_writable "$data"; exit 1; }
fi
for f in "$data" "$data/viewcache" "$data/backups" "$data/storage" "$data/grocy.db"; do
    [ ! -e "$f" ] || need_writable "$f"
done

# Grocy 4.7 renamed its login classes, and refuses to start with the old names
if [ -z "${GROCY_AUTH_CLASS:-}" ] && grep -Eq '^[[:space:]]*Setting\(.AUTH_CLASS., *.Grocy\\+Middleware\\+[A-Za-z]+AuthMiddleware' "$data/config.php"; then
    printf '%s\n' "AUTH_CLASS in $data/config.php has a name from before Grocy 4.7, so Grocy will only show an error." \
        'In that line, change Grocy\Middleware\ to Grocy\Middleware\Auth\ and restart.' >&2
fi

# Copies the database $1 to $2. Not with cp: after a power cut, half of the last change can be in the file, and
# what SQLite needs to undo it in grocy.db-journal. An unfinished copy never gets the final name.
copy_database() {
    rm -f "$2.part"
    # shellcheck disable=SC2016  # PHP variables
    php -r '$from = new SQLite3($argv[1]); $to = new SQLite3($argv[2]); exit($from->backup($to) ? 0 : 1);' \
        "$1" "$2.part" && mv "$2.part" "$2" && return
    rm -f "$2.part"
    return 1
}

# Grocy upgrades its database by itself, and that can't be undone. Keep a copy from before each new version.
previous=$(cat "$data/.image-version" 2>/dev/null || echo unknown)
if [ "$previous" != "$version" ]; then
    if [ -s "$data/grocy.db" ]; then
        copy_database "$data/grocy.db" "$data/backups/grocy-before-$version.db" || {
            echo "Couldn't copy $data/grocy.db to $data/backups, so Grocy $version doesn't start: it would change the database." >&2
            echo "Is the disk full, or the database damaged? The lines above may say more." >&2
            exit 1
        }
        echo "Saved a copy of the database to $data/backups/grocy-before-$version.db"
    fi
    echo "$version" > "$data/.image-version"
fi

echo "Starting Grocy $version"
exec docker-php-entrypoint "$@"
