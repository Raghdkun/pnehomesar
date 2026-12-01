# PNEHOMES AR — Plan

Status: **approved 2026-11-29** with defaults D1–D5. Phases 2 to 7 are complete: backend foundation, dashboard, mobile API, Flutter foundation, download and 3D viewer, AR modes. AR has not been run on a physical device.
Versions below were checked against official sources on 2026-11-29, not taken from memory.

## 1. Open decisions (yours)

All five were approved at their defaults.

| # | Decision | Default | Why it is yours |
|---|---|---|---|
| D1 (resolved: server-side optimisation, see Phase 7b) | **Large models in AR.** No maintained Flutter AR plugin can load a multi-hundred-MB GLB: the best one reads the whole file into memory on both platforms. Options: (a) one GLB per model, with a dashboard warning above a size threshold; (b) add an optional second "AR-optimised" GLB per model that the app uses for AR while the full file is used for the 3D view. | (a), threshold 150 MB, configurable | (b) changes the data model, the upload UI and your Unreal export workflow |
| D2 | **Flutter SDK.** Installed here: 3.47.7. Current stable: 3.50.1. All chosen packages work on 3.47. | Stay on 3.47.7; document 3.50 as tested-not | `flutter upgrade` changes your machine |
| D3 | **PostgreSQL major.** 19.0 went GA about two weeks ago; 18.7 is the mature line. | `postgres:18` | You asked for "latest stable"; 19 is a `.0` |
| D4 | **Admin 2FA.** The starter kit ships TOTP two-factor, registration, email verification and passkey dependencies. Registration will be removed (admins create users). | Keep 2FA available for admins, remove registration, leave passkeys off | Security posture |
| D5 | **Host port** the app container publishes on `127.0.0.1`. | `8080`, set by `APP_PORT` in `.env` | Must not clash with other sites on your server |

## 2. Local environment found

PHP 8.4.27, Composer 2.8.12, Node 24.14.1, npm 11.11, Docker 29.8 + Compose 5.5, Flutter 3.47.7 / Dart 3.13.5, Xcode 27.2, CocoaPods 1.16.2, Java 21, Android SDK present. **Not installed:** nginx (the host config will be syntax-checked inside an `nginx` Docker image), `adb` on PATH. The folder is empty and is not yet a git repository; I will run `git init` at the start of Phase 2.

## 3. Tool, skill and MCP inventory

**Will use**

| Tool | Where |
|---|---|
| `laravel-best-practices` skill | Phases 2–4, while writing backend code |
| `laravel-boost` MCP | Failed to connect (there is no Laravel app yet). Boost will be installed with the app and retried in Phase 2 |
| `impeccable`, `ui-ux-pro-max`, `skills:tailwind-design-system`, `web-design-guidelines` | Phase 3 dashboard screens; Phase 8 review |
| `website-design:web-review` / `review-page` | Phase 8 dashboard review (its `uxkin` MCP needs authorising via `/mcp`; skipped if not authorised) |
| `mobile-app-design:review-screen`, `ios-review`, `ios-screens` | Phases 5–8 for Flutter screens (same `uxkin` note) |
| `e2e-test-generator` (`e2e-map`, `e2e-write`) + Playwright MCP | Phase 3/8 dashboard flows: login, create user, upload, assign |
| Built-in browser, Chrome DevTools MCP | Visual checks of the running dashboard, console and network inspection, Lighthouse/a11y |
| iOS Simulator tool | Phases 5–6: sign-in, list, download, 3D view. **Not AR** (no camera tracking in a simulator) |
| `typescript-patterns-enforcer` | Dashboard TypeScript review |
| `code-review`, `security-review`, `simplify` | End of each phase and Phase 8 |
| Security skills, selectively: `testing-api-for-broken-object-level-authorization`, `testing-api-authentication-weaknesses`, `performing-security-headers-audit`, `hardening-docker-containers-for-production` | Phase 8 (API authorisation rule) and Phase 9 (nginx headers, image hardening) |
| `chrome-devtools-mcp:a11y-debugging` | Phase 8 accessibility pass |
| WebSearch / web fetch, research subagents | Phase 1 (done), and before adding any new package |

**Skipped, and why**

| Tool | Reason |
|---|---|
| `context7` MCP | Needs authorisation (`/mcp`). Docs were checked via the web instead |
| three.js MCP (`learn_threejs`, `show_threejs_scene`) | Dashboard preview uses `<model-viewer>`, no custom three.js code |
| `design-taste-frontend`, `high-end-visual-design`, `minimalist-ui`, `emil-design-eng`, `stitch-design-taste`, `redesign-existing-projects`, `animatedwebs:*`, `imagegen-*`, `website-design:landing-page`, `mobile-app-design:onboarding`/`paywall` | Aimed at marketing pages, redesigns or flows this product does not have |
| Remaining ~400 security skills (malware, forensics, SOC, red team, cloud, AD, ICS…) | Unrelated to building this app |
| WordPress, Shopify Liquid, Ableton, Higgsfield, data/BI, productivity, svg-vectorizer, docx/pptx/xlsx/pdf, scheduling, computer-use, Claude Docs | Unrelated |
| `local-executor-pipeline`, `skills:feature-flow*`, `blueprint`, `grill-me` | Alternative workflows; this plan already defines the workflow |

## 4. Architecture

```
/backend   Laravel 13 + Inertia 3 + React 19 (dashboard)  +  /api/v1 (Sanctum tokens)
/mobile    Flutter app (Riverpod, go_router, dio)
/deploy    host nginx server block, docker-compose.prod.yml, deploy.sh, .env template
/docs      PLAN.md, API.md, DEPLOYMENT.md, TESTING.md
docker-compose.yml   local dev stack
```

Production request path:

```
Internet → host nginx (443, certbot) → 127.0.0.1:APP_PORT → app container
                                           app:       nginx + php-fpm (one container, non-root)
                                           queue:     same image, queue:work
                                           scheduler: same image, schedule:work
                                           postgres, redis: internal network only
volumes: pgdata, redisdata, models (final GLBs + thumbnails), chunks (temporary upload parts)
```

## 5. Backend choices

| Area | Choice | Reason |
|---|---|---|
| Framework | Laravel 13.44 | Current stable; fixes to Q3 2027, security to March 2028 |
| PHP | 8.5 in Docker; 8.4 works locally | Pest 5 needs ≥ 8.4. PHP 8.6 is ten days old and not yet in Laravel's support table |
| Starter kit | `laravel new backend --react --pest --database=pgsql --npm` (installer 5.33) | Official kit: Inertia 3, React 19, TypeScript, Tailwind 4, shadcn/ui, Fortify auth, Wayfinder typed routes. The Packagist `create-project` tag is stale, so the installer is used |
| API auth | Sanctum 4.5 personal access tokens | As specified; revocable per device |
| Tests / quality | Pest 5.3, Pint 1.32, Larastan 3.15 (level 6 to start, raised in Phase 8) | As specified |
| Database | PostgreSQL 18 (see D3) | |
| Queue, cache, sessions | Redis 8.12 | As specified. Redis 8 is AGPL/RSAL/SSPL-licensed, which is fine for internal self-hosting; Valkey 9.2 (BSD) is a drop-in swap if you prefer |
| Dashboard 3D preview | `@google/model-viewer` 4.4, lazy-loaded | Web component, least code, works with React 19. Loaded from an admin-only preview URL |
| Client-side SHA-256 | `hash-wasm` in a Web Worker (version to be confirmed when added) | WebCrypto cannot hash a 2 GB file incrementally |

### 5.1 Chunked upload: custom protocol (not tus)

Researched options:

- **tus-php**: last release February 2024, 45 open issues, no maintained Laravel wrapper. Rejected.
- **tusd sidecar** (active, v2.10): authenticates only when an upload is created, with no hook per chunk and no guarantee that the same user resumes. That fails the "authorise every chunk request, owner only" rule, and it adds a container. Rejected.
- **pion/laravel-chunk-upload** (maintained): built around sequential append; no "which chunks do you have" endpoint, no parallel chunks by index. Rejected.
- **Custom protocol in Laravel**: every chunk goes through normal session auth, CSRF, policy and rate-limit middleware; the rest is about 300 lines of well-tested code. **Chosen.**

Flow (dashboard routes, admin session):

| Step | Request | Server work |
|---|---|---|
| Start | `POST /uploads` `{filename, total_size, chunk_size, chunk_count, checksum_sha256, home_model_id?}` | Validates extension, size ≤ `uploads.max_size`, `chunk_count == ceil(size/chunk_size)`. Creates `upload_sessions` row and a `home_models` row in `processing`-pending state (or targets an existing model for "replace file") |
| Chunk | `PUT /uploads/{id}/chunks/{index}` raw `application/octet-stream` body | Owner + admin check; rejects index ≥ count, wrong length, or bytes beyond declared size; chunk 0 must start with `glTF`. Streams `php://input` to the `chunks` disk. Idempotent |
| Status | `GET /uploads/{id}` | Returns received chunk indices, used to resume |
| Finish | `POST /uploads/{id}/finish` | Checks all chunks present, sets model to `processing`, dispatches `AssembleUpload` job |
| Cancel | `DELETE /uploads/{id}` | Deletes chunks and session |

`AssembleUpload` (queue): appends chunks in order to a temp file with stream copies (constant memory), feeds an incremental SHA-256, validates the 12-byte GLB header (magic `glTF`, version 2, declared length equals file size), compares with the client checksum, moves the file to the `models` disk, deletes chunks, sets the model to `draft` or `failed` with a reason. For "replace file" the old file is kept until the new one succeeds.

Config (`config/uploads.php`, all from env): max size 2 GB, chunk size 8 MB, parallel chunks 3, retries 5 with exponential backoff, session TTL 24 h, large-model warning threshold. A scheduled `uploads:prune` command removes stale sessions and chunks hourly.

Resume after reload: the admin re-selects the file; the client matches it to an open session by name, size and checksum, asks for status, and sends only the missing chunks.

PHP limits in the image: `post_max_size` 32M, `memory_limit` 256M. nginx `client_max_body_size` 16m. Nothing is sized for 2 GB.

### 5.2 Serving and downloads: php-fpm + nginx in one container, `X-Accel-Redirect`

Image base: `serversideup/php:8.5-fpm-nginx` (v5.2, runs as unprivileged `www-data` on port 8080 by default).

- Laravel's `Storage::download()` is a streamed response **without** Range support. `BinaryFileResponse` does support single ranges but holds a PHP worker for the whole 2 GB transfer.
- With `X-Accel-Redirect`, the controller only authorises and returns a header; the container's nginx serves the file from an `internal` location with sendfile, Range, `If-Range` and resumption. No PHP memory or worker is used during the transfer.
- FrankenPHP 1.14 can do the same through Caddy `intercept`, but it is a less common setup and Laravel documents FrankenPHP only via Octane, which a small admin app does not need. Rejected.

Storage sits behind a small `ModelFileStore` service over Laravel's filesystem. On the `local` driver it returns `X-Accel-Redirect`; on an S3-compatible driver the same endpoint would return a temporary URL redirect. Moving to S3 is then a config change plus the assembly job writing to that disk.

Host nginx sets `proxy_buffering off` and `proxy_max_temp_file_size 0` for the download route, and `proxy_request_buffering off` for chunk routes. Laravel trusts the proxy (`TRUSTED_PROXIES`) so signed URLs are generated and validated as `https://live.pnehomes.com`.

### 5.3 Data model

| Table | Columns (beyond id, timestamps) |
|---|---|
| `users` | name, email (unique), password, `role` enum(`admin`,`user`), `is_active` bool, 2FA columns from the kit. Index: (`role`,`is_active`) |
| `home_models` | name, description, `status` enum(`processing`,`draft`,`published`,`failed`), `failure_reason`, `file_path`, `file_size` bigint, `checksum_sha256` char(64), `thumbnail_path`, `bedrooms`, `area_sqm`, `scale_note`, `uploaded_by` FK, `published_at`, soft deletes. Index: `status`, `name` |
| `home_model_user` | `home_model_id`, `user_id` (composite unique), `assigned_at`, `assigned_by` FK |
| `upload_sessions` | uuid id, `user_id` FK, `home_model_id` FK, filename, `total_size`, `chunk_size`, `chunk_count`, `checksum_sha256`, `received_chunks` (jsonb), `status` enum(`uploading`,`assembling`,`completed`,`failed`,`cancelled`), `expires_at` |
| `personal_access_tokens` | Sanctum default |

Changes from your sketch: an `upload_sessions` table (needed for resume), `processing`/`failed` statuses with a reason, and soft deletes on models (the file is removed by a queued job after delete is confirmed).

Rules enforced on the server:

- `role = user` is rejected at dashboard login; `role = admin` is required by middleware on every dashboard route and by policies.
- API login is for any active account; deactivation deletes all of that user's tokens and a middleware rejects inactive users on every API request.
- A model is visible to an API user only if it is `published` **and** assigned. Anything else returns 404, never 403, so IDs cannot be probed.

### 5.4 Mobile API (`/api/v1`, JSON only)

| Method | Path | Notes |
|---|---|---|
| POST | `/auth/login` | email, password, device_name → `{token, user}`. Throttled 5/min per email+IP |
| POST | `/auth/logout` | Revokes the current token |
| GET | `/me` | |
| GET | `/models` | Published + assigned, paginated (`page`, `per_page` ≤ 50) |
| GET | `/models/{id}` | 404 if not assigned or not published |
| GET | `/models/{id}/thumbnail` | Bearer-authenticated image, stable URL so the app can cache it |
| GET | `/models/{id}/download` | → `{url, expires_at, size, checksum_sha256, filename}` |
| GET | `/models/{id}/file?expires&user&signature` | The signed URL target. Validates signature, then re-checks that the user is active and still assigned, then `X-Accel-Redirect`. Supports Range |

Signed URL lifetime: 2 hours by default, configurable. The app requests a fresh URL if a paused download outlives it (to be verified in Phase 6).

Error format for every non-2xx response:

```json
{ "message": "Human readable", "code": "validation_failed", "errors": { "email": ["…"] } }
```

Codes: `unauthenticated`, `forbidden`, `not_found`, `validation_failed`, `too_many_requests`, `account_inactive`, `server_error`. Form Requests, API Resources and Policies throughout; `docs/API.md` written in Phase 4.

## 6. Flutter choices

Baseline: Flutter 3.47.7 (see D2), min Android API 24, min iOS 15.0, AR optional on both platforms.

| Area | Package | Version | Reason |
|---|---|---|---|
| State | `flutter_riverpod` + `riverpod_generator` | 3.5 / 4.0 | As specified. Codegen is used because `build_runner` already runs for freezed |
| Routing | `go_router` | 18.1 | Auth guard via `redirect` |
| HTTP | `dio` | 5.11 | Token interceptor; 401 signs the user out |
| Secure storage | `flutter_secure_storage` | 11.2 | |
| Models | `freezed`, `json_serializable` | 4.0 / 6.15 | |
| Lints | `very_good_analysis` | 11.0 | Stricter than `flutter_lints`, zero warnings required |
| Downloads | `background_downloader` | 9.6 | iOS background URLSession, Android WorkManager with auto-resume, pause/resume over Range, notifications, cancel, built-in free-space check. Plain dio dies when the app is backgrounded; `flutter_downloader` is a legacy build |
| Free space | `storage_space` | 1.4 | Verified publisher, shown next to the file size before download |
| Network type | `connectivity_plus` | 7.3 | Mobile-data warning |
| Checksum | `crypto` | 3.0 | Streamed SHA-256 in an isolate |
| 3D orbit viewer | `thermion_flutter` (Filament) | 0.7 | Native decoding, no WebView JavaScript heap, actively developed. `model_viewer_plus` (WebView) has had no commits for a year and is weaker on big files |
| AR | `ar_flutter_plugin_plus`, pinned to a git commit | 1.1.3+ | See 6.1 |
| Permissions | `permission_handler` | 12.x | Held at 12 because the AR plugin requires it |
| Tests | `mocktail`, SDK `integration_test` | | |

Environments: `--dart-define-from-file=env/{dev,staging,prod}.json`. Native flavors are skipped because the application ID is fixed, so builds could not be installed side by side anyway. Production base URL: `https://live.pnehomes.com/api/v1`.

### 6.1 AR: the main risk in this project

Researched: the original `ar_flutter_plugin` and four of its forks are dead or discontinued, as are `arcore_flutter_plugin`, `sceneview_flutter` and `flutter_unity_widget`. `augen` is active but cannot read GLB on iOS. `model_viewer_plus` AR hands off to Scene Viewer / Quick Look, which need a URL, a ~15 MB file and USDZ on iOS, so it cannot do tabletop or life-size from a local GLB.

`ar_flutter_plugin_plus` is the only maintained single plugin with ARCore + ARKit, local-file GLB, plane detection, tap-to-place anchors and pan/rotate gestures. Known problems:

- **Memory.** Android reads the entire file into a byte array before Filament decodes it; iOS loads fully in memory too. Hundreds of MB will fail, and 2 GB cannot work at all. This is why D1 exists. The app will catch the failure and show a clear message, and will pre-warn based on file size.
- **Build.** SwiftPM support is only on its `main` branch; it sets an old `compileSdk` and has an open Java 17 compile issue. It has not been built against the current Android toolchain by anyone I could find.
- No pinch-to-scale (I implement it in Flutter and update the node transform) and no AR-availability check (I add a small platform channel: `ArCoreApk.checkAvailability()` / `ARWorldTrackingConfiguration.isSupported`).
- Small project with one main maintainer.

Mitigation: Phase 7 starts with a one-day build spike on both platforms. All screens depend only on an `ArViewerService` interface (`isSupported`, `start`, `placeAt`, `setScale`, `setRotation`, `reposition`, `reset`, `dispose`, event stream). If the spike fails, the fallback is a thin in-repo native plugin (ARCore + Filament on Android, ARKit + SceneKit on iOS) behind the same interface. I will stop and tell you before taking the fallback, because it adds roughly a phase of work.

Tabletop mode places the model at a small scale (default 1:50, adjustable by pinch); life-size is the same pipeline at scale 1.0, since glTF units are metres. Whether a given Unreal export really is in metres can only be confirmed on a device.

### 6.2 What I can and cannot verify

| Verifiable here | Needs your real devices |
|---|---|
| Backend tests, upload/resume/processing against the production stack with a generated 2 GB-class file, Range downloads with curl | Anything on the live server, DNS, certbot |
| Dashboard flows in a browser | AR tracking, placement, gestures, scale accuracy, life-size walkthrough |
| Flutter analyze, unit, widget and integration tests | Camera permission dialogs on real hardware |
| iOS Simulator: sign-in, list, download, cache, 3D orbit view | Memory behaviour with large models on a phone |
| Android/iOS release builds compile | Background download survival under real OS conditions; store signing |

`docs/TESTING.md` will hold the manual device checklist.

## 7. Deployment summary (detail in Phase 9)

- Multi-stage `Dockerfile`: Composer `--no-dev` stage, Node asset build stage, final `serversideup/php:8.5-fpm-nginx` image running as non-root.
- `deploy/docker-compose.prod.yml`: `app`, `queue`, `scheduler`, `postgres`, `redis`; app published on `127.0.0.1:${APP_PORT}` only; health checks, `restart: unless-stopped`, memory limits, json-file log rotation, named volumes.
- Entrypoint: wait for the database, `migrate --force`, cache config/routes/views. Migrations run in the `app` container only.
- `deploy/nginx/live.pnehomes.com.conf`, `deploy/deploy.sh` (idempotent, `set -euo pipefail`), `deploy/.env.production.example`.
- `docs/DEPLOYMENT.md`: first-time setup, certbot, update, rollback, logs, backup/restore of the database and models volume, post-deploy checklist.
- I never connect to the server. DNS, certificate and live-server steps will be marked as untested by me.

## 8. Phases

1. **Inventory, research, this plan.** ← current; stop for approval.
2. **Backend foundation.** `git init`, starter kit, roles, migrations, policies, seeders, dev `docker-compose.yml`, CI-style script for Pest + Pint + Larastan.
3. **Dashboard.** Overview, users, models, chunked upload UI with pause/resume/cancel, 3D preview, assignments from both sides, e2e tests.
4. **Mobile API.** Sanctum, resources, signed downloads, `docs/API.md`, authorisation feature tests.
5. **Flutter foundation.** Structure, theme, routing, auth, model list.
6. **Download, cache, 3D viewer.**
7. **AR.** Build spike first, then tabletop, life-size, permissions, fallbacks, `docs/TESTING.md`.
8. **Review pass.** Design, accessibility, security and code review skills; fix findings; finish tests and docs.
9. **Deployment.** Images, production compose, host nginx file, deploy script, `docs/DEPLOYMENT.md`; verify the production stack locally with a large generated file.

Each phase ends with tests and linters run, one commit, and a short status: what works, what was verified and how, what was not.

## 9. Phase log

### Phase 2 — backend foundation (done)

- Starter kit installed with installer 5.31 (5.33 was current; the generated app is Laravel 13.44.1 either way).
- Removed from the kit: public registration, passkeys, the welcome page. Kept: password reset, email verification, TOTP two-factor.
- Dashboard login accepts active admins only and gives app users the same error as a wrong password. An `admin` middleware re-checks on every request.
- `role` and `is_active` are not mass assignable.
- Tests run against PostgreSQL (`pnehomes_test`), not SQLite, because the schema uses `jsonb`.
- GitHub workflow moved to the repository root, since workflows inside `backend/` would never run.
- To carry forward: the `serversideup/php` CLI image has no `intl` extension, so the production image must install it (Phase 9). Starter-kit branding (logo, "Repository" and "Documentation" links) is still in the sidebar (Phase 3). Laravel Boost is not installed: its MCP server starts from the repository root, not `backend/`, so it would not connect.

### Phase 3 — dashboard (done)

- Chunked upload protocol as planned in 5.1. Starting an upload is idempotent: the same admin starting the same file (checksum, size, chunk size) gets the unfinished session back, which is how resume-after-reload works.
- Assembly needs free disk space of about twice the file size for a moment (chunks plus the assembled file). Chunks are kept until the job succeeds so a killed worker does not lose the upload.
- A replacement file never interrupts the current one: the model keeps serving the old file until the new one is verified, then returns to draft.
- Deleting a model hides it immediately; its files are removed by a queued job.
- `ModelFileStore` already supports `X-Accel-Redirect` (off by default, `UPLOAD_ACCEL_REDIRECT`); Phase 9 turns it on in the production image.
- Password changes sign the account out of other sessions (`authenticateSessions`).
- 3D preview uses `@google/model-viewer` 4.4, loaded on demand (about 290 KB gzipped). Files over 60 MB ask before loading.
- Client checksum: `hash-wasm` 4.13 in a Web Worker.
- Skipped: the `impeccable` design skill's interview workflow (it requires a product interview and a confirmed brief before any code). Its design rules were applied. Playwright-based e2e test files are deferred to Phase 8; the flows were driven by hand through the Playwright MCP instead.
- To carry forward: the starter kit's "delete my account" setting still exists and would let the only admin delete themselves (Phase 8). Sessions live in Redis, so deactivating a user cannot delete their web session rows; the per-request admin check covers the dashboard, and Phase 4 must revoke API tokens on deactivation.

### Phase 4 — mobile API (done)

- Contract is in `docs/API.md`. Differences from section 5.4: wrong credentials answer `401 invalid_credentials` (a separate code from a missing token), and an altered or expired download link answers `403 invalid_signature`.
- Sanctum is token-only here: its session guard and stateful domains are switched off, so a dashboard cookie can never authenticate an API call.
- Tokens have no timed expiry. They end on logout, deactivation, admin password reset or user deletion.
- The signed file URL carries the user ID and is re-checked on every use, so removing access also kills links already issued.
- In local development PHP streams downloads and answers an out-of-bounds Range with the whole file rather than 416. nginx handles this correctly in production (to be confirmed in Phase 9).

### Phase 5 — Flutter foundation (done)

- Flutter 3.47.7, `com.raghdkun.pnehomesar` on both platforms, app name PNEHOMES AR, min iOS 15.0.
- Riverpod 3 without the code generator: plain `AsyncNotifier` classes are short, and it removes one generator from the build. `freezed` and `json_serializable` still use `build_runner`.
- Riverpod's automatic retry of failed providers is switched off; failures show an error with a Try again button.
- `connectivity_plus` is not added yet; it comes with the mobile-data warning in Phase 6.
- The model list is saved to a small JSON file so it can be shown offline. It is deleted on sign-out.
- Generated Dart files are not committed.
- `env/staging.json` holds a placeholder URL because no staging server was specified.
- Skipped: the `mobile-app-design` review skills, because their `uxkin` server is not authorised. Screens were checked by hand on the iOS Simulator; a design review is still due in Phase 8.
- Not verified: anything on Android beyond a debug build compiling; a physical device; dark mode and tablet layouts on a simulator (covered by widget tests only).

### Phase 6 — download, cache and 3D viewer (done)

- Packages: `background_downloader` 9.6.7, `thermion_flutter` 0.7.0, `storage_space` 1.4.0, `connectivity_plus` 7.3.2, `crypto` 3.0.
- A download is: free-space check, optional mobile-data confirmation, signed link, background transfer with pause and resume, SHA-256 verification on a background isolate, then a move into the app's private library. An older version stays usable until its replacement has been verified.
- Downloaded files are deleted when the session ends for any reason, and when a full list refresh shows the model is no longer assigned.
- `thermion_flutter` 0.7.0 findings, all worked around in `thermion_orbit_viewer.dart`: it opens `file://` paths without decoding them; its viewer widget accepts `transformToUnitCube` but does not apply it; it reports load errors only through `FlutterError`; the engine honours one directional light, so fill lighting uses point lights.
- The engine reads the whole file into memory (`readAsBytesSync`), on the UI thread. Very large models will be slow to open and may not fit. This is the same class of limit as AR (section 6.1), and decision D1 applies to the 3D view as well.
- Demo GLBs now include normals; without them every viewer renders unlit faces black.
- Known gap: if a paused download outlives its signed link (2 hours by default), resuming fails with "link expired" and the download starts again from zero instead of continuing with a fresh link.
- Not verified: Android at runtime (compile only), background and killed-app download behaviour on either platform, download notifications, pause and resume against a real slow network, models larger than 40 MB on the Simulator, any physical device.

### Phase 7 — AR tabletop and life-size (done, untested on devices)

- Build spike passed: `ar_flutter_plugin_plus` 1.1.3 compiles on iOS and Android next to the 3D viewer, so the fallback (a custom native plugin) was not needed. Three build fixes were required: `connectivity_plus` pinned to 7.3.1 (a dependency clash through the plugin's location package), Gradle's JDK resolver added (the plugin pins Java 17), and the plugin installs through CocoaPods because it has no Swift Package Manager support.
- `ArViewerService` and `ArSession` (`features/viewer/domain/ar_viewer_service.dart`) are the only AR types screens use. The plugin is imported in one file.
- AR availability is asked natively (`ARWorldTrackingConfiguration.isSupported`, `ArCoreApk.checkAvailability`). Without AR the two AR buttons are not shown.
- A GLB inspector reads only the file's JSON chunk to get real-world bounds, triangle and texture counts. It drives tabletop scale (model shown about 40 cm wide), centring on the tapped point, the "1:N" label, 3D-view framing and the AR complexity limit.
- Pinch and twist are handled in Flutter, not by the plugin, so both platforms behave the same. Life-size locks scale at 1:1.
- The plugin's default model shrink (0.4 on iOS, 0.33 on Android) is overridden to 1.0.
- `ModelLimits` refuses models the device would crash on. See `docs/TESTING.md` for the measurements behind the numbers.
- Camera permission covers granted, denied, permanently denied and return-from-Settings. The plugin's unused location permission is removed from the Android manifest.

**Real-model test** (`Lvl_FirstPerson.glb`, Unreal Engine 5.8, 1.08 GB, about 11 million triangles, 950 textures):

- Upload, processing, download with pause and resume: all correct, checksums identical end to end.
- 3D view: the engine aborted and the app was killed. This is not catchable, which is why the hard limits exist.
- A copy reduced to 145 MB with glTF Transform opened and rendered correctly in the 3D view on the Simulator.
- This makes decision D1 concrete: exports of this size need a lighter version to be viewable on phones at all. Options are to optimise before upload (works today, command in `docs/TESTING.md`), or to add server-side optimisation or a second "AR/phone variant" slot per model (not built).

Not verified: everything in AR on a real device, on either platform. See the checklist in `docs/TESTING.md`.

### Phase 7b — server-side optimisation (done)

Decision D1 was settled after the real-model test: the server makes a phone-sized copy of every large upload.

- After an upload is assembled and verified, `OptimizeModel` (queue) runs the glTF Transform CLI 4.5 on it. The model stays in `processing` until that finishes, then becomes a draft.
- The original is always kept. The app and the dashboard preview receive the optimised copy; `?original=1` on the dashboard file route serves the original.
- The mobile API did not change shape: `file_size` and `checksum_sha256` now describe the file the app will download. Existing downloads of an original show "Update available".
- Settings are in `config/optimizer.php` (texture size 256 px, simplify ratio 0.05, error 0.01, skip files of 20 MB or less). Draco, Meshopt and GPU instancing are off because the iOS AR loader cannot read them.
- If optimisation fails or the result is not smaller, the model still becomes a draft and phones get the original; the dashboard says so and offers "Optimise again".
- Measured on the real 1.08 GB export in the dev queue container: 69 seconds, output 145 MB (87% smaller), container memory peaked near 5.8 GB.
- **For Phase 9:** the production image needs Node.js and `@gltf-transform/cli`, and the queue container needs a memory limit of about 8 GB for 1 GB uploads. A 2 GB upload will need more; this has not been measured.
- Not verified: optimisation quality on a real phone, and uploads larger than 1.08 GB. (The overexposed dashboard preview noted here was explained and fixed in Phase 8.)

### Phase 8 — review pass (done)

Three independent reviews (backend security, dashboard frontend, Flutter app), a browser test suite, and a visual and accessibility pass. Everything below was fixed and has a test unless marked otherwise.

**Backend**

- Assignments: saving could silently drop an existing assignment when a newly added ID happened to equal a list position. Rewritten; a test reproduces the old failure.
- Dashboard URLs with a non-numeric ID (`/models/abc`) answered 500 because PostgreSQL rejects the value. All ID parameters are now constrained and answer 404.
- Account self-deletion (a starter-kit feature) is removed: an admin could delete the last admin account, and their uploads with it.
- Changing an email address no longer un-verifies the account. Accounts are admin-managed, and with no mail server that locked the admin out.
- App tokens are now revoked on every password change, including the user's own change and the forgotten-password reset.
- Queue `retry_after` raised to 4200 s (it was 90 s, far below the one-hour assembly job, so a second worker could have started the same job).
- Upload races: a chunk that lands after cancel or finish is removed instead of left on disk; an optimisation result is discarded if the file was replaced meanwhile; at most 5 unfinished uploads per admin (`UPLOAD_MAX_OPEN_SESSIONS`).
- `uploads:prune` now also releases uploads stuck in "assembling" and models stuck in "optimising" after a worker crash, and removes orphaned chunk folders.
- File names containing `%`, `/` or `\` no longer break the download response. The signed file URL is exempt from the API rate limit.

**Dashboard**

- Uploader: one instance for the life of the page (a page refresh in the background could abandon an upload); stale responses can no longer overwrite the state of a newer run; a dropped connection pauses instead of failing; a stalled request is detected by lack of progress rather than a fixed 2-minute limit that slow lines could not meet; the processing watcher gives up with a clear message instead of polling forever.
- Leaving the page by a dashboard link during an upload now asks first.
- Confirmations added for Cancel upload, Unpublish and Remove thumbnail. Pause/Resume and the assignment list keep keyboard focus.
- List search: typing right after "Clear filters" was ignored. Fixed.
- 3D preview: "Try again" now really reloads; light sources embedded by Unreal are ignored (they made the real model almost white).
- Draft and Deactivated badges were just under the 4.5:1 contrast minimum in the light theme. Checked pages in both themes and at phone width: no other contrast failures, no unlabelled controls, no horizontal page overflow.

**App**

- Downloads of the previous user could still show as "Downloaded" after sign-out; a session that ended while the app was closed left files behind; one failing clean-up step stopped the rest. All fixed.
- A download is only deleted as "no longer assigned" when the complete list is in hand. A model is never listed twice when pages shift.
- A refused download now reports the server's real status (the plugin delivers it in a different field than was being read), so "link expired" and "no longer available" are told apart. An expired link is renewed once automatically.
- A failed update leaves the stored version in use and says why, instead of showing "failed" over a working model.
- AR: on iOS the "move your phone" hint never changed because the plugin sends no tracking updates there; a model that fails to load after Android reported success is now taken back with a retry; the plugin's raw error pop-ups are intercepted; a slow ARCore availability answer is no longer cached as "unsupported" straight away.
- The detail screen opens from the listed copy at once; sign-out shows progress.

**Left as is, on purpose**

- An expired link restarts the download from zero (plugin limit; documented in `TESTING.md`).
- Admins signing in to the mobile app are not asked for their 2FA code. The app has no 2FA screen; admins see only models assigned to them there, and the dashboard still requires 2FA.
- User and model pickers on the edit pages load the full list. Fine for hundreds; needs server-side search beyond that.
- The app keeps GLB files in Application Support, which iOS includes in device backups. Not changed without a device to test on.
- Android asks for notification permission when the first download starts, with the system dialog only; the app does not explain it first. Compiled, never run on a device.

**Checks at the end of this phase:** backend `composer ci:check` (Pint, Larastan level 7, 273 tests, lint, types); 17 Playwright tests; `flutter analyze` clean; 148 Flutter tests; integration test on the iOS Simulator; Android debug APK builds.

### Phase 9 — deployment (done; live server steps untested)

- `backend/Dockerfile`: three stages (Composer without dev packages, asset build, final `serversideup/php:8.5-fpm-nginx`). Runs as `www-data`. Adds the `intl` extension, Node.js 24 and glTF Transform 4.5.1 for the queue. The base image was inspected directly rather than assumed: it defaults to Cloudflare proxy handling, which is switched off (`TRUSTED_PROXY=off`) so that Laravel decides which proxy to trust.
- Model files are sent by the container's nginx from an `internal` location (`backend/docker/prod/nginx-models.conf`). The application's ETag (the checksum) is carried through, so `If-Range` resumes work.
- `deploy/docker-compose.prod.yml`: `app` on `127.0.0.1:${APP_PORT}` only; `queue` (one worker, 8 GB cap, 10-minute stop grace); `scheduler`; `postgres:18` and `redis:8.12` with no published ports; named volumes; health checks on every service; memory limits; rotating json-file logs. Migrations and caching run on start in `app` only.
- `deploy/deploy.sh`: checks settings, refuses while a model is processing (new `uploads:busy` command), builds an image tagged with the git commit, starts and waits for health, ensures the admin exists, smoke-tests. Also `key`, `status`, `backup`, `releases`, `rollback`. shellcheck clean.
- `deploy/nginx/live.pnehomes.com.conf`: HTTP-only site for the host nginx; certbot adds TLS. Upload chunks are not buffered; downloads are streamed with long timeouts.
- `docs/DEPLOYMENT.md`: first-time setup, certbot, checklist, update, rollback, logs, backup and restore, settings, troubleshooting, mobile release builds.
- Android release builds read an optional `android/key.properties` for signing (kept out of git).

Verified locally by running the production stack behind a stand-in host nginx: see "What was and was not tested" in `docs/DEPLOYMENT.md`. In short: a generated 2 GB GLB uploaded in chunks with a resume, processed by the queue and downloaded with a Range resume, all with matching checksums; update, rollback and backup work; the real 1.08 GB export optimises in about 6 GB of memory and falls back cleanly when that is not available.

### Tools actually used

Section 3 was the plan. This is what happened.

| Tool | Used for |
|---|---|
| `laravel-best-practices` skill | Backend structure in Phases 2–4 |
| `impeccable` skill | Dashboard screens in Phase 3 |
| `e2e-test-generator:e2e-write` skill | The Playwright suite in Phase 8 |
| Playwright MCP | Driving the dashboard during Phases 3 and 7b, including the real 1.08 GB upload |
| Built-in browser | Phase 8 visual and contrast checks; finding the embedded-lights preview problem |
| iOS Simulator tool | Phases 5–7: sign-in, list, download, 3D view of the real model |
| Research and review subagents (7) | Version and plugin research in Phase 1; three independent reviews in Phase 8 |
| Web search and fetch | Current versions and documentation before choosing packages |
| Docker, shellcheck | Phase 9 image inspection and local production trial |

Planned but not used: `laravel-boost` MCP (never connected), `context7` and the `uxkin` design-review MCPs (not authorised), `ui-ux-pro-max`, `tailwind-design-system`, `web-design-guidelines`, `typescript-patterns-enforcer`, the `code-review` and `security-review` skills and the individual security skills (the Phase 8 reviews were done by independent subagents with the code instead), Chrome DevTools MCP (the built-in browser covered it).

## 10. After the first release: features for buyers

Agreed on 2026-12-01, in this order: (10) more freedom in the 3D view, (11) a sharper "HD" phone copy, (12) a proper listing page with gallery and a contact button. Later candidates: room hotspots, a measuring tool, a dollhouse view, finish options, AR improvements.

### Phase 10 — 3D view: deep zoom, focus, preset views, walking (done)

- The engine's built-in gestures could not zoom in past the starting distance. They are switched off; the app now steers the camera itself. The camera maths is plain Dart with no engine dependency (`viewer/domain/camera_rig.dart`), so it is fully unit-tested; the engine only receives "be here, look there" (`SceneCamera`).
- **Look around:** turn, pinch to within about a metre of any surface, two-finger slide, + and − buttons, double-tap to fly to a spot, and Reset, Front, Right, Back, Left and From above.
- **Walk inside:** a joystick to move at walking pace, drag to look, arrows to change height. No collisions.
- Double-tap and the ground under your feet come from the engine's depth buffer. Two things were found only by running the real model: the engine wants positions in its own surface pixels, not screen points, and it draws with an infinite far plane, so the usual depth formula landed about a sixth short.
- This export's ground is a slab several metres thick, so "lowest point of the model" put the walker under the lawn. Walking now starts on the lowest surface visible down the middle of the screen (or, when zoomed in on something, on that).
- The camera loop runs only while something is moving, so an idle 3D view does not keep the phone busy.
- Verified on the iOS Simulator with the real optimised export: opening view, zoom, turn, double-tap focus (lands on the tapped spot), all controls after idling, walking inside the house. 184 Flutter tests, analyzer clean, Android debug APK builds.
- Not verified: any of it on a physical phone (frame rate with the real model, how the joystick feels), and Android beyond compiling.

### Phase 11 — walking like a game (done)

Agreed on 2026-12-01 after trying Phase 10: make the walk-through feel like a game. Done in two parts.

**Controls and feel (app only)**

- Speed eases in and out; pushing the stick all the way runs (2.2 and 4.5 m/s).
- An 18 mm lens while walking, 28 mm outside.
- Tap a spot to walk there. Optional: turn the phone to look around (gyroscope). Settings for turning speed and inverted look, kept on the device.

**Walls, gravity and stairs**

- The server makes a "walk map" for every model: its surfaces reduced to a 10 cm grid (`backend/resources/node/collision.mjs`, run by the new `BuildWalkMap` queue job after optimisation). For the real export: 1.75 million triangles become 87 thousand, a 1.6 MB file, in under 5 seconds and under 500 MB of memory. It reuses the glTF Transform copy already installed for the optimiser; no new server dependency.
- The API offers it per model (`walk_map`, `GET /models/{id}/walk-map`), only for the exact file it was made from. The app fetches it once and keeps it beside the model, so it works offline afterwards.
- In the app, `WalkWorld` sorts the triangles into a one-metre grid and answers two questions: what is under my feet, and what is in my way. `CameraRig` uses it to stop a body's width from walls and furniture, slide along them, follow floors, climb steps up to 30 cm, step down up to 1.2 m and stop at higher edges. The arrows move between storeys.
- Walking now starts on the ground floor, found from the map itself (the lowest proper floor not below the ground outdoors), facing the most open direction.
- Found on the real model and fixed: the house has a basement and its ground floor is 70 cm above the lawn, so "lowest thing seen on screen" started the walk in the basement; a 55 cm step allowance let the walker climb chairs like stairs.
- Existing models need `php artisan models:walk-maps` once after this is deployed (or "Optimise again" per model).
- Verified on the iOS Simulator with the real export: starts in the living room at eye height, stops at furniture and at the window wall, tap-to-go walks to a bed and stops at it. Backend 289 tests, Flutter 224, analyzer clean. The generator was also run inside the server's container image.
- Not verified: anything on a physical phone; stairs on the real model (unit-tested only); the gyroscope look (no gyroscope on a simulator, so the turn directions are from the documentation, not from trying it); Android beyond compiling.
- Seen while testing, not addressed here: in the phone copy some bedding is bright magenta and crumpled. That is the optimiser's doing (a lost texture and over-simplified cloth) and belongs with the HD copy work.

### Phase 12 — HD copy for the 3D view (done)

- Measured first on the real export. Plain larger textures are too expensive: 512 px uncompressed needs about 730 MB of texture memory on the phone against 190 MB today, and 1024 px about 2.9 GB.
- So the HD copy stores its textures GPU-compressed (KTX2, Basis ETC1S), which the app's 3D engine reads (`KHR_texture_basisu`). Real export: 512 px HD copy of 153 MB, the same size as the 256 px light copy; made in 80 seconds with a 5.8 GB peak in the dev queue container. A 1024 px variant came to 164 MB.
- Server: `BuildHdCopy` queue job after optimisation, `hd_*` columns, `models:hd-copies` to backfill, `?variant=hd` on the download endpoint with the variant inside the signed URL. KTX-Software 4.4.2 (Khronos) is installed in both images by `backend/docker/install-ktx.sh`, pinned by checksum. Without the tool no HD copy is made and nothing else changes.
- App: the HD copy is an optional extra beside the standard download, offered on phones with 5.5 GB of memory or more. It is fetched on request, verified by checksum, used by the 3D view and walk-through, and removed with the model. AR keeps the standard copy, because the AR plugin's loaders cannot read KTX2.
- Verified on the iOS Simulator against the dev server: the offer appears, the copy downloads with a matching checksum, the 3D view and walk-through run on it with walls intact. Backend 302 tests, Flutter 238.
- Not verified: memory and frame rate on a real phone (the simulator does not keep the textures compressed, so its numbers say nothing about phones); Android; the 1024 px setting, which crashed the simulator's graphics driver.
- Also in this phase: a backend test stand-in had overwritten the optimiser's program in `node_modules` on the development machine. Tests now forbid real processes and use throwaway tool paths.
- Still open from Phase 11: some bedding in the model is bright magenta and crumpled in both copies. Not a texture-resolution problem; not yet investigated.

