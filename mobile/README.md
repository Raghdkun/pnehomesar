# PNEHOMES AR — mobile app

Flutter app for iOS and Android. A user signs in, sees the models an admin assigned to them, and explores them in 3D and AR.

Status: sign-in, model list, model detail and settings work. Download, the 3D viewer and AR arrive in Phases 6 and 7 (see [`docs/PLAN.md`](../docs/PLAN.md)).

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
    viewer/    (Phases 6 and 7)
```

- **State:** Riverpod 3 notifiers. **Routing:** go_router with one auth guard in `core/routing/app_router.dart`.
- **HTTP:** dio. `AuthInterceptor` attaches the token and signs the user out when the server rejects it (revoked token, deactivated account).
- **Token:** `flutter_secure_storage` (Keychain / Keystore).
- **Models:** `freezed` + `json_serializable`. Generated files (`*.g.dart`, `*.freezed.dart`) are not committed; run `build_runner` after cloning.
- **Errors:** every server or network problem becomes an `AppFailure` in `core/networking/failure_mapper.dart`. Screens never see a raw exception.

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
