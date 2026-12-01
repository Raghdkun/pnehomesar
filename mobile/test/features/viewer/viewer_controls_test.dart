import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/viewer/data/walk_settings.dart';
import 'package:pnehomesar/features/viewer/presentation/viewer_controls.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

import '../../helpers/viewer_fakes.dart';

void main() {
  late FakeSceneCamera camera;
  late Directory directory;
  late StreamController<({double x, double y})> rotation;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('viewer_controls_test');
    rotation = StreamController.broadcast(sync: true);
  });

  tearDown(() async {
    await rotation.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> pump(WidgetTester tester, {bool reduceMotion = false}) async {
    camera = FakeSceneCamera();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walkSettingsFileProvider.overrideWithValue(
            () async => File('${directory.path}/walk_settings.json'),
          ),
          phoneRotationProvider.overrideWithValue(rotation.stream),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(400, 800),
              disableAnimations: reduceMotion,
            ),
            child: Scaffold(body: ViewerControls(camera: camera)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Lets an animated camera move finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  final gestures = find.byKey(const Key('viewer-gestures'));

  testWidgets('sets up the lens and frames the whole model', (tester) async {
    await pump(tester);

    expect(camera.lens, isNotNull);
    // Close enough to stand in a room: 10 cm, in a scene of 10 m per unit.
    expect(camera.lens!.near, closeTo(0.01, 1e-9));
    expect(camera.target, Vector3.zero());
    expect(camera.distance, greaterThan(1.3));
  });

  testWidgets('pinch zooms in far closer than the starting distance', (
    tester,
  ) async {
    await pump(tester);
    final start = camera.distance;
    final centre = tester.getCenter(gestures);

    final one = await tester.startGesture(centre - const Offset(20, 0));
    final two = await tester.startGesture(centre + const Offset(20, 0));
    for (var spread = 40.0; spread <= 380; spread += 20) {
      await one.moveTo(centre - Offset(spread / 2, 0));
      await two.moveTo(centre + Offset(spread / 2, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await one.up();
    await two.up();
    await tester.pump(const Duration(milliseconds: 50));

    expect(camera.distance, lessThan(start / 5));
  });

  testWidgets('one finger turns around the model without changing the '
      'distance', (tester) async {
    await pump(tester);
    final start = camera.distance;
    final before = camera.eye.clone();

    await tester.drag(gestures, const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 50));

    expect(camera.eye.distanceTo(before), greaterThan(0.5));
    expect(camera.distance, closeTo(start, 1e-6));
    expect(camera.target, Vector3.zero());
  });

  testWidgets('zoom buttons do what pinching does', (tester) async {
    await pump(tester);
    final start = camera.distance;

    await tester.tap(find.byKey(const Key('viewer-zoom-in')));
    await settle(tester);
    expect(camera.distance, closeTo(start / 1.6, 1e-3));

    await tester.tap(find.byKey(const Key('viewer-zoom-out')));
    await settle(tester);
    expect(camera.distance, closeTo(start, 1e-3));
    expect(find.byTooltip('Zoom in'), findsOneWidget);
  });

  testWidgets('ready-made views move the camera to that side', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('viewer-preset-front')));
    await settle(tester);
    expect(camera.eye.z, greaterThan(1));
    expect(camera.eye.x.abs(), lessThan(1e-3));

    await tester.tap(find.byKey(const Key('viewer-preset-right')));
    await settle(tester);
    expect(camera.eye.x, greaterThan(1));

    await tester.tap(find.byKey(const Key('viewer-zoom-in')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('viewer-preset-home')));
    await settle(tester);
    expect(camera.target, Vector3.zero());
    expect(camera.eye.x, greaterThan(0));
    expect(camera.eye.z, greaterThan(0));
  });

  testWidgets('double-tap on the model flies to that spot', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('viewer-preset-front')));
    await settle(tester);
    final start = camera.distance;

    // Something is drawn there, as far away as the centre of the model.
    camera.depth = start;
    final spot = tester.getCenter(gestures) + const Offset(80, 0);
    await tester.tapAt(spot);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(spot);
    await settle(tester);

    expect(camera.target.x, greaterThan(0.1));
    expect(camera.distance, closeTo(start * 0.4, 1e-3));
  });

  testWidgets('double-tap on empty background just zooms in', (tester) async {
    await pump(tester);
    final start = camera.distance;

    camera.depth = null;
    final spot = tester.getCenter(gestures) + const Offset(80, -150);
    await tester.tapAt(spot);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(spot);
    await settle(tester);

    expect(camera.target, Vector3.zero());
    expect(camera.distance, closeTo(start / 2, 1e-3));
  });

  testWidgets('with reduced motion the camera jumps instead of gliding', (
    tester,
  ) async {
    await pump(tester, reduceMotion: true);

    await tester.tap(find.byKey(const Key('viewer-preset-back')));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));

    expect(camera.eye.z, lessThan(-1));
  });

  group('walking', () {
    Future<void> enter(WidgetTester tester) async {
      await tester.tap(find.text('Walk inside'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('switches to a joystick and height buttons', (tester) async {
      await pump(tester);

      expect(find.byKey(const Key('viewer-joystick')), findsNothing);

      await enter(tester);

      expect(find.byKey(const Key('viewer-joystick')), findsOneWidget);
      expect(find.byKey(const Key('viewer-zoom-in')), findsNothing);
      expect(find.byKey(const Key('viewer-preset-front')), findsNothing);
      expect(find.text('1.6 m'), findsOneWidget);
      // Looking level, from eye height.
      expect(camera.eye.y, closeTo(camera.target.y, 1e-9));
    });

    testWidgets('stands on the ground found on screen, not on the bottom of '
        'the model', (tester) async {
      await pump(tester);
      camera.depth = camera.distance;

      await enter(tester);

      // The model's lowest point is y = -0.3; the surface seen is higher.
      expect(camera.eye.y, greaterThan(-0.3 + 0.16 + 0.01));
    });

    testWidgets('the stick moves forward while held and stops when released', (
      tester,
    ) async {
      await pump(tester);
      await enter(tester);
      final start = camera.eye.clone();

      final stick = tester.getCenter(find.byKey(const Key('viewer-joystick')));
      final touch = await tester.startGesture(stick);
      await touch.moveBy(const Offset(0, -30));
      await touch.moveBy(const Offset(0, -30));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }

      final moved = camera.eye.distanceTo(start);
      // About one second with the stick pushed fully (running, 4.5 m/s),
      // in a scene of 10 m per unit.
      expect(moved, inInclusiveRange(0.3, 0.46));
      expect(camera.eye.y, closeTo(start.y, 1e-6));

      await touch.up();
      // Coasts briefly, then stands still.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }
      final stopped = camera.eye.clone();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }

      expect(camera.eye.distanceTo(stopped), lessThan(1e-9));
    });

    testWidgets('dragging the view turns the head without moving', (
      tester,
    ) async {
      await pump(tester);
      await enter(tester);
      final eye = camera.eye.clone();
      final target = camera.target.clone();

      await tester.dragFrom(
        tester.getCenter(gestures) - const Offset(0, 100),
        const Offset(-100, 0),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(camera.eye.distanceTo(eye), lessThan(1e-9));
      expect(camera.target.distanceTo(target), greaterThan(0.1));
    });

    testWidgets('arrows raise and lower the eye', (tester) async {
      await pump(tester);
      await enter(tester);
      final start = camera.eye.y;

      await tester.tap(find.byKey(const Key('viewer-height-up')));
      await tester.pump(const Duration(milliseconds: 50));

      expect(camera.eye.y, closeTo(start + 0.05, 1e-9));
      expect(find.text('2.1 m'), findsOneWidget);

      await tester.tap(find.byKey(const Key('viewer-height-down')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('1.6 m'), findsOneWidget);
    });

    testWidgets('uses a wider lens indoors and the normal one outside', (
      tester,
    ) async {
      await pump(tester);
      final outside = camera.lens!.focalLength;

      await enter(tester);
      expect(camera.lens!.focalLength, lessThan(outside));

      await tester.tap(find.text('Look around'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(camera.lens!.focalLength, outside);
    });

    testWidgets('tapping the floor walks there', (tester) async {
      await pump(tester);
      await enter(tester);
      final start = camera.eye.clone();

      // Something is drawn 4 m ahead of where the finger lands.
      camera.depth = 0.4;
      await tester.tapAt(tester.getCenter(gestures) + const Offset(0, 60));
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }

      expect(camera.eye.distanceTo(start), inInclusiveRange(0.25, 0.45));

      final rested = camera.eye.clone();
      await tester.pump(const Duration(milliseconds: 200));
      expect(camera.eye.distanceTo(rested), lessThan(1e-9));
    });

    testWidgets('tapping empty background does not move you', (tester) async {
      await pump(tester);
      await enter(tester);
      final start = camera.eye.clone();

      camera.depth = null;
      await tester.tapAt(tester.getCenter(gestures));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }

      expect(camera.eye.distanceTo(start), lessThan(1e-9));
    });

    testWidgets('settings change how dragging looks around, and are kept', (
      tester,
    ) async {
      await pump(tester);
      await enter(tester);

      Future<double> dragUp() async {
        final before = camera.target.y - camera.eye.y;
        await tester.dragFrom(
          tester.getCenter(gestures) - const Offset(0, 100),
          const Offset(0, -60),
        );
        await tester.pump(const Duration(milliseconds: 50));
        return (camera.target.y - camera.eye.y) - before;
      }

      // By default dragging up moves the scene up: the view tips down.
      expect(await dragUp(), lessThan(0));

      await tester.tap(find.byKey(const Key('viewer-walk-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('walk-invert')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 100));
      await tester.pumpAndSettle();

      expect(await dragUp(), greaterThan(0));

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(
        File('${directory.path}/walk_settings.json').readAsStringSync(),
        contains('"invert_look":true'),
      );
    });

    testWidgets('turning the phone looks around only when switched on', (
      tester,
    ) async {
      await pump(tester);
      await enter(tester);
      final target = camera.target.clone();

      Future<void> turnPhone() async {
        for (var i = 0; i < 10; i++) {
          rotation.add((x: 0, y: 1));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        await tester.pump(const Duration(milliseconds: 50));
      }

      await turnPhone();
      expect(camera.target.distanceTo(target), lessThan(1e-9));

      await tester.tap(find.byKey(const Key('viewer-walk-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('walk-motion')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 100));
      await tester.pumpAndSettle();

      await turnPhone();
      expect(camera.target.distanceTo(target), greaterThan(0.05));
      // Turning the head, not moving the feet.
      expect(camera.eye.x, closeTo(0, 1e-6));
    });

    testWidgets('"Look around" returns to the outside view', (tester) async {
      await pump(tester);
      await enter(tester);

      await tester.tap(find.text('Look around'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('viewer-joystick')), findsNothing);
      expect(find.byKey(const Key('viewer-zoom-in')), findsOneWidget);
      expect(camera.distance, greaterThan(0.5));
    });
  });
}
