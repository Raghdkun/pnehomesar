// Steps of a walk read better one statement at a time.
// ignore_for_file: cascade_invocations

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/viewer/domain/camera_rig.dart';
import 'package:pnehomesar/features/viewer/domain/walk_world.dart';
import 'package:vector_math/vector_math_64.dart';

import '../../helpers/walk_fakes.dart';

void main() {
  group('the map itself', () {
    // A 20 x 16 m floor at height 0, an upper floor over half of it at
    // 3 m, and a wall across the middle from the floor to 2.5 m.
    WalkWorld world() =>
        (WorldBuilder()
              ..floor(-10, -8, 10, 8, 0)
              ..floor(0, -8, 10, 8, 3)
              ..wall(4, -8, 4, 8, 0, 2.5))
            .build();

    test('finds the floor under a spot', () {
      expect(world().floorBelow(-5, 0, 1), closeTo(0, 1e-6));
    });

    test('finds the highest floor that is below the knees, not above the '
        'head', () {
      // Under the upper floor, standing on the lower one.
      expect(world().floorBelow(5, 0, 0.55), closeTo(0, 1e-6));
      // On the upper floor.
      expect(world().floorBelow(5, 0, 3.55), closeTo(3, 1e-6));
    });

    test('knows where there is nothing to stand on', () {
      expect(world().floorBelow(50, 50, 10), isNull);
      expect(world().floorBelow(-5, 0, -1), isNull);
    });

    test('walls do not count as floor', () {
      expect(world().floorBelow(4, 0, 2), closeTo(0, 1e-6));
    });

    test('a wall blocks a level line, from either side, at the right '
        'distance', () {
      expect(world().blockedAt(1, 1, 0, 1, 0, 10), closeTo(3, 1e-6));
      expect(world().blockedAt(9, 1, 0, -1, 0, 10), closeTo(5, 1e-6));
    });

    test('nothing blocks beyond reach, over the top, or alongside', () {
      expect(world().blockedAt(1, 1, 0, 1, 0, 2.5), isNull);
      expect(world().blockedAt(1, 2.8, 0, 1, 0, 10), isNull);
      expect(world().blockedAt(1, 1, 0, 0, 1, 5), isNull);
    });

    test('floors do not block walking across them', () {
      expect(world().blockedAt(-9, 0, 0, 1, 0, 5), isNull);
    });

    test('reads the server format and rejects anything else', () {
      final builder = WorldBuilder()
        ..floor(-10, -8, 10, 8, 0)
        ..wall(4, -8, 4, 8, 0, 2.5);
      final parsed = WalkWorld.parse(builder.bytes());

      expect(parsed.triangleCount, 4);
      expect(parsed.floorBelow(0, 0, 1), closeTo(0, 1e-6));
      expect(parsed.blockedAt(1, 1, 0, 1, 0, 10), closeTo(3, 1e-6));

      expect(
        () => WalkWorld.parse(Uint8List.fromList('glTF....'.codeUnits)),
        throwsFormatException,
      );
      expect(
        () => WalkWorld.parse(builder.bytes().sublist(0, 60)),
        throwsFormatException,
      );

      // An index pointing past the last corner.
      final damaged = builder.bytes();
      ByteData.sublistView(damaged)
          .setUint32(damaged.length - 4, 999, Endian.little);
      expect(() => WalkWorld.parse(damaged), throwsFormatException);
    });
  });

  group('walking with a map', () {
    // The view shows the home at 10 m per scene unit, centred on (0, 3, 0)
    // of the model: the model's floor at height 0 is scene height -0.3.
    final scene = SceneInfo(
      size: Vector3(2, 0.6, 1.6),
      metresPerUnit: 10,
      centre: Vector3(0, 3, 0),
    );

    CameraRig walker(WalkWorld world, {double x = 0, double z = 0}) {
      final rig = CameraRig(scene, world: world)
        ..orbit = CameraRig(scene).presetState(ViewPreset.right);
      rig.orbit = rig.focusedOn(Vector3(x / 10, 0, z / 10));
      // Facing -X after "right"; turned by each test as needed.
      rig.enterWalk();

      return rig;
    }

    void hold(CameraRig camera, Offset stick, double seconds) {
      for (var t = 0.0; t < seconds - 1e-9; t += 1 / 60) {
        camera.step(stick, 1 / 60);
      }
    }

    /// Position in the model's metres.
    Vector3 at(CameraRig camera) => scene.toModel(camera.position);

    /// Turn to face the given direction on the ground.
    void face(CameraRig camera, double x, double z) {
      // Yaw 0 looks along -Z; the "right" view looks along -X.
      camera.lookBy(-camera.walkYaw, 0);
      camera.lookBy(
        x > 0
            ? -1.5707963267948966
            : x < 0
            ? 1.5707963267948966
            : (z > 0 ? 3.141592653589793 : 0),
        0,
      );
    }

    WorldBuilder room() => WorldBuilder()..floor(-10, -8, 10, 8, 0);

    test('starts standing on the floor the map shows', () {
      final camera = walker(room().build());

      expect(at(camera).y, closeTo(1.6, 1e-6));
    });

    // A plot like the real one: a thick terrain slab with the lawn at 0
    // and its underside at -6, and in the middle a house with a basement
    // floor at -3, a ground floor at 0.7 (slab from 0.3) and an upper
    // floor at 3.7 (ceiling at 3.4) under a roof at 7.
    WorldBuilder plot() => WorldBuilder()
      ..floor(-30, -25, 30, 25, -6)
      ..floor(-30, -25, -6, 25, 0)
      ..floor(6, -25, 30, 25, 0)
      ..floor(-6, -25, 6, -5, 0)
      ..floor(-6, 5, 6, 25, 0)
      ..floor(-6, -5, 6, 5, -3)
      ..floor(-6, -5, 6, 5, 0.3)
      ..floor(-6, -5, 6, 5, 0.7)
      ..floor(-6, -5, 6, 5, 3.4)
      ..floor(-6, -5, 6, 5, 3.7)
      ..floor(-6, -5, 6, 5, 7);

    test('knows the outdoor ground level and which surfaces are floors', () {
      final world = plot().build();

      expect(world.outdoorGround, closeTo(0, 1e-6));
      expect(
        world.surfacesAt(0, 0),
        [-6, -3, 0.3, 0.7, 3.4, 3.7, 7].map((v) => closeTo(v, 1e-6)).toList(),
      );
      // Not the undersides of slabs; the roof counts (nothing above it).
      expect(world.floorsAt(0, 0).map((v) => v.toStringAsFixed(1)), [
        '-6.0',
        '-3.0',
        '0.7',
        '3.7',
        '7.0',
      ]);
    });

    test('from the overview, starts on the ground floor: not in the '
        'basement, whatever was lowest on screen', () {
      final camera = CameraRig(scene, world: plot().build())
        // The side of the terrain slab was the lowest thing in view.
        ..enterWalk(
          surfaces: [
            Vector3(0, scene.heightToScene(7), 0),
            Vector3(0, scene.heightToScene(-4), 2.4),
          ],
        );

      expect(at(camera).y, closeTo(0.7 + 1.6, 1e-6));
    });

    test('outside the house, starts on the lawn', () {
      final camera = CameraRig(scene, world: plot().build());
      camera.orbit = OrbitState(
        target: Vector3(0.8, 0, 0),
        yaw: 0,
        pitch: 0.4,
        distance: camera.fitDistance,
      );
      camera.enterWalk();

      expect(at(camera).x, closeTo(8, 1e-6));
      expect(at(camera).y, closeTo(1.6, 1e-6));
    });

    test('zoomed in on the upper floor, starts there', () {
      final camera = CameraRig(scene, world: plot().build());
      camera.orbit = camera.focusedOn(
        Vector3(0.1, scene.heightToScene(3.7), 0),
      );
      camera.zoomBy(50);
      camera.enterWalk(surfaces: [Vector3(0.1, scene.heightToScene(3.75), 0)]);

      expect(at(camera).y, closeTo(3.7 + 1.6, 1e-6));
    });

    test('starts facing open space, not a wall a step away', () {
      // The "right" view looks along -X; a wall stands 0.5 m that way.
      final world = (room()..wall(-0.5, -8, -0.5, 8, 0, 2.5)).build();
      final camera = walker(world);
      final ahead = camera.pose.target - camera.pose.eye;

      // Turned away from the wall.
      expect(ahead.x, greaterThan(-0.3));
      expect(world.blockedAt(0, 1.4, 0, ahead.x, ahead.z, 5), isNull);
    });

    test('keeps the direction it had when that is open', () {
      final camera = walker(room().build());
      final ahead = camera.pose.target - camera.pose.eye;

      expect(ahead.x, closeTo(-1, 1e-6));
    });

    test('stops short of a wall instead of passing through', () {
      final camera = walker((room()..wall(4, -8, 4, 8, 0, 2.5)).build());
      face(camera, 1, 0);

      hold(camera, const Offset(0, 1), 5);

      expect(at(camera).x, closeTo(4 - 0.3, 0.05));
      expect(at(camera).x, lessThan(4));
    });

    test('slides along a wall when walking into it at an angle', () {
      final camera = walker((room()..wall(4, -8, 4, 8, 0, 2.5)).build());
      face(camera, 1, 0);

      // Forward and to the right: into the wall and along it. (Not for
      // long: the wall is 16 m wide and this is a run.)
      hold(camera, const Offset(0.7, 0.7), 1.6);

      expect(at(camera).x, lessThan(4));
      expect(at(camera).x, greaterThan(3));
      expect(at(camera).z.abs(), greaterThan(2));
    });

    test('is stopped by something sofa-height, but walks under a high '
        'beam', () {
      final sofa = walker((room()..wall(3, -8, 3, 8, 0, 0.8)).build());
      face(sofa, 1, 0);
      hold(sofa, const Offset(0, 1), 4);
      expect(at(sofa).x, lessThan(3));

      final beam = walker((room()..wall(3, -8, 3, 8, 2.2, 2.6)).build());
      face(beam, 1, 0);
      hold(beam, const Offset(0, 1), 4);
      expect(at(beam).x, greaterThan(5));
    });

    test('climbs stairs and comes back down them', () {
      final stairs = room();
      // Ten steps of 18 cm rise and 28 cm going, starting at x = 2.
      for (var i = 0; i < 10; i++) {
        final x = 2 + i * 0.28;
        final y = (i + 1) * 0.18;
        stairs
          ..wall(x, -1, x, 1, i * 0.18, y)
          ..floor(x, -1, x + 0.28, 1, y);
      }
      stairs.floor(2 + 10 * 0.28, -1, 9, 1, 1.8);

      final camera = walker(stairs.build());
      face(camera, 1, 0);
      hold(camera, const Offset(0, 0.9), 4);

      expect(at(camera).x, greaterThan(5));
      expect(at(camera).y, closeTo(1.8 + 1.6, 0.05));

      face(camera, -1, 0);
      hold(camera, const Offset(0, 0.9), 4);

      expect(at(camera).x, lessThan(1.5));
      expect(at(camera).y, closeTo(1.6, 0.05));
    });

    test('stops at the edge of a balcony rather than falling', () {
      // A platform 3 m above a lower floor.
      final world =
          (WorldBuilder()
                ..floor(-10, -8, 2, 8, 3)
                ..floor(2, -8, 10, 8, 0))
              .build();
      final scene3 = SceneInfo(
        size: Vector3(2, 0.6, 1.6),
        metresPerUnit: 10,
        centre: Vector3(0, 6, 0),
      );
      final camera = CameraRig(scene3, world: world)
        ..orbit = CameraRig(scene3).presetState(ViewPreset.left);
      camera.orbit = camera.focusedOn(Vector3(-0.2, 0, 0));
      // Seen on screen: the platform, 3 m up.
      camera.enterWalk(surfaces: [Vector3(-0.2, scene3.heightToScene(3), 0)]);

      hold(camera, const Offset(0, 1), 4);

      expect(scene3.toModel(camera.position).x, lessThan(2.01));
      expect(scene3.toModel(camera.position).y, closeTo(3 + 1.6, 0.05));
    });

    test('steps down a small drop, like from a terrace to the lawn', () {
      final world =
          (WorldBuilder()
                ..floor(-10, -8, 2, 8, 0.4)
                ..floor(2, -8, 10, 8, 0))
              .build();
      final camera = walker(world, x: -2);
      face(camera, 1, 0);

      expect(at(camera).y, closeTo(0.4 + 1.6, 0.01));
      hold(camera, const Offset(0, 1), 3);

      expect(at(camera).x, greaterThan(4));
      expect(at(camera).y, closeTo(1.6, 0.05));
    });

    test('the arrows go to the floor above and back down', () {
      final camera = walker((room()..floor(-5, -4, 5, 4, 3)).build());

      camera.changeHeight(0.5);
      expect(at(camera).y, closeTo(3 + 1.6, 1e-6));

      camera.changeHeight(-0.5);
      expect(at(camera).y, closeTo(1.6, 1e-6));
    });

    test('a table top is not mistaken for the floor above', () {
      final camera = walker((room()..floor(-1, -1, 1, 1, 0.75)).build(), x: 5);

      // Walk to beside... the arrows over a table: stay on this floor,
      // raised by hand as before.
      camera.changeHeight(0.5);
      expect(at(camera).y, closeTo(1.6 + 0.5, 1e-6));
    });

    test('tap-to-go stops at a wall on the way', () {
      final camera = walker((room()..wall(4, -8, 4, 8, 0, 2.5)).build());

      camera.goTo(Vector3(0.8, camera.floorY, 0));
      hold(camera, Offset.zero, 8);

      expect(at(camera).x, lessThan(4));
      expect(camera.moving, isFalse);
    });

    test('without a map, walking is unchanged and passes through', () {
      final camera = CameraRig(scene)..enterWalk();

      hold(camera, const Offset(0, 1), 2);

      expect(camera.position.z.abs(), greaterThan(0.5));
    });
  });
}
