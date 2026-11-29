# PNEHOMES AR — mobile app

Flutter app for iOS and Android. A user signs in, sees the models an admin assigned to them, and explores them in 3D and AR.

Status: sign-in, model list, model detail, resumable download with checksum verification, the 3D orbit viewer and settings work. AR arrives in Phase 7 (see [`docs/PLAN.md`](../docs/PLAN.md)).

## Run

The backend must be running (see the [root README](../README.md)); the demo user is `demo1@pnehomes.test` / `password`.

```bash
flutter pub get
```

```bash
dart run build_runner build --delete-conflicting-outputs
```

```bash
flutter run --dart-define-from-file=env/dev.json
```

- **iOS Simulator:** `http://localhost:8000` reaches your Mac directly.
- **Android emulator or a phone over USB:** run `adb reverse tcp:8000 tcp:8000` first so `localhost:8000` on the device reaches your machine.
- Plain HTTP is allowed to `localhost` in development builds only. Release builds require HTTPS.

## Environments

Chosen at build time with `--dart-define-from-file`:

| File | API base URL |
|---|---|
| `env/dev.json` | `http://localhost:8000/api/v1` |
| `env/staging.json` | placeholder (`https://staging.invalid/api/v1`): replace when a staging server exists |
| `env/prod.json` | `https://live.pnehomes.com/api/v1` |

The app refuses to start without a base URL, and refuses a non-HTTPS URL outside `dev`.

## Structure

```
lib/
  core/        config, errors, networking, storage, theme, routing, widgets
  features/
    auth/      data / domain / presentation
    models/    data / domain / presentation
    settings/  presentation
    viewer/    presentation (3D orbit view; AR in Phase 7)
```

- **State:** Riverpod 3 notifiers. **Routing:** go_router with one auth guard in `core/routing/app_router.dart`.
- **HTTP:** dio. `AuthInterceptor` attaches the token and signs the user out when the server rejects it (revoked token, deactivated account).
- **Token:** `flutter_secure_storage` (Keychain / Keystore).
- **Models:** `freezed` + `json_serializable`. Generated files (`*.g.dart`, `*.freezed.dart`) are not committed; run `build_runner` after cloning.
- **Downloads:** `background_downloader` behind a `TransferEngine` interface (background URLSession on iOS, WorkManager on Android, resume with HTTP Range). Files are verified with SHA-256 on a background isolate, then kept in the app's private support directory. They are deleted when the session ends or the model is unassigned.
- **3D view:** `thermion_flutter` (Filament) behind an `OrbitViewerBuilder` provider, so the renderer can be swapped without touching the screen.
- **Errors:** every server or network problem becomes an `AppFailure` in `core/networking/failure_mapper.dart`. Screens never see a raw exception.

## Platform notes

- **iOS Simulator needs an Apple Silicon Mac.** The 3D engine ships arm64-only simulator binaries, so `x86_64` is excluded for simulator builds in `ios/Flutter/*.xcconfig`.
- **Android:** `android/build.gradle.kts` raises the compile SDK of plugin modules to 36, because one plugin still declares 33.
- **Large models:** the 3D engine reads the whole GLB into memory before decoding it. Files of several hundred MB may not open on phones with little free memory; the app warns above 300 MB and shows a message instead of crashing when loading fails. A hard out-of-memory kill by the operating system cannot be caught.

## Checks

```bash
flutter analyze
```

```bash
flutter test
```

The integration test (sign in, list, detail, sign out with a mocked API) needs a device or simulator:

```bash
flutter test integration_test -d <device-id>
```

Lints are `very_good_analysis` with three documented exceptions in `analysis_options.yaml`.
