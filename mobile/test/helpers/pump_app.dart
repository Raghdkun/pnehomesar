import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pnehomesar/app.dart';
import 'package:pnehomesar/core/networking/api_client.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';
import 'package:pnehomesar/core/storage/session_storage.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/features/models/data/downloads/background_transfer_engine.dart';
import 'package:pnehomesar/features/models/data/downloads/checksum.dart';
import 'package:pnehomesar/features/models/data/downloads/device_conditions.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/models_cache.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/presentation/hd_copy_controller.dart';
import 'package:pnehomesar/features/settings/presentation/settings_screen.dart';
import 'package:pnehomesar/features/viewer/data/ar_flutter_plugin_viewer_service.dart';
import 'package:pnehomesar/features/viewer/data/camera_permission.dart';
import 'package:pnehomesar/features/viewer/data/glb_inspector.dart';
import 'package:pnehomesar/features/viewer/data/walk_map_loader.dart';
import 'package:pnehomesar/features/viewer/data/walk_settings.dart';
import 'package:pnehomesar/features/viewer/domain/scene_camera.dart';
import 'package:pnehomesar/features/viewer/presentation/orbit_viewer.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

import 'ar_fakes.dart';
import 'download_fakes.dart';
import 'fakes.dart';
import 'viewer_fakes.dart';

/// A phone with plenty of memory. Named so a test can swap it for another.
final Override deviceMemoryOverride = deviceMemoryProvider.overrideWith(
  (ref) async => 8 * 1024 * 1024 * 1024,
);

/// Stands in for the real renderer. Shows which file it was given.
Widget fakeOrbitViewer({
  required String filePath,
  required Color background,
  required ValueChanged<SceneCamera> onLoaded,
  required ValueChanged<Object> onError,
}) => _FakeOrbitViewer(filePath: filePath, onLoaded: onLoaded);

class _FakeOrbitViewer extends StatefulWidget {
  const _FakeOrbitViewer({required this.filePath, required this.onLoaded});

  final String filePath;
  final ValueChanged<SceneCamera> onLoaded;

  @override
  State<_FakeOrbitViewer> createState() => _FakeOrbitViewerState();
}

class _FakeOrbitViewerState extends State<_FakeOrbitViewer> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.onLoaded(FakeSceneCamera()),
    );
  }

  @override
  Widget build(BuildContext context) =>
      Text('3D:${widget.filePath}', key: const Key('fake-orbit-viewer'));
}

/// Overrides that replace everything touching the platform or the network:
/// the HTTP adapter, secure storage, the cache directory and package info.
/// The real client, interceptors, repositories, controllers, router and
/// screens all run.
List<Override> appOverrides({
  required FakeApiAdapter api,
  required InMemorySessionStorage storage,
  required Directory cacheDirectory,
  FakeTransferEngine? engine,
  FakeDeviceConditions? device,
  FakeArViewerService? ar,
  FakeCameraPermission? camera,
  GlbInspector? inspector,
}) => [
  arViewerServiceProvider.overrideWithValue(ar ?? FakeArViewerService()),
  cameraPermissionProvider.overrideWithValue(camera ?? FakeCameraPermission()),
  glbInspectorProvider.overrideWithValue(
    inspector ??
        (_) async => GlbInfo(
          min: Vector3(-5, 0, -4),
          max: Vector3(5, 3, 4),
          triangles: 12,
          textures: 0,
          meshes: 1,
        ),
  ),
  transferEngineProvider.overrideWithValue(
    engine ?? FakeTransferEngine(cacheDirectory),
  ),
  deviceConditionsProvider.overrideWithValue(device ?? FakeDeviceConditions()),
  modelLibraryProvider.overrideWithValue(
    ModelLibrary(baseDirectory: () async => cacheDirectory),
  ),
  // Real hashing runs on another isolate, which a widget test's fake clock
  // cannot wait for. Hash on this one instead.
  fileHasherProvider.overrideWithValue(
    (path) async => sha256.convert(File(path).readAsBytesSync()).toString(),
  ),
  // No GPU in tests: a stand-in that reports "loaded" straight away.
  orbitViewerBuilderProvider.overrideWithValue(fakeOrbitViewer),

  sessionStorageProvider.overrideWithValue(storage),
  dioProvider.overrideWith((ref) {
    final dio = buildDio(
      ref.watch(sessionHolderProvider),
      baseUrl: 'https://api.test/api/v1',
    )..httpClientAdapter = api;
    ref.onDispose(dio.close);
    return dio;
  }),
  modelsCacheProvider.overrideWithValue(
    ModelsCache(directory: () async => cacheDirectory),
  ),
  walkSettingsFileProvider.overrideWithValue(
    () async => File('${cacheDirectory.path}/walk_settings.json'),
  ),
  phoneRotationProvider.overrideWithValue(const Stream.empty()),
  deviceMemoryOverride,
  walkWorldProvider.overrideWith((ref, modelId) async => null),
  packageInfoProvider.overrideWith(
    (ref) async => PackageInfo(
      appName: 'PNEHOMES AR',
      packageName: 'com.raghdkun.pnehomesar',
      version: '1.0.0',
      buildNumber: '1',
    ),
  ),
];

extension PumpApp on WidgetTester {
  /// Lets real asynchronous work finish (the cache file, the fake HTTP
  /// adapter) and the UI catch up. Widget tests run on a fake clock, where
  /// real I/O only advances inside runAsync.
  Future<void> settleIo() async {
    for (var round = 0; round < 25; round++) {
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await pump(const Duration(milliseconds: 100));

      // A few rounds always: the spinner may not have appeared yet.
      if (round >= 4 &&
          find.bySubtype<ProgressIndicator>().evaluate().isEmpty) {
        break;
      }
    }

    await pumpAndSettle();
  }

  /// The whole app, starting at the router's initial location.
  Future<void> pumpApp(List<Override> overrides) => pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: overrides,
      child: const PneHomesApp(),
    ),
  );

  /// Waits for something that depends on real file I/O with no spinner to
  /// watch for (a delete, a rename).
  Future<void> waitFor(Finder finder) async {
    for (var round = 0; round < 100 && finder.evaluate().isEmpty; round++) {
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await pump(const Duration(milliseconds: 50));
    }

    expect(finder, findsWidgets);
  }

  /// One screen with the app theme, for focused widget tests.
  Future<void> pumpScreen(
    Widget screen, {
    List<Override> overrides = const [],
  }) => pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: overrides,
      child: MaterialApp(theme: AppTheme.light, home: screen),
    ),
  );
}
