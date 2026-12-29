# Unofficial Grocy image, built from Grocy's official release zip.
# Debian based, because Grocy needs a SQLite version that isn't bleeding edge.
# Dependabot keeps this line current. Stay on PHP 8.5 until Grocy supports newer.
FROM php:8.5.14-apache-trixie

# Both are passed in by the workflow
ARG GROCY_VERSION
ARG GROCY_SHA256

# PHP extensions Grocy needs that the base image lacks (ldap is only for LDAP logins).
# Build tools are removed again, only the libraries the extensions link to are kept.
RUN set -eux; \
    savedAptMark="$(apt-mark showmanual)"; \
    apt-get update; \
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
COPY --chmod=755 entrypoint.sh /usr/local/bin/grocy-entrypoint
RUN set -eux; \
    mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"; \
    echo 'Listen 8080' > /etc/apache2/ports.conf; \
    a2enmod rewrite

ENV GROCY_DATAPATH=/config/data
WORKDIR /app/www
USER www-data
EXPOSE 8080
VOLUME /config
ENTRYPOINT ["grocy-entrypoint"]
CMD ["apache2-foreground"]

LABEL org.opencontainers.image.title="Grocy (unofficial)" \
      org.opencontainers.image.source="https://github.com/upmcplanetracker/grocy-image" \
      org.opencontainers.image.version="${GROCY_VERSION}" \
      org.opencontainers.image.licenses="MIT"
