# syntax=docker/dockerfile:1
#
# Production image for PNEHOMES AR: nginx + PHP-FPM in one container, running
# as the unprivileged www-data user. The same image runs the web app, the
# queue worker and the scheduler (see deploy/docker-compose.prod.yml).
#
#   docker build -t pnehomesar:local backend/
#
# Not for development: see the repository's root docker-compose.yml.

ARG PHP_VERSION=8.5
ARG NODE_VERSION=24
ARG GLTF_TRANSFORM_VERSION=4.5.1

FROM node:${NODE_VERSION}-slim AS node

# --- PHP dependencies, without development packages -------------------------
FROM serversideup/php:${PHP_VERSION}-cli AS vendor

# Build stage only; nothing here runs in production.
USER root
WORKDIR /app

COPY composer.json composer.lock ./
RUN composer install \
        --no-dev --no-scripts --no-autoloader \
        --no-interaction --no-progress --prefer-dist

COPY . .
RUN composer dump-autoload --no-dev --optimize --classmap-authoritative --no-scripts \
    && php artisan package:discover --ansi

# --- Dashboard assets -------------------------------------------------------
# The Vite build calls "php artisan wayfinder:generate" to write the typed
# route helpers, so this stage needs PHP and the vendor folder as well as Node.
FROM vendor AS assets

USER root
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && chown -R www-data:www-data /app
USER www-data

ENV APP_ENV=production \
    npm_config_cache=/tmp/npm

# Artisan needs some key to boot. This placeholder exists only for this one
# command in a build stage that is thrown away; the real key comes from
# deploy/.env when the container runs.
RUN npm ci --no-audit --no-fund \
    && APP_KEY=base64:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA= npm run build

# --- Final image ------------------------------------------------------------
FROM serversideup/php:${PHP_VERSION}-fpm-nginx

ARG GLTF_TRANSFORM_VERSION

USER root

# intl: number and date formatting. Node.js and glTF Transform: the queue
# worker makes phone-sized copies of uploaded models with it.
RUN install-php-extensions intl

COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && npm install --global --no-audit --no-fund "@gltf-transform/cli@${GLTF_TRANSFORM_VERSION}" \
    && npm cache clean --force \
    && rm -rf /root/.npm

# KTX-Software: compresses textures for the HD copy.
COPY docker/install-ktx.sh /usr/local/bin/install-ktx
RUN install-ktx && rm /usr/local/bin/install-ktx

# nginx inside the container: the internal location that sends model files.
COPY --chown=www-data:www-data docker/prod/nginx-models.conf /etc/nginx/server-opts.d/models.conf

USER www-data

COPY --chown=www-data:www-data --from=vendor /app /var/www/html
COPY --chown=www-data:www-data --from=assets /app/public/build /var/www/html/public/build

# Created here, owned by www-data, so that named volumes mounted on them
# start with the right owner.
RUN mkdir -p storage/app/models storage/app/chunks \
        storage/framework/cache storage/framework/sessions storage/framework/views \
        storage/logs bootstrap/cache \
    && rm -rf node_modules tests e2e docker .env .env.example

ENV APP_ENV=production \
    APP_DEBUG=false \
    LOG_CHANNEL=stderr \
    # Requests arrive from the host's nginx, not from Cloudflare (the base
    # image's default). Laravel itself decides which proxy to trust.
    TRUSTED_PROXY=off \
    SSL_MODE=off \
    # Laravel's own health route: fails if the application cannot boot.
    HEALTHCHECK_PATH=/up \
    PHP_OPCACHE_ENABLE=1 \
    # Uploads arrive in chunks of at most 16 MB.
    NGINX_CLIENT_MAX_BODY_SIZE=32M \
    PHP_POST_MAX_SIZE=32M \
    PHP_UPLOAD_MAX_FILE_SIZE=32M \
    # nginx sends model files; PHP only authorises (config/uploads.php).
    UPLOAD_ACCEL_REDIRECT=true \
    OPTIMIZER_BINARY=gltf-transform
