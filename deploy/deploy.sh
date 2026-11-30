#!/usr/bin/env bash
#
# Build and start (or update) the PNEHOMES AR production stack.
# Run on the server, from anywhere inside the repository:
#
#   ./deploy/deploy.sh              build the current code and start or update
#   ./deploy/deploy.sh key          print a new APP_KEY for deploy/.env
#   ./deploy/deploy.sh status       show containers and their health
#   ./deploy/deploy.sh backup       dump the database and archive model files
#   ./deploy/deploy.sh rollback TAG start a previously built image again
#   ./deploy/deploy.sh releases     list the images that can be rolled back to
#
# Safe to run again at any time. It never touches the host's nginx,
# certificates, or any other site on this machine.
#
# FORCE=1 ./deploy/deploy.sh        deploy even while a model is processing

set -euo pipefail

DEPLOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$DEPLOY_DIR")"
ENV_FILE="$DEPLOY_DIR/.env"
COMPOSE_FILE="$DEPLOY_DIR/docker-compose.prod.yml"
IMAGE="pnehomesar"

say()  { printf '\n==> %s\n' "$*"; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

dc() {
    docker compose --project-directory "$DEPLOY_DIR" -f "$COMPOSE_FILE" --env-file "$ENV_FILE" "$@"
}

# Read one value from deploy/.env without executing the file.
env_value() {
    local line
    line="$(grep -E "^$1=" "$ENV_FILE" | tail -n 1 || true)"
    line="${line#*=}"
    line="${line%\"}"; line="${line#\"}"
    printf '%s' "$line"
}

require_tools() {
    command -v docker >/dev/null 2>&1 || fail "Docker is not installed."
    docker compose version >/dev/null 2>&1 || fail "The Docker Compose plugin (docker compose) is not installed."
    docker info >/dev/null 2>&1 || fail "Cannot talk to Docker. Is it running, and may this user use it?"
}

require_env() {
    [ -f "$ENV_FILE" ] || fail "deploy/.env is missing. Create it:
    cp deploy/.env.production.example deploy/.env && chmod 600 deploy/.env
then fill in the REQUIRED values."

    local missing=()
    for name in APP_KEY APP_URL DB_DATABASE DB_USERNAME DB_PASSWORD ADMIN_EMAIL ADMIN_PASSWORD TRUSTED_PROXIES; do
        [ -n "$(env_value "$name")" ] || missing+=("$name")
    done
    [ "${#missing[@]}" -eq 0 ] || fail "These values are empty in deploy/.env: ${missing[*]}"

    [ "$(env_value APP_ENV)" = "production" ] || fail "APP_ENV must be 'production' in deploy/.env."
    [ "$(env_value APP_DEBUG)" = "false" ] || fail "APP_DEBUG must be 'false' in deploy/.env: debug pages show secrets."

    case "$(env_value APP_URL)" in
        https://*) ;;
        *) [ "${ALLOW_HTTP:-0}" = "1" ] || fail "APP_URL must start with https:// (set ALLOW_HTTP=1 only for a local trial)." ;;
    esac

    # The file holds passwords: nobody but its owner should read it.
    chmod 600 "$ENV_FILE" 2>/dev/null || true
}

app_port() { local port; port="$(env_value APP_PORT)"; printf '%s' "${port:-8080}"; }

release_tag() {
    if git -C "$ROOT_DIR" rev-parse --short=12 HEAD >/dev/null 2>&1; then
        local tag
        tag="$(git -C "$ROOT_DIR" rev-parse --short=12 HEAD)"
        # Uncommitted changes on the server would otherwise hide behind a commit's name.
        if [ -n "$(git -C "$ROOT_DIR" status --porcelain -- backend 2>/dev/null)" ]; then
            tag="$tag-dirty-$(date -u +%Y%m%d%H%M%S)"
        fi
        printf '%s' "$tag"
    else
        date -u +%Y%m%d%H%M%S
    fi
}

refuse_if_busy() {
    [ "${FORCE:-0}" = "1" ] && return 0
    # Nothing running yet (first deploy): nothing to interrupt.
    [ -n "$(dc ps --status running --quiet app 2>/dev/null)" ] || return 0

    if ! dc exec -T app php artisan uploads:busy; then
        fail "A model is being processed. Restarting now would fail that upload.
Wait until the dashboard no longer shows 'Processing', or run again with FORCE=1."
    fi
}

start_stack() {
    local tag="$1"

    say "Starting containers (image $IMAGE:$tag)"
    IMAGE_TAG="$tag" dc up -d --no-build --remove-orphans --wait --wait-timeout 300 \
        || { dc ps; fail "The stack did not become healthy. See: ./deploy/deploy.sh status   and   docker compose -f deploy/docker-compose.prod.yml --env-file deploy/.env logs --tail=100 app"; }

    # So that plain "docker compose" commands, which default to :latest,
    # refer to what is actually running.
    docker tag "$IMAGE:$tag" "$IMAGE:latest"
    printf '%s\n' "$tag" > "$DEPLOY_DIR/.release"

    say "Making sure the admin account exists"
    dc exec -T app php artisan db:seed --class='Database\Seeders\AdminSeeder' --force

    say "Checking the app answers on 127.0.0.1:$(app_port)"
    local ok=0
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        if curl --silent --fail --max-time 5 --output /dev/null "http://127.0.0.1:$(app_port)/up"; then ok=1; break; fi
        sleep 2
    done
    [ "$ok" = "1" ] || fail "The app did not answer on http://127.0.0.1:$(app_port)/up"

    dc ps
    say "Done. Release $tag is running."
    echo "Next: the post-deploy checklist in docs/DEPLOYMENT.md."
}

cmd_deploy() {
    require_tools
    require_env
    refuse_if_busy

    local previous tag
    previous="$(cat "$DEPLOY_DIR/.release" 2>/dev/null || true)"
    tag="$(release_tag)"

    say "Building image $IMAGE:$tag"
    IMAGE_TAG="$tag" dc build app

    start_stack "$tag"

    if [ -n "$previous" ] && [ "$previous" != "$tag" ]; then
        echo "To go back to the previous release:  ./deploy/deploy.sh rollback $previous"
    fi
}

cmd_rollback() {
    local tag="${1:-}"
    [ -n "$tag" ] || fail "Which release? See:  ./deploy/deploy.sh releases"
    require_tools
    require_env
    docker image inspect "$IMAGE:$tag" >/dev/null 2>&1 || fail "Image $IMAGE:$tag does not exist on this machine."
    refuse_if_busy

    echo "Note: database migrations are not undone by a rollback."
    start_stack "$tag"
}

cmd_releases() {
    require_tools
    echo "Running: $(cat "$DEPLOY_DIR/.release" 2>/dev/null || echo unknown)"
    docker images "$IMAGE" --format 'table {{.Tag}}\t{{.CreatedSince}}\t{{.Size}}'
}

cmd_key() {
    # 32 random bytes in the format Laravel expects. Needs no image.
    printf 'APP_KEY=base64:%s\n' "$(openssl rand -base64 32)"
}

cmd_status() {
    require_tools
    require_env
    dc ps
}

cmd_backup() {
    require_tools
    require_env

    local stamp target
    stamp="$(date -u +%Y%m%d-%H%M%S)"
    target="${BACKUP_DIR:-$DEPLOY_DIR/backups}/$stamp"
    mkdir -p "$target"
    chmod 700 "$(dirname "$target")" "$target"

    say "Dumping the database"
    # The variables are expanded inside the container, not here.
    # shellcheck disable=SC2016
    dc exec -T postgres sh -c 'pg_dump --format=custom --no-owner -U "$POSTGRES_USER" "$POSTGRES_DB"' > "$target/database.dump"

    say "Archiving model files (this can take a while)"
    dc exec -T app tar -C /var/www/html/storage/app -cf - models > "$target/models.tar"

    ( cd "$target" && sha256sum database.dump models.tar > SHA256SUMS )
    ls -lh "$target"
    say "Backup written to $target"
    echo "Copy it off this server. Restore steps are in docs/DEPLOYMENT.md."
}

case "${1:-deploy}" in
    deploy)   cmd_deploy ;;
    key)      cmd_key ;;
    status)   cmd_status ;;
    backup)   cmd_backup ;;
    rollback) cmd_rollback "${2:-}" ;;
    releases) cmd_releases ;;
    -h|--help|help) sed -n '2,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' ;;
    *) fail "Unknown command '$1'. Try: ./deploy/deploy.sh help" ;;
esac
