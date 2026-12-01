// Steps of a camera move read better one statement at a time.
// ignore_for_file: cascade_invocations

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/viewer/domain/camera_rig.dart';
import 'package:vector_math/vector_math_64.dart';

void main() {
  // A home 20 m wide, 6 m tall, 16 m deep, shown 2 units wide.
  final scene = SceneInfo(size: Vector3(2, 0.6, 1.6), metresPerUnit: 10);
  const viewport = Size(400, 800);

  CameraRig rig() => CameraRig(scene);

  double distance(CameraRig rig) => (rig.pose.eye - rig.pose.target).length;

  group('orbit', () {
    test('opens with the whole model in view', () {
      final camera = rig();

      expect(camera.zoom, closeTo(1, 1e-9));
      expect(camera.pose.target, Vector3.zero());
      // Further away than the model's bounding sphere.
      expect(distance(camera), greaterThan(scene.size.length / 2));
    });

    test('zooms in to one metre from the point, far closer than the '
        'starting distance', () {
      final camera = rig()..zoomBy(1000);

      expect(distance(camera), closeTo(scene.units(1), 1e-9));
      expect(camera.zoom, greaterThan(20));
    });

    test('cannot zoom out until the model is a speck', () {
      final camera = rig()..zoomBy(0.0001);

      expect(distance(camera), closeTo(camera.fitDistance * 2, 1e-9));
    });

    test('ignores nonsense zoom factors', () {
      final camera = rig();
      final before = distance(camera);

      camera
        ..zoomBy(0)
        ..zoomBy(-3)
        ..zoomBy(double.nan);

      expect(distance(camera), before);
    });

    test('turning keeps the distance and never goes under the ground or '
        'over the top', () {
      final camera = rig();
      final before = distance(camera);

      camera.orbitBy(1.2, 10);
      expect(distance(camera), closeTo(before, 1e-9));
      expect(camera.orbit.pitch, lessThan(math.pi / 2));

      camera.orbitBy(0, -10);
      expect(camera.orbit.pitch, greaterThan(0));
      expect(camera.pose.eye.y, greaterThan(camera.pose.target.y));
    });

    test(
      'panning moves the view with the fingers and stays near the model',
      () {
        final camera = rig()..applyHome();
        camera.panBy(const Offset(40, 0), viewport);

        // Dragging right slides the scene right: the target moves left.
        expect(camera.pose.target.dot(Vector3(1, 0, 0)), lessThan(0));

        camera.panBy(const Offset(-1000000, 1000000), viewport);
        expect(camera.pose.target.x.abs(), lessThanOrEqualTo(1.2 + 1e-9));
        expect(camera.pose.target.y.abs(), lessThanOrEqualTo(0.36 + 1e-9));
      },
    );

    test('presets look at the model from each side', () {
      final camera = rig();

      Vector3 eye(ViewPreset preset) {
        camera.orbit = camera.presetState(preset);
        return camera.pose.eye;
      }

      expect(eye(ViewPreset.front).z, greaterThan(1));
      expect(eye(ViewPreset.back).z, lessThan(-1));
      expect(eye(ViewPreset.right).x, greaterThan(1));
      expect(eye(ViewPreset.left).x, lessThan(-1));

      final top = eye(ViewPreset.top);
      expect(top.y, greaterThan(top.x.abs() + top.z.abs()));
    });

    test('a wider screen lets the camera come closer to fit the model', () {
      final portrait = CameraRig(scene).fitDistance;
      final landscape = CameraRig(scene, aspect: 2).fitDistance;

      expect(landscape, lessThan(portrait));
    });
  });

  group('double-tap focus', () {
    test('the centre of the screen at the orbit distance is the target', () {
      final camera = rig();
      final point = camera.pointAt(
        viewport.center(Offset.zero),
        viewport,
        distance(camera),
      );

      expect(point.distanceTo(camera.pose.target), lessThan(1e-9));
    });

    test('a point off-centre is found where it is drawn', () {
      final camera = rig()..orbit = rig().presetState(ViewPreset.front);

      // Right of centre, looking from the front: positive X in the scene.
      final point = camera.pointAt(const Offset(300, 400), viewport, 3);

      expect(point.x, greaterThan(0));
      expect(point.y, closeTo(camera.pose.eye.y - 3 * math.tan(0.18), 0.2));
    });

    test('focusing moves to the spot and comes closer', () {
      final camera = rig();
      final focused = camera.focusedOn(Vector3(0.5, 0, 0.2));

      expect(focused.target, Vector3(0.5, 0, 0.2));
      expect(focused.distance, closeTo(camera.orbit.distance * 0.4, 1e-9));
      expect(focused.yaw, camera.orbit.yaw);
    });
  });

  group('animated moves', () {
    test('turn the short way round', () {
      final a = OrbitState(
        target: Vector3.zero(),
        yaw: 0.1,
        pitch: 0.3,
        distance: 4,
      );
      final b = OrbitState(
        target: Vector3(1, 0, 0),
        yaw: 2 * math.pi - 0.1,
        pitch: 0.5,
        distance: 1,
      );
      final half = OrbitState.lerp(a, b, 0.5);

      expect(half.yaw, closeTo(0, 1e-9));
      expect(half.target.x, closeTo(0.5, 1e-9));
      expect(half.distance, closeTo(2, 1e-9));
      expect(OrbitState.lerp(a, b, 1).distance, closeTo(1, 1e-9));
    });
  });

  group('walk', () {
    test('with nothing seen on screen, starts on the bottom of the model', () {
      final camera = rig()
        ..orbit = rig().focusedOn(Vector3(0.4, 0.1, -0.3))
        ..enterWalk();

      expect(camera.mode, ViewerMode.walk);
      expect(camera.position.x, closeTo(0.4, 1e-9));
      expect(camera.position.z, closeTo(-0.3, 1e-9));
      expect(camera.heightMetres, closeTo(1.6, 1e-9));
      // Looking level.
      expect(camera.pose.target.y, closeTo(camera.pose.eye.y, 1e-9));
    });

    /// Hold the stick for a while, in small frames as the app does.
    void hold(CameraRig camera, Offset stick, double seconds) {
      for (var t = 0.0; t < seconds - 1e-9; t += 1 / 60) {
        camera.step(stick, 1 / 60);
      }
    }

    test('the stick moves forward the way the camera faces, at walking '
        'pace', () {
      final camera = rig()
        ..orbit = rig().presetState(ViewPreset.front)
        ..enterWalk();
      final start = camera.position.clone();

      hold(camera, const Offset(0, 0.92), 2);

      // Facing -Z from the front. 2.2 m/s for 2 s, less the moment it
      // takes to get going: a little under 4.4 m (0.44 units).
      expect(start.z - camera.position.z, inInclusiveRange(0.40, 0.44));
      expect(camera.position.x, closeTo(start.x, 1e-9));
      expect(camera.position.y, closeTo(start.y, 1e-9));
    });

    test('pushing the stick all the way runs', () {
      final walker = rig()..enterWalk();
      final runner = rig()..enterWalk();

      hold(walker, const Offset(0, 0.8), 2);
      hold(runner, const Offset(0, 1), 2);

      expect(
        runner.position.z.abs(),
        greaterThan(walker.position.z.abs() * 1.8),
      );
    });

    test('movement eases in and coasts to a stop instead of jerking', () {
      final camera = rig()..enterWalk();

      camera.step(const Offset(0, 0.92), 1 / 60);
      final firstFrame = camera.position.z.abs();
      // Full speed would cover 2.2 m/s / 60 = 0.0037 units in one frame.
      expect(firstFrame, lessThan(0.0037 * 0.3));

      hold(camera, const Offset(0, 0.92), 1);
      final released = camera.position.z;
      expect(camera.moving, isTrue);

      hold(camera, Offset.zero, 1);
      // Carried on a little after release, then came to rest.
      expect(camera.position.z, lessThan(released));
      expect((camera.position.z - released).abs(), lessThan(0.05));
      expect(camera.moving, isFalse);
    });

    test('cannot wander far from the home', () {
      final camera = rig()..enterWalk();

      hold(camera, const Offset(0, 1), 60);

      expect(camera.position.z, closeTo(-(0.8 + 0.5), 1e-9));
    });

    test('a tapped spot is walked to, stopping just short of it', () {
      final camera = rig()..enterWalk();
      final floor = camera.floorY;

      camera.goTo(Vector3(0.6, floor, 0));
      expect(camera.moving, isTrue);
      hold(camera, Offset.zero, 6);

      // Half a metre (0.05 units) short of the spot.
      expect(camera.position.x, closeTo(0.55, 0.01));
      expect(camera.position.z, closeTo(0, 1e-6));
      expect(camera.moving, isFalse);
    });

    test('a tapped step becomes the new floor; a tapped ceiling does not', () {
      final camera = rig()..enterWalk();
      final floor = camera.floorY;

      // A stair 0.3 m up.
      camera.goTo(Vector3(0.3, floor + 0.03, 0));
      hold(camera, Offset.zero, 4);
      expect(camera.floorY, closeTo(floor + 0.03, 1e-9));
      expect(camera.position.y, closeTo(floor + 0.03 + 0.16, 1e-3));

      // A point 2.5 m above: walk towards it, stay on this floor.
      camera.goTo(Vector3(0.3, floor + 0.28, -0.5));
      hold(camera, Offset.zero, 4);
      expect(camera.floorY, closeTo(floor + 0.03, 1e-9));
      expect(camera.position.z, lessThan(-0.3));
    });

    test('taking the stick cancels a tap-to-go', () {
      final camera = rig()
        ..orbit = rig().presetState(ViewPreset.front)
        ..enterWalk();

      // Head for a spot 9 m to the right, then push the stick forward.
      camera.goTo(Vector3(0.9, camera.floorY, 0));
      hold(camera, Offset.zero, 0.3);
      hold(camera, const Offset(0, 1), 0.5);
      hold(camera, Offset.zero, 3);

      // Went forward instead, and never got near the tapped spot.
      expect(camera.position.z, lessThan(-0.1));
      expect(camera.position.x, lessThan(0.2));
      expect(camera.moving, isFalse);
    });

    test('a tap right at your feet does nothing', () {
      final camera = rig()..enterWalk();

      camera.goTo(camera.position + Vector3(0.01, 0, 0));

      expect(camera.moving, isFalse);
    });

    test('walking uses a wider lens than looking from outside', () {
      final camera = rig();
      final outside = camera.verticalFov;

      camera.enterWalk();
      expect(camera.verticalFov, greaterThan(outside * 1.3));

      camera.exitWalk();
      expect(camera.verticalFov, outside);
    });

    test('looking turns the head without moving, and stops short of '
        'straight up', () {
      final camera = rig()..enterWalk();
      final start = camera.position.clone();

      camera.lookBy(0.5, 99);

      expect(camera.position, start);
      expect(camera.walkPitch, lessThan(math.pi / 2));
      expect(camera.pose.target.y, greaterThan(camera.pose.eye.y));
    });

    test('goes up a floor and back, within the building', () {
      final camera = rig()..enterWalk();

      camera.changeHeight(3);
      expect(camera.heightMetres, closeTo(4.6, 1e-9));

      camera.changeHeight(1000);
      expect(camera.heightMetres, closeTo(6 + 3, 1e-9));

      camera.changeHeight(-1000);
      expect(camera.heightMetres, closeTo(0.4, 1e-9));
    });

    test('leaving looks back at the spot from outside', () {
      final camera = rig()..enterWalk();
      hold(camera, const Offset(1, 0), 1);
      camera.exitWalk();

      expect(camera.mode, ViewerMode.orbit);
      expect(camera.pose.target.x, closeTo(camera.position.x, 1e-9));
      expect(distance(camera), greaterThan(scene.units(5)));
    });
  });

  group('finding the ground when walking starts', () {
    test('from the overview, stands on the lowest thing seen: the ground '
        'in front, not the roof in the middle', () {
      final camera = rig()
        ..enterWalk(
          surfaces: [
            Vector3(0, 0.25, 0), // roof at the centre of the screen
            Vector3(0.1, 0.1, 0.3), // a wall
            Vector3(0.2, -0.12, 0.6), // lawn: above the slab's underside
            Vector3(0.2, -0.12, 0.7),
          ],
        );

      expect(camera.floorY, closeTo(-0.12, 1e-9));
      expect(camera.position.y, closeTo(-0.12 + 0.16, 1e-9));
      // Still at the spot the view was centred on.
      expect(camera.position.x, closeTo(0, 1e-9));
      expect(camera.heightMetres, closeTo(1.6, 1e-9));
    });

    test('zoomed in on something, stands on that', () {
      final camera = rig();
      camera.orbit = camera.focusedOn(Vector3(0.5, 0.2, 0.1));
      camera.zoomBy(10);
      camera.enterWalk(
        surfaces: [
          Vector3(0.5, 0.2, 0.1), // the balcony that was double-tapped
          Vector3(0.5, -0.12, 0.4), // lawn below it
        ],
      );

      expect(camera.floorY, closeTo(0.2, 1e-9));
      expect(camera.position.x, closeTo(0.5, 1e-9));
      expect(camera.position.z, closeTo(0.1, 1e-9));
    });

    test('ignores impossible readings outside the model', () {
      final camera = rig()..enterWalk(surfaces: [Vector3(0, -40, 0)]);

      expect(camera.floorY, closeTo(scene.groundY, 1e-9));
    });
  });

  test('clipping distances allow standing in a room and seeing the plot', () {
    final camera = rig();

    expect(camera.near * scene.metresPerUnit, lessThanOrEqualTo(0.1));
    expect(camera.far, greaterThan(camera.maxDistance + scene.size.length / 2));
  });
}
