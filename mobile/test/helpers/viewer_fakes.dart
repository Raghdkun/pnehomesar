import 'dart:ui' show Offset;

import 'package:pnehomesar/features/viewer/domain/camera_rig.dart';
import 'package:pnehomesar/features/viewer/domain/scene_camera.dart';
import 'package:vector_math/vector_math_64.dart';

/// A camera with no engine behind it: records where it was pointed.
class FakeSceneCamera implements SceneCamera {
  FakeSceneCamera({SceneInfo? scene})
    : scene =
          scene ??
          // A home 20 m wide, 6 m tall, 16 m deep.
          SceneInfo(size: Vector3(2, 0.6, 1.6), metresPerUnit: 10);

  @override
  final SceneInfo scene;

  final List<({Vector3 eye, Vector3 target})> poses = [];
  ({double near, double far, double aspect, double focalLength})? lens;

  /// What a tap finds under the finger; null is empty background.
  double? depth;

  /// Where each depth reading was asked for, as fractions of the view.
  final List<Offset> probes = [];

  Vector3 get eye => poses.last.eye;
  Vector3 get target => poses.last.target;
  double get distance => (eye - target).length;

  @override
  Future<void> setLens({
    required double near,
    required double far,
    required double aspect,
    required double focalLength,
  }) async =>
      lens = (near: near, far: far, aspect: aspect, focalLength: focalLength);

  @override
  Future<void> setPose(Vector3 eye, Vector3 target) async =>
      poses.add((eye: eye, target: target));

  @override
  Future<double?> depthAt(
    Offset position, {
    required double near,
    required double far,
  }) async {
    probes.add(position);

    return depth;
  }
}
