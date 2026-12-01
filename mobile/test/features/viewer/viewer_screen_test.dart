import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';
import 'package:pnehomesar/features/viewer/domain/scene_camera.dart';
import 'package:pnehomesar/features/viewer/presentation/orbit_viewer.dart';
import 'package:pnehomesar/features/viewer/presentation/viewer_screen.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/viewer_fakes.dart';

class _Fixed extends DownloadController {
  _Fixed(super.modelId, this.fixed);

  final DownloadState fixed;

  @override
  Future<DownloadState> build() async => fixed;
}

void main() {
  late Directory directory;
  late File file;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('viewer_screen_test');
    file = File('${directory.path}/model.glb')..writeAsStringSync('glTF');
  });

  tearDown(() => directory.deleteSync(recursive: true));

  Future<void> pump(
    WidgetTester tester, {
    required DownloadState state,
    required OrbitViewerBuilder viewer,
  }) async {
    await tester.pumpScreen(
      const ViewerScreen(modelId: 1, title: 'Cedar Villa'),
      overrides: [
        downloadControllerProvider.overrideWith2((id) => _Fixed(id, state)),
        orbitViewerBuilderProvider.overrideWithValue(viewer),
      ],
    );
    await tester.pump();
    await tester.pump();
  }

  DownloadState downloaded() => DownloadState.downloaded(
    path: file.path,
    size: 4,
    checksumSha256: 'a' * 64,
  );

  testWidgets('shows progress until the model has loaded', (tester) async {
    ValueChanged<SceneCamera>? loaded;

    await pump(
      tester,
      state: downloaded(),
      viewer:
          ({
            required filePath,
            required background,
            required onLoaded,
            required onError,
          }) {
            loaded = onLoaded;
            return const SizedBox.expand();
          },
    );

    expect(find.text('Cedar Villa'), findsOneWidget);
    expect(find.text('Preparing the 3D view'), findsOneWidget);
    expect(find.byKey(const Key('viewer-mode')), findsNothing);

    // A large model is slow: say so rather than look frozen.
    await tester.pump(const Duration(seconds: 13));
    expect(find.textContaining('Still loading'), findsOneWidget);

    loaded!(FakeSceneCamera());
    await tester.pump();

    expect(find.textContaining('Still loading'), findsNothing);
    expect(find.byKey(const Key('viewer-mode')), findsOneWidget);
    expect(find.textContaining('Double-tap a spot'), findsOneWidget);
  });

  testWidgets('shows a clear message when the model cannot be displayed, and '
      'can retry', (tester) async {
    var builds = 0;
    ValueChanged<Object>? fail;

    await pump(
      tester,
      state: downloaded(),
      viewer:
          ({
            required filePath,
            required background,
            required onLoaded,
            required onError,
          }) {
            builds++;
            fail = onError;
            return const SizedBox.expand();
          },
    );

    fail!(StateError('out of memory'));
    await tester.pump();

    expect(find.text('This model could not be displayed'), findsOneWidget);
    expect(find.textContaining('enough free memory'), findsOneWidget);
    // The raw error never reaches the user.
    expect(find.textContaining('out of memory'), findsNothing);
    expect(tester.takeException(), isNull);

    final before = builds;
    await tester.tap(find.text('Try again'));
    await tester.pump();

    expect(find.text('Preparing the 3D view'), findsOneWidget);
    expect(builds, greaterThan(before));
  });

  testWidgets('explains when the model is not on the device', (tester) async {
    await pump(
      tester,
      state: const DownloadState.notDownloaded(),
      viewer: ({
        required filePath,
        required background,
        required onLoaded,
        required onError,
      }) => fail('the viewer must not be built'),
    );

    expect(find.text('Not on this device'), findsOneWidget);
  });

  testWidgets('treats a stored file that has vanished as not downloaded', (
    tester,
  ) async {
    file.deleteSync();

    await pump(
      tester,
      state: downloaded(),
      viewer: ({
        required filePath,
        required background,
        required onLoaded,
        required onError,
      }) => fail('the viewer must not be built'),
    );

    expect(find.text('Not on this device'), findsOneWidget);
  });
}
