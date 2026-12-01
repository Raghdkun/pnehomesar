import 'dart:ui' show Offset;

import 'package:pnehomesar/features/viewer/domain/camera_rig.dart';
import 'package:vector_math/vector_math_64.dart';

/// What the on-screen controls need from whichever engine draws the model.
/// The engine side implements this; the controls and the camera maths know
/// nothing else about it.
abstract interface class SceneCamera {
  SceneInfo get scene;

  Future<void> setLens({
    required double near,
    required double far,
    required double aspect,
    required double focalLength,
  });

  Future<void> setPose(Vector3 eye, Vector3 target);

  /// How far in front of the camera plane the surface drawn at [position]
  /// is, in scene units. [position] is a fraction of the view: (0, 0) is
  /// the top-left corner and (1, 1) the bottom-right. Null when nothing is
  /// drawn there or the engine cannot tell.
  Future<double?> depthAt(
    Offset position, {
    required double near,
    required double far,
  });
}
