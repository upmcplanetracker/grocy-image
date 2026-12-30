# Unofficial Grocy image, built from Grocy's official release zip.
# Debian based, because Grocy needs a SQLite version that isn't bleeding edge.
# Dependabot keeps this line current. Stay on PHP 8.5 until Grocy supports newer.
FROM php:8.5.14-apache-trixie

# All passed in by the workflow. IMAGE_VERSION is the file VERSION, the version of this repository.
ARG GROCY_VERSION
ARG GROCY_SHA256
ARG IMAGE_VERSION=unknown

# PHP extensions Grocy needs that the base image lacks (ldap is only for LDAP logins).
# The upgrade adds Debian fixes the base image doesn't have yet. Build tools are removed again, including
# the compilers that come with the base image. Only the libraries the extensions link to are kept.
RUN set -eux; \
    savedAptMark="$(apt-mark showmanual | grep -vxE 'autoconf|dpkg-dev|file|g\+\+|gcc|libc6-dev|make|pkgconf|pkg-config|re2c')"; \
    apt-get update; \
    apt-get upgrade -y --no-install-recommends; \
    apt-get install -y --no-install-recommends \
        libfreetype-dev libicu-dev libjpeg62-turbo-dev libldap-dev libpng-dev libwebp-dev; \
    docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp; \
    docker-php-ext-install -j"$(nproc)" gd intl ldap; \
    apt-mark auto '.*' > /dev/null; \
    apt-mark manual $savedAptMark; \
    find "$(php-config --extension-dir)" -name '*.so' -exec ldd '{}' ';' \
        | awk '/=>/ { so = $(NF-1); if (index(so, "/usr/local/") == 1) next; gsub("^/(usr/)?", "", so); print "*" so }' \
        | sort -u | xargs -r dpkg-query --search | cut -d: -f1 | sort -u \
        | xargs -r apt-mark manual; \
    apt-get purge -y --auto-remove -o APT::AutoRemove::RecommendsImportant=false; \
    rm -rf /var/lib/apt/lists/*; \
    if command -v gcc || command -v make; then exit 1; fi; \
    php -r 'foreach (["fileinfo","pdo_sqlite","gd","ctype","intl","zlib","mbstring","ldap"] as $e) if (!extension_loaded($e)) { fwrite(STDERR, "missing $e\n"); exit(1); }'

# Grocy itself, checked against the checksum GitHub publishes for the release
RUN set -eux; \
    : "${GROCY_VERSION:?}" "${GROCY_SHA256:?}"; \
    apt-get update; \
    apt-get install -y --no-install-recommends unzip; \
    curl -fsSL -o /tmp/grocy.zip \
        "https://github.com/grocy/grocy/releases/download/v${GROCY_VERSION}/grocy_${GROCY_VERSION}.zip"; \
    echo "${GROCY_SHA256}  /tmp/grocy.zip" | sha256sum -c -; \
    mkdir -p /app/www; \
    unzip -q /tmp/grocy.zip -d /app/www; \
    rm -rf /tmp/grocy.zip /app/www/update.sh; \
    apt-get purge -y --auto-remove unzip; \
    rm -rf /var/lib/apt/lists/*; \
    chmod -R a+rX /app/www; \
    install -d -o www-data -g www-data /config

COPY apache.conf /etc/apache2/sites-available/000-default.conf
COPY php.ini /usr/local/etc/php/conf.d/grocy.ini
COPY VERSION /app/image-version
COPY --chmod=755 entrypoint.sh /usr/local/bin/grocy-entrypoint
RUN set -eux; \
    mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"; \
    echo 'Listen 8080' > /etc/apache2/ports.conf; \
    a2dismod -f alias autoindex status; \
    a2enmod headers rewrite; \
    find / -xdev -type f -perm /6000 -exec chmod a-s {} +

# Apache's own files go to /tmp, so that and /config are the only places that have to be writable
ENV GROCY_DATAPATH=/config/data \
    APACHE_RUN_DIR=/tmp/apache2 \
    APACHE_LOCK_DIR=/tmp/apache2 \
    APACHE_PID_FILE=/tmp/apache2/apache2.pid
WORKDIR /app/www
USER www-data
EXPOSE 8080
VOLUME /config
# Opening / also makes Grocy upgrade its database. Twice, because the first request after an update only empties the cache.
HEALTHCHECK --interval=1m --timeout=30s --start-period=1m --start-interval=5s \
    CMD for i in 1 2; do code=$(curl -s -A grocy-healthcheck -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/); done; \
        [ "$code" -ge 200 ] && [ "$code" -lt 500 ]
ENTRYPOINT ["grocy-entrypoint"]
CMD ["apache2-foreground"]

LABEL org.opencontainers.image.title="Grocy (unofficial)" \
      org.opencontainers.image.source="https://github.com/upmcplanetracker/grocy-image" \
      org.opencontainers.image.version="${GROCY_VERSION}" \
      io.github.upmcplanetracker.grocy-image.version="${IMAGE_VERSION}" \
      org.opencontainers.image.licenses="MIT"
