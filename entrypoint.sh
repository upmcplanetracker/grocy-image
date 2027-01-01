#!/bin/sh
# Prepares /config on start, then hands over to Apache.
set -eu

# The database holds password hashes and API keys, config.php can hold an LDAP password.
# New files are for this container's user only.
umask 077

data=$GROCY_DATAPATH
version=$(php -r 'echo json_decode(file_get_contents("/app/www/version.json"))->Version;')
image_version=$(cat /app/image-version)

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
    php -r '$from = new SQLite3($argv[1]); $from->busyTimeout(10000); $to = new SQLite3($argv[2]);
            exit($from->backup($to) ? 0 : 1);' \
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

# How many weekly copies of the database to keep. 0: make none.
keep=${BACKUP_KEEP:-8}
case $keep in
    # 08 counts as a mistake too: sh takes a number with a leading zero for octal, and no copy was ever deleted
    *[!0-9]* | ????* | 0?*)
        echo "BACKUP_KEEP has to be a number from 0 to 999, not '$keep'. Keeping 8 weekly copies." >&2
        keep=8 ;;
esac

# Copies the database if the last weekly copy is 7 days old, and deletes the oldest ones. Only the database:
# pictures and other uploads are in storage.
weekly_copy() {
    [ "$keep" -gt 0 ] && [ -s "$data/grocy.db" ] || return 0
    # Half an hour less, or it would move a little later every week
    [ -z "$(find "$data/backups" -name 'grocy-weekly-*.db' -mmin -$((7 * 24 * 60 - 30)))" ] || return 0
    copy=$data/backups/grocy-weekly-$(date +%Y-%m-%d).db
    if ! copy_database "$data/grocy.db" "$copy"; then
        echo "Couldn't make the weekly copy of the database, trying again in an hour. Is the disk full, or the database damaged?" >&2
        return 1
    fi
    # shellcheck disable=SC2016  # PHP variables
    if ! php -r '$db = new SQLite3($argv[1], SQLITE3_OPEN_READONLY); exit($db->querySingle("PRAGMA quick_check") === "ok" ? 0 : 1);' "$copy"; then
        # Don't let copies of a damaged database push out the good ones
        echo "The database is damaged. The older copies in $data/backups are kept." >&2
        return 1
    fi
    echo "Saved the weekly copy of the database to $copy"
    # The date in the name sorts them
    find "$data/backups" -name 'grocy-weekly-*.db' | sort -r | tail -n "+$((keep + 1))" |
        while IFS= read -r old; do rm -f "$old"; done
}

# Before Grocy starts, so it can't be in the middle of upgrading the database. Then a look every hour.
weekly_copy || true
if [ "$keep" -gt 0 ]; then
    while sleep 3600; do weekly_copy || true; done &
fi

echo "Starting Grocy $version (image $image_version)"
exec docker-php-entrypoint "$@"
