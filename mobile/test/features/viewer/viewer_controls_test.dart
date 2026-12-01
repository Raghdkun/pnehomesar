import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/viewer/presentation/viewer_controls.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

import '../../helpers/viewer_fakes.dart';

void main() {
  late FakeSceneCamera camera;

  Future<void> pump(WidgetTester tester, {bool reduceMotion = false}) async {
    camera = FakeSceneCamera();

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(400, 800),
            disableAnimations: reduceMotion,
          ),
          child: Scaffold(body: ViewerControls(camera: camera)),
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
      // About one second at 2.5 m/s, in a scene of 10 m per unit.
      expect(moved, inInclusiveRange(0.15, 0.3));
      expect(camera.eye.y, start.y);

      await touch.up();
      await tester.pump(const Duration(milliseconds: 33));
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
