import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';
import 'package:pnehomesar/features/viewer/data/ar_flutter_plugin_viewer_service.dart';
import 'package:pnehomesar/features/viewer/data/camera_permission.dart';
import 'package:pnehomesar/features/viewer/data/glb_inspector.dart';
import 'package:pnehomesar/features/viewer/domain/ar_viewer_service.dart';
import 'package:pnehomesar/features/viewer/presentation/ar_screen.dart';
import 'package:vector_math/vector_math_64.dart';

import '../../helpers/ar_fakes.dart';
import '../../helpers/pump_app.dart';

class _Fixed extends DownloadController {
  _Fixed(super.modelId, this.fixed);

  final DownloadState fixed;

  @override
  Future<DownloadState> build() async => fixed;
}

void main() {
  late Directory directory;
  late File file;
  late FakeArViewerService ar;
  late FakeCameraPermission camera;

  // A house 20 m wide whose origin is 100 m away from its geometry.
  final info = GlbInfo(
    min: Vector3(90, 0, -5),
    max: Vector3(110, 6, 5),
    triangles: 5000,
    textures: 3,
    meshes: 1,
  );

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ar_screen_test');
    file = File('${directory.path}/model.glb')..writeAsStringSync('glTF');
    ar = FakeArViewerService();
    camera = FakeCameraPermission();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  Future<void> pump(
    WidgetTester tester, {
    ArMode mode = ArMode.tabletop,
    bool downloaded = true,
  }) async {
    await tester.pumpScreen(
      ArScreen(modelId: 1, mode: mode, title: 'Cedar Villa'),
      overrides: [
        downloadControllerProvider.overrideWith2(
          (id) => _Fixed(
            id,
            downloaded
                ? DownloadState.downloaded(
                    path: file.path,
                    size: 4,
                    checksumSha256: 'a' * 64,
                  )
                : const DownloadState.notDownloaded(),
          ),
        ),
        arViewerServiceProvider.overrideWithValue(ar),
        cameraPermissionProvider.overrideWithValue(camera),
        glbInspectorProvider.overrideWithValue((_) async => info),
      ],
    );
    await tester.pumpAndSettle();
  }

  Future<void> place(WidgetTester tester) async {
    ar.session.tapSurface();
    await tester.pumpAndSettle();
  }

  String hint(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(const Key('ar-hint')),
          matching: find.byType(Text),
        ),
      )
      .data!;

  group('camera permission', () {
    testWidgets('asks on first use and opens AR when granted', (tester) async {
      camera = FakeCameraPermission(
        current: CameraAccess.denied,
        afterRequest: CameraAccess.granted,
      );

      await pump(tester);

      expect(camera.requests, 1);
      expect(find.byKey(const Key('fake-ar-view')), findsOneWidget);
    });

    testWidgets('explains and lets the user try again when denied', (
      tester,
    ) async {
      camera = FakeCameraPermission(current: CameraAccess.denied);

      await pump(tester);

      expect(find.text('Camera access is needed'), findsOneWidget);
      expect(find.byKey(const Key('fake-ar-view')), findsNothing);

      camera.afterRequest = CameraAccess.granted;
      await tester.tap(find.text('Allow camera'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fake-ar-view')), findsOneWidget);
    });

    testWidgets('sends the user to Settings when permanently denied', (
      tester,
    ) async {
      camera = FakeCameraPermission(current: CameraAccess.blocked);

      await pump(tester);

      expect(find.text('Camera access is turned off'), findsOneWidget);
      // No system prompt is possible, so none is attempted.
      expect(camera.requests, 0);

      await tester.tap(find.text('Open Settings'));
      await tester.pump();

      expect(camera.settingsOpened, 1);
    });

    testWidgets('picks up a permission granted in Settings on return', (
      tester,
    ) async {
      camera = FakeCameraPermission(current: CameraAccess.blocked);
      await pump(tester);

      camera.current = CameraAccess.granted;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fake-ar-view')), findsOneWidget);
    });
  });

  testWidgets('guides the user from scanning to placed', (tester) async {
    await pump(tester);

    expect(hint(tester), contains('Move your phone slowly'));
    expect(find.byKey(const Key('ar-reposition')), findsNothing);

    ar.session.emit(const ArTrackingChanged(ArTracking.normal));
    await tester.pump();

    expect(hint(tester), contains('Tap a table or the floor'));

    await place(tester);

    expect(hint(tester), contains('Pinch to resize'));
    expect(ar.session.placedFile, file.path);
    expect(find.byKey(const Key('ar-reposition')), findsOneWidget);
    expect(find.byKey(const Key('ar-reset')), findsOneWidget);
  });

  testWidgets('tabletop: scales the model to fit a table and centres it', (
    tester,
  ) async {
    await pump(tester);
    await place(tester);

    final placement = ar.session.placement!;

    // 20 m wide shown 0.4 m wide is 1:50.
    expect(placement.scale, closeTo(0.02, 1e-9));
    expect(find.text('Scale 1:50'), findsOneWidget);

    // The geometry is 100 m from the origin; its base centre must land on
    // the tapped point.
    final base = placement.toMatrix().transformed3(Vector3(100, 0, 0));
    expect(base.length, closeTo(0, 1e-9));
  });

  testWidgets('life-size: places at exactly 1:1 on the floor', (tester) async {
    await pump(tester, mode: ArMode.lifeSize);
    ar.session.emit(const ArTrackingChanged(ArTracking.normal));
    await tester.pump();

    expect(hint(tester), contains('full size'));

    await place(tester);

    final placement = ar.session.placement!;
    expect(placement.scale, 1);
    expect(find.text('Life size 1:1'), findsOneWidget);
    expect(hint(tester), contains('Walk through it'));

    // One model metre stays one real metre.
    final a = placement.toMatrix().transformed3(Vector3(100, 0, 0));
    final b = placement.toMatrix().transformed3(Vector3(101, 0, 0));
    expect((b - a).length, closeTo(1, 1e-9));
    // The floor of the model sits on the tapped surface.
    expect(a.y, closeTo(0, 1e-9));
  });

  testWidgets('pinch resizes and twist rotates in tabletop mode', (
    tester,
  ) async {
    await pump(tester);
    await place(tester);

    final center = tester.getCenter(find.byKey(const Key('ar-gestures')));
    final one = await tester.startGesture(center - const Offset(40, 0));
    final two = await tester.startGesture(center + const Offset(40, 0));
    await tester.pump();

    // Spread the fingers to twice the distance: twice the size.
    await one.moveTo(center - const Offset(80, 0));
    await two.moveTo(center + const Offset(80, 0));
    await tester.pump();

    expect(ar.session.placement!.scale, closeTo(0.04, 0.004));
    expect(find.text('Scale 1:25'), findsOneWidget);

    // Turn the fingers a quarter of a circle.
    await one.moveTo(center - const Offset(0, 80));
    await two.moveTo(center + const Offset(0, 80));
    await tester.pump();

    // A quarter turn either way round: 90 or 270 degrees.
    expect(math.cos(ar.session.placement!.rotationY).abs(), lessThan(0.05));

    await one.up();
    await two.up();
    await tester.pump();

    // Reset returns to the starting size and angle.
    await tester.tap(find.byKey(const Key('ar-reset')));
    await tester.pumpAndSettle();

    expect(ar.session.placement!.scale, closeTo(0.02, 1e-9));
    expect(ar.session.placement!.rotationY, 0);
  });

  testWidgets('life-size ignores pinch but still rotates', (tester) async {
    await pump(tester, mode: ArMode.lifeSize);
    await place(tester);

    final center = tester.getCenter(find.byKey(const Key('ar-gestures')));
    final one = await tester.startGesture(center - const Offset(40, 0));
    final two = await tester.startGesture(center + const Offset(40, 0));
    await tester.pump();
    await one.moveTo(center - const Offset(0, 120));
    await two.moveTo(center + const Offset(0, 120));
    await tester.pump();

    expect(ar.session.placement!.scale, 1);
    expect(math.cos(ar.session.placement!.rotationY).abs(), lessThan(0.05));

    await one.up();
    await two.up();
  });

  testWidgets('reposition removes the model and waits for a new tap', (
    tester,
  ) async {
    await pump(tester);
    await place(tester);
    final removalsBefore = ar.session.removals;

    await tester.tap(find.byKey(const Key('ar-reposition')));
    await tester.pumpAndSettle();

    expect(ar.session.removals, greaterThan(removalsBefore));
    expect(find.byKey(const Key('ar-reposition')), findsNothing);
    // No gesture layer now: taps must reach the AR view again.
    expect(find.byKey(const Key('ar-gestures')), findsNothing);

    await place(tester);

    expect(find.byKey(const Key('ar-reposition')), findsOneWidget);
  });

  testWidgets('keeps the chosen size when repositioning', (tester) async {
    await pump(tester);
    await place(tester);

    final center = tester.getCenter(find.byKey(const Key('ar-gestures')));
    final one = await tester.startGesture(center - const Offset(40, 0));
    final two = await tester.startGesture(center + const Offset(40, 0));
    await tester.pump();
    await one.moveTo(center - const Offset(80, 0));
    await two.moveTo(center + const Offset(80, 0));
    await tester.pump();
    await one.up();
    await two.up();
    final chosen = ar.session.placement!.scale;

    await tester.tap(find.byKey(const Key('ar-reposition')));
    await tester.pumpAndSettle();
    await place(tester);

    expect(ar.session.placement!.scale, chosen);
  });

  testWidgets('shows a clear message when the model cannot be loaded, and '
      'can retry', (tester) async {
    ar.session.placeSucceeds = false;
    await pump(tester);
    await place(tester);

    expect(hint(tester), contains('could not be shown in AR'));
    expect(hint(tester), contains('3D view'));
    expect(tester.takeException(), isNull);

    ar.session.placeSucceeds = true;
    await tester.tap(find.byKey(const Key('ar-retry')));
    await tester.pumpAndSettle();

    expect(hint(tester), contains('Pinch to resize'));
  });

  testWidgets('invites a tap at once where tracking is never reported (iOS)', (
    tester,
  ) async {
    ar.session.reportsTracking = false;
    await pump(tester);

    expect(hint(tester), contains('Tap a table or the floor'));
  });

  testWidgets('takes the model back when it fails to load after being '
      'reported as placed (Android)', (tester) async {
    await pump(tester);
    await place(tester);

    expect(hint(tester), contains('Pinch to resize'));

    ar.session.emit(const ArModelLoadFailed());
    await tester.pump();

    expect(hint(tester), contains('could not be shown in AR'));
    expect(ar.session.removals, greaterThan(0));
    expect(find.byKey(const Key('ar-retry')), findsOneWidget);
    expect(find.byKey(const Key('ar-gestures')), findsNothing);
  });

  testWidgets('a second tap while placed does not place a second model', (
    tester,
  ) async {
    await pump(tester);
    await place(tester);
    final first = ar.session.placement;

    await place(tester);

    expect(ar.session.placement, same(first));
  });

  testWidgets('frees the AR session when the screen closes', (tester) async {
    await pump(tester);
    await place(tester);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(ar.session.disposed, isTrue);
  });

  testWidgets('explains when the model is not on the device', (tester) async {
    await pump(tester, downloaded: false);

    expect(find.text('Not on this device'), findsOneWidget);
    expect(ar.viewsBuilt, 0);
    // The camera is not requested for something that cannot be shown.
    expect(find.byKey(const Key('fake-ar-view')), findsNothing);
  });
}
