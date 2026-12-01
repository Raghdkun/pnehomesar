# PNEHOMES AR — Deployment

How to put the backend on the server at `https://live.pnehomes.com`, keep it updated, and back it up. The mobile app's release builds are at the end.

Everything here is run by you on the server. Nothing in this repository connects to the server.

## How it fits together

```
phone / browser
      │  HTTPS (443)
      ▼
nginx on the host  ← you already have this; certbot manages its certificate
      │  HTTP to 127.0.0.1:8080 only
      ▼
┌─ Docker ─────────────────────────────────────────────────────────────┐
│ app        nginx + PHP-FPM: dashboard and /api/v1                    │
│ queue      joins uploaded chunks, verifies, makes the phone copy     │
│ scheduler  hourly clean-up of abandoned uploads                      │
│ postgres   database            (no port published)                   │
│ redis      sessions, cache, queue (no port published)                │
└──────────────────────────────────────────────────────────────────────┘
```

- nginx and certbot stay on the host. There is no proxy or certificate container.
- The app is published on `127.0.0.1` only, so it cannot be reached from the internet except through the host's nginx.
- All containers run as an unprivileged user.

| File | Purpose |
|---|---|
| `backend/Dockerfile` | The production image (app, queue and scheduler all use it) |
| `deploy/docker-compose.prod.yml` | The five containers, volumes, limits, health checks |
| `deploy/.env.production.example` | Template for `deploy/.env`, which holds your settings and secrets |
| `deploy/deploy.sh` | Build, start, update, roll back, back up |
| `deploy/nginx/live.pnehomes.com.conf` | The site file for the host's nginx |

## What was and was not tested

I ran the production stack on a development Mac, with a second nginx container standing in for the host's nginx and using the site file from this repository.

**Tested there**

- The image builds; the five containers start and report healthy; the app runs as `www-data`.
- `deploy.sh`: refuses to run with missing or unsafe settings, deploys, updates in place keeping all data, refuses while a model is being processed, rolls back, backs up. A database dump was restored into a scratch database.
- A generated 2,000,000,000-byte GLB uploaded in 239 chunks through both nginx layers, was interrupted on purpose and resumed with a new sign-in, and was joined and verified by the queue in 19 seconds with an identical SHA-256. Queue memory peaked near 1 GB.
- That 2 GB file downloaded through the app's signed link, interrupted and resumed with `Range`: identical SHA-256. The app container stayed under 80 MB, because nginx sends the file, not PHP.
- Tampered links, out-of-range requests and direct requests for stored files are refused.
- The real 1.08 GB Unreal export was uploaded and optimised by the production queue container. The first attempt ran out of memory and fell back cleanly; the second succeeded (details under [Server size](#server-size)).
- Thumbnails and the dashboard's 3D preview file are served correctly through nginx.
- `nginx -t` accepts the site file as shipped.

**Not tested: needs your server**

- DNS, certbot and HTTPS. The trial ran over plain HTTP on `localhost`.
- The host nginx on your distribution. Paths below assume Debian or Ubuntu (`sites-available`).
- Behaviour beside the other sites on your server. The site file defines one `server` for one name and nothing global, but I have not seen your existing configuration.
- Real upload speeds, a real phone downloading over mobile data, and memory on your server's hardware.
- Outgoing email (it is off by default).

## Server size

| | Needed |
|---|---|
| Memory | About 6 GB free while a 1 GB model is optimised (see the measurements below). The queue container is capped at 8 GB by default |
| Disk | The stored models, plus about three times the largest upload free while it is being processed (chunks, the joined file, the phone copy), plus 2 GB for the image |
| Software | Linux, Docker Engine with the Compose plugin (`docker compose version` must work), git, nginx, certbot with its nginx plugin |

Measured with the production image on the 1.08 GB export, on a Mac whose Docker has 7.75 GB in total:

| Run | Result |
|---|---|
| First, with other containers also running | **Optimisation was killed for lack of memory** at about 6.8 GB. The upload itself was unaffected: the model was saved as a draft with "Optimisation failed" and the original file kept for phones |
| Second, after freeing memory ("Optimise again") | Succeeded in 26 seconds: 145 MB copy, queue container peak about 5.8 GB |

So a model of this size needs about 6 GB that is really free at that moment, on top of everything else the server runs. A server with 16 GB of memory gives comfortable room; with 8 GB in total, expect failures like the first run.

If the server has less memory, lower `QUEUE_MEMORY_LIMIT` and `OPTIMIZER_MEMORY_MB` in `deploy/.env`. Very large models will then fail optimisation; that is not fatal: the model is still saved, the dashboard says optimisation failed, and phones receive the original file (which may be too large for them to display).

A 2 GB **real** model (as opposed to the generated test file, which is mostly filler) has not been optimised; expect it to need well over 8 GB.

## First-time setup

### 1. DNS

Point `live.pnehomes.com` (an `A` record, and `AAAA` if the server has IPv6) at the server. Wait until `dig +short live.pnehomes.com` shows the server's address. certbot cannot issue a certificate before this.

### 2. Get the code

Any folder works; this guide uses `/opt/pnehomesar`.

```bash
sudo mkdir -p /opt/pnehomesar && sudo chown "$USER" /opt/pnehomesar
```

```bash
git clone <your repository URL> /opt/pnehomesar
```

```bash
cd /opt/pnehomesar
```

Your user must be allowed to run Docker (`docker ps` works without `sudo`), or run `deploy.sh` with `sudo`.

### 3. Settings

```bash
cp deploy/.env.production.example deploy/.env && chmod 600 deploy/.env
```

Edit `deploy/.env` and fill in the three empty values:

| Value | How |
|---|---|
| `APP_KEY` | Run `./deploy/deploy.sh key` and paste the whole line. Set it once and never change it: it encrypts sessions and two-factor secrets |
| `DB_PASSWORD` | Run `openssl rand -hex 24` and paste the result |
| `ADMIN_PASSWORD` | A long password of your choice for `admin@pnehomes.com`. It is used only to create the account on the first deploy |

Check `APP_PORT`. It defaults to `8080`. If something on the server already uses that port (`sudo ss -ltnp | grep :8080`), choose another, and use the same number in step 5.

`deploy/.env` is ignored by git. Keep a copy of it somewhere safe: without `APP_KEY` a restored backup cannot decrypt two-factor secrets.

### 4. Start the stack

```bash
./deploy/deploy.sh
```

The first run builds the image, which takes several minutes. It ends with a table in which every container is `healthy`, and `Done. Release … is running.`

Check it from the server itself:

```bash
curl -I http://127.0.0.1:8080/up
```

`HTTP/1.1 200 OK` means the app is running. It is not reachable from outside yet.

### 5. The host nginx site

This adds one site. It does not change `nginx.conf` or any other site.

```bash
sudo cp deploy/nginx/live.pnehomes.com.conf /etc/nginx/sites-available/live.pnehomes.com.conf
```

If you changed `APP_PORT`, edit the three `proxy_pass http://127.0.0.1:8080;` lines in the copied file now.

```bash
sudo ln -s /etc/nginx/sites-available/live.pnehomes.com.conf /etc/nginx/sites-enabled/live.pnehomes.com.conf
```

**Always test before reloading.** If `nginx -t` reports an error, do not reload: every site on the server keeps running on the old configuration until you do. Remove the symlink, and fix the file.

```bash
sudo nginx -t
```

```bash
sudo systemctl reload nginx
```

On distributions without `sites-available` (RHEL family), copy the file to `/etc/nginx/conf.d/live.pnehomes.com.conf` instead and skip the `ln`.

### 6. The certificate

```bash
sudo certbot --nginx -d live.pnehomes.com
```

When asked, choose to redirect HTTP to HTTPS. certbot edits the installed site file: it adds the certificate, `listen 443 ssl`, and the redirect. Then:

```bash
sudo nginx -t
```

```bash
sudo systemctl reload nginx
```

Check that renewal will work:

```bash
sudo certbot renew --dry-run
```

From now on the installed file in `/etc/nginx` differs from the one in this repository. If the repository's file changes later, apply the change by hand to the installed file; do not copy over it, or the certificate lines are lost.

To enable HTTP/2, add `http2 on;` inside the `server` block that certbot gave `listen 443 ssl` (nginx 1.25.1 or later), then `nginx -t` and reload.

### 7. Post-deploy checklist

- [ ] `https://live.pnehomes.com` shows the sign-in page with a valid padlock. `http://` redirects to `https://`.
- [ ] Sign in as `admin@pnehomes.com`. **Change the password** (Settings → Security) and turn on two-factor authentication.
  The `ADMIN_PASSWORD` in `deploy/.env` only creates the account. It is never applied again, so changing your password in the dashboard is final. Leave the line in the file (the script checks it is not empty).
- [ ] `https://live.pnehomes.com/register` answers "404".
- [ ] `curl -s https://live.pnehomes.com/api/v1/me` answers `{"message":"Unauthenticated.","code":"unauthenticated"}`.
- [ ] Upload a small `.glb` in the dashboard. It goes from "Processing" to "Draft". The 3D preview shows it.
- [ ] Upload one of your real exports. Watch `docker stats` while it shows "Optimising for phones"; note the peak memory of the `queue` container.
- [ ] Create an app user, publish the model, assign it. Sign in to the mobile app (built with `env/prod.json`) as that user: the model appears and downloads.
- [ ] Unassign the model: after a refresh it disappears from the app.
- [ ] Confirm nothing else is exposed: from another machine, `curl -m 5 http://<server-ip>:8080/up` must fail to connect.
- [ ] Your other sites on the server still work.
- [ ] Take a first backup (below) and copy it off the server.

## Updating

```bash
cd /opt/pnehomesar && git pull
```

```bash
./deploy/deploy.sh
```

The script builds a new image, swaps the containers, runs any new database migrations, and checks the app answers. The site is unavailable for a few seconds while the app container restarts. Uploaded models, the database and sessions are kept.

It refuses to run while a model is being joined or optimised, because restarting the queue would fail that upload. Wait for "Processing" to clear in the dashboard, or run `FORCE=1 ./deploy/deploy.sh` and re-upload the interrupted file afterwards.

Changes to `deploy/.env` take effect the same way: edit, then `./deploy/deploy.sh`.

After the update that adds walk maps (walls and stairs for the app's walk-through), make them once for the models already on the server; new uploads get theirs automatically:

```bash
docker compose --project-directory deploy -f deploy/docker-compose.prod.yml --env-file deploy/.env exec app php artisan models:walk-maps
```

The queue builds them in the background, a few seconds each. Users see walls and stairs the next time they download the model.

The update that adds HD copies installs one more program in the image (KTX-Software, from Khronos, fetched from GitHub while the image builds and checked against a pinned checksum), so that deploy's build needs internet access. Afterwards, make HD copies for existing large models:

```bash
docker compose --project-directory deploy -f deploy/docker-compose.prod.yml --env-file deploy/.env exec app php artisan models:hd-copies
```

Each takes a few minutes and about as much memory as optimising the model did (about 6 GB for a 1 GB upload), one at a time. If one fails for lack of memory nothing breaks: that model simply has no HD copy; run the command again when the server is quiet. `HD_COPY_ENABLED=false` in `deploy/.env` turns HD copies off; `HD_TEXTURE_SIZE` (default 512) sets their sharpness.

## Rolling back

Each deploy is an image tagged with the git commit. The script prints the previous one when it finishes.

```bash
./deploy/deploy.sh releases
```

```bash
./deploy/deploy.sh rollback <tag>
```

A rollback changes the code only. **Database migrations are not undone**, so roll back only to a release that works with the current database; if a migration is the problem, restore the database backup taken before that deploy. Take a backup before any update that you are unsure about.

Old images are not deleted automatically. To free disk space, list them with `releases` and remove the ones you no longer want with `docker image rm pnehomesar:<tag>`.

## Logs and status

```bash
./deploy/deploy.sh status
```

To shorten the commands below, define this once per shell session, from the repository folder:

```bash
dc() { docker compose --project-directory deploy -f deploy/docker-compose.prod.yml --env-file deploy/.env "$@"; }
```

| To see | Command |
|---|---|
| Application errors and web requests | `dc logs --tail=200 -f app` |
| Upload processing and optimisation | `dc logs --tail=200 -f queue` |
| Clean-up runs | `dc logs --tail=50 scheduler` |
| Memory and CPU now | `docker stats` |
| Failed queue jobs | `dc exec app php artisan queue:failed` |
| Whether a model is being processed | `dc exec app php artisan uploads:busy` |

Container logs rotate at 10 MB, five files each. Host nginx logs are wherever your nginx writes them (usually `/var/log/nginx/`).

## Backups

Two things must be backed up: the **database** and the **model files**. Redis and the upload chunks do not need it. Also keep a private copy of `deploy/.env`.

```bash
./deploy/deploy.sh backup
```

This writes `database.dump`, `models.tar` and their checksums to `deploy/backups/<date>/` (set `BACKUP_DIR=/some/path` to put them elsewhere). The models archive is as large as all stored models together; make sure there is room. **Copy the folder off the server**: a backup on the same disk does not survive losing the disk.

To run it nightly at 02:30, add to the crontab of a user who can run Docker (`crontab -e`):

```
30 2 * * * cd /opt/pnehomesar && ./deploy/deploy.sh backup >> /var/log/pnehomesar-backup.log 2>&1
```

Old backups are not deleted for you.

### Restore

Restoring **replaces** the current database and model files. Do it on a server where `./deploy/deploy.sh` has already been run with the original `deploy/.env` (same `APP_KEY`).

Define `dc` as in "Logs and status", set the backup folder, and check the files are intact:

```bash
B=deploy/backups/<date>
```

```bash
(cd "$B" && sha256sum -c SHA256SUMS)
```

Stop everything that writes, leaving the database running:

```bash
dc stop app queue scheduler
```

Replace the database:

```bash
dc exec -T postgres sh -c 'dropdb -U "$POSTGRES_USER" --if-exists "$POSTGRES_DB" && createdb -U "$POSTGRES_USER" "$POSTGRES_DB"'
```

```bash
dc exec -T postgres sh -c 'pg_restore --no-owner -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < "$B/database.dump"
```

Replace the model files:

```bash
dc run --rm --no-deps -T app sh -c 'find storage/app/models -mindepth 1 -delete && tar -C storage/app -xf -' < "$B/models.tar"
```

Start again:

```bash
./deploy/deploy.sh
```

Tested: the dump restores into an empty database with its tables and rows. The full replace sequence above was not rehearsed on a live stack; rehearse it once on your server before you depend on it.

## Stopping and removing

Stop the stack, keeping all data:

```bash
dc down
```

`dc down -v` also **deletes the database and every uploaded model**. Never add `-v` unless that is what you want.

To take the site offline in nginx: remove the symlink in `sites-enabled`, `sudo nginx -t`, `sudo systemctl reload nginx`.

## Settings reference

All in `deploy/.env`. Apply changes with `./deploy/deploy.sh`.

| Setting | Default | Meaning |
|---|---|---|
| `APP_URL` | `https://live.pnehomes.com` | Public address |
| `APP_PORT` | `8080` | Loopback port the host nginx proxies to |
| `TRUSTED_PROXIES` | private Docker ranges | Whose `X-Forwarded-*` headers are believed. Needed for correct `https://` links and for rate limiting by real client address |
| `UPLOAD_MAX_SIZE` | 2 GB | Largest GLB accepted, in bytes |
| `UPLOAD_CHUNK_SIZE` | 8 MB | Size of each upload request. If you raise it above 16 MB, also raise `client_max_body_size` in the host nginx site and `UPLOAD_MAX_CHUNK_SIZE` |
| `UPLOAD_MAX_OPEN_SESSIONS` | 5 | Unfinished uploads one admin may hold |
| `API_DOWNLOAD_URL_TTL` | 120 | Minutes a download link is valid |
| `API_RATE_LIMIT`, `API_LOGIN_RATE_LIMIT` | 120, 5 | Requests per minute |
| `OPTIMIZER_*` | see file | Quality of the phone copy. After changing, use "Optimise again" on a model |
| `QUEUE_MEMORY_LIMIT`, `OPTIMIZER_MEMORY_MB` | `8g`, `6144` | Memory for processing; keep the second about 2 GB below the first |
| `MAIL_*` | `log` | Email for "Forgot your password?". With `log` nothing is sent; an admin can always reset a password in the dashboard |

## Troubleshooting

| Symptom | Likely cause and fix |
|---|---|
| `deploy.sh` says a container is not healthy | `dc logs --tail=100 app`. Usually a wrong value in `deploy/.env` |
| "502 Bad Gateway" from nginx | The app container is down or `APP_PORT` and `proxy_pass` differ. `./deploy/deploy.sh status` |
| "419 Page Expired" on sign-in, or you are signed out at once | The site is being reached over `http://`, or `TRUSTED_PROXIES` does not cover the address nginx connects from. Check that `http://` redirects to `https://` |
| Download links from the API start with `http://` | Same cause: `TRUSTED_PROXIES`, or the site file lost its `X-Forwarded-Proto` line |
| "413 Request Entity Too Large" during upload | `client_max_body_size` in the installed site file is below the chunk size |
| A model stays "Processing" for hours | `dc logs queue`. If the queue container was killed for memory (`docker inspect pnehomesar-queue-1 --format '{{.State.OOMKilled}}'`), raise `QUEUE_MEMORY_LIMIT`. The hourly clean-up marks it failed after two hours so it can be uploaded again |
| Optimisation failed | The dashboard shows the reason. Phones get the original. Raise memory, or lower `OPTIMIZER_TEXTURE_SIZE`, then "Optimise again" |
| Disk is full | `docker system df`. Remove old images (see "Rolling back"); abandoned upload chunks are removed after 24 hours |

## Mobile app release builds

The app is in `mobile/`. Production builds read the API address from `mobile/env/prod.json` (`https://live.pnehomes.com/api/v1`). Store submission is not covered here.

Application ID and bundle ID: `com.raghdkun.pnehomesar`. Version: `version:` in `mobile/pubspec.yaml` (`1.0.0+1`; raise the number after `+` for every build you distribute).

### Android

Without a signing key, release builds are signed with the debug key: fine for your own test phones, not publishable. To sign properly, create a keystore once and **keep it and its passwords safe forever** (an app can only be updated by a build signed with the same key):

```bash
keytool -genkey -v -keystore ~/pnehomesar-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Create `mobile/android/key.properties` (ignored by git):

```
storePassword=<the keystore password>
keyPassword=<the key password>
keyAlias=upload
storeFile=/absolute/path/to/pnehomesar-upload.jks
```

Build, from `mobile/`:

```bash
flutter build apk --release --dart-define-from-file=env/prod.json
```

```bash
flutter build appbundle --release --dart-define-from-file=env/prod.json
```

The APK (`build/app/outputs/flutter-apk/app-release.apk`) installs directly on a phone. The app bundle (`build/app/outputs/bundle/release/app-release.aab`) is the format Google Play takes.

Verified here: the release APK builds (94.8 MB, debug-signed, no keystore present). Not verified: a build signed with a real keystore, the app bundle, and running any Android build on a phone.

### iOS

Needs a Mac with Xcode and an Apple Developer account. Open `mobile/ios/Runner.xcworkspace` in Xcode once, select the Runner target, and under "Signing & Capabilities" choose your team; Xcode creates the provisioning profile for `com.raghdkun.pnehomesar`.

To run on your own iPhone, from `mobile/`:

```bash
flutter run --release --dart-define-from-file=env/prod.json
```

To produce an archive for TestFlight or ad hoc distribution:

```bash
flutter build ipa --release --dart-define-from-file=env/prod.json
```

The result is under `build/ios/archive/` and `build/ios/ipa/`.

Verified here: simulator builds only. Not verified: signing with a team, a build on a physical iPhone, `flutter build ipa`.

Before distributing either app, work through `docs/TESTING.md` on real devices: AR has never been run on one.
