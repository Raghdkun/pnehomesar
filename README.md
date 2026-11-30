# PNEHOMES AR

View 3D homes (`.glb`, exported from Unreal Engine) in augmented reality on a phone.

| Folder | What it is |
|---|---|
| `backend/` | Laravel 13 + Inertia/React admin dashboard and the `/api/v1` JSON API |
| `mobile/` | Flutter app for iOS and Android. See [`mobile/README.md`](mobile/README.md) |
| `deploy/` | Production compose file, host nginx site file, deploy script, settings template |
| `docs/` | [`PLAN.md`](docs/PLAN.md), [`API.md`](docs/API.md), [`TESTING.md`](docs/TESTING.md), [`DEPLOYMENT.md`](docs/DEPLOYMENT.md) |

Build status and decisions are tracked in [`docs/PLAN.md`](docs/PLAN.md).

## Run the backend locally

You need Docker. Everything else can run in containers.

```bash
cp backend/.env.example backend/.env
```

Open `backend/.env` and set `ADMIN_PASSWORD` to any password for your local admin. Then:

```bash
docker compose --profile app up -d
docker compose exec app composer install
docker compose exec app php artisan key:generate
docker compose exec app php artisan migrate --seed
```

- Dashboard: <http://localhost:8000>, sign in as `admin@pnehomes.com` with your `ADMIN_PASSWORD`.
- Vite hot reload runs on port 5173. The first start of the `vite` container runs `npm ci`, so give it a minute.
- Seeding in the `local` environment also creates demo app users (`demo1@pnehomes.test` … `demo4@pnehomes.test`, password `password`) and three small demo models. Demo users cannot sign in to the dashboard; they are for the mobile app.

On Linux, export your user ID first so files created in containers belong to you: `export DEV_UID=$(id -u) DEV_GID=$(id -g)`.

### Or run PHP and Node on your machine

Requires PHP 8.4+ with `pdo_pgsql` and `redis`, Composer and Node 24.

```bash
docker compose up -d postgres redis
cd backend
composer install && npm install
php artisan key:generate
php artisan migrate --seed
composer dev
```

The databases listen on `127.0.0.1:5433` (PostgreSQL) and `127.0.0.1:6380` (Redis), which is what `.env.example` points at.

## Model optimisation

Uploads over 20 MB get a lighter copy for phones, made by the queue with [glTF Transform](https://gltf-transform.dev). The dev `queue` container includes Node.js and the tool. If you run the queue on your own machine instead, `npm install` in `backend/` provides it. Set `OPTIMIZER_ENABLED=false` in `backend/.env` to turn it off. Settings are in `backend/config/optimizer.php`.

## Checks

From `backend/`, with the `postgres` container running (tests use the `pnehomes_test` database):

```bash
composer test
```

That runs Pint, Larastan and Pest. `composer ci:check` adds the frontend lint and TypeScript checks.

End-to-end tests drive the real dashboard in a browser (sign-in, create a user, chunked upload, publish, assign, API access, delete). They start their own server on port 8010 against a separate `pnehomes_e2e` database, which they wipe on every run:

```bash
npx playwright install chromium
```

```bash
npm run test:e2e
```

If the `postgres` volume was created before this database existed, create it once: `docker compose exec postgres createdb -U pnehomes pnehomes_e2e`.

## Production

The server runs the stack in `deploy/` behind its own nginx. Step-by-step instructions, including the certificate, backups and what has and has not been tested, are in [`docs/DEPLOYMENT.md`](docs/DEPLOYMENT.md). To check that the production image still builds:

```bash
docker build -t pnehomesar:check backend/
```

## Reset local data

`php artisan migrate:fresh --seed` rebuilds the database. `docker compose down -v` also deletes the database volumes.
