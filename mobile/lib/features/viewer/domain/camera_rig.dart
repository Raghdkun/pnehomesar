import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:vector_math/vector_math_64.dart';

/// How the 3D view is being explored.
enum ViewerMode {
  /// Circling the home from outside, zooming and panning.
  orbit,

  /// Moving through it at eye height.
  walk,
}

/// Ready-made camera positions.
enum ViewPreset { home, front, right, back, left, top }

/// The loaded model as the camera sees it: centred on the origin, Y up.
class SceneInfo {
  const SceneInfo({required this.size, required this.metresPerUnit});

  /// For a file that does not say how big it is: treated as a home 20 m
  /// across.
  SceneInfo.unknown() : size = Vector3(2, 1, 2), metresPerUnit = 10;

  /// Width, height and depth of the model in scene units.
  final Vector3 size;

  /// Real metres in one scene unit (one glTF unit is one metre; the view
  /// rescales the model to a fixed size).
  final double metresPerUnit;

  double get groundY => -size.y / 2;

  /// Scene units for a real length.
  double units(double metres) => metres / metresPerUnit;
}

/// Where the camera is and what it looks at.
class CameraPose {
  const CameraPose(this.eye, this.target);

  final Vector3 eye;
  final Vector3 target;
}

/// The orbit camera's four numbers, so a move can be animated.
class OrbitState {
  const OrbitState({
    required this.target,
    required this.yaw,
    required this.pitch,
    required this.distance,
  });

  /// Part of the way from [a] to [b], turning the short way round.
  factory OrbitState.lerp(OrbitState a, OrbitState b, double t) {
    var turn = (b.yaw - a.yaw) % (2 * math.pi);
    if (turn > math.pi) turn -= 2 * math.pi;

    return OrbitState(
      target: a.target + (b.target - a.target) * t,
      yaw: a.yaw + turn * t,
      pitch: a.pitch + (b.pitch - a.pitch) * t,
      // Distances feel even when they change by ratio, not by amount.
      distance: a.distance * math.pow(b.distance / a.distance, t),
    );
  }

  final Vector3 target;
  final double yaw;
  final double pitch;
  final double distance;
}

/// All camera movement for the 3D view, with no dependency on the
/// rendering engine: gestures go in, a [CameraPose] comes out.
class CameraRig {
  CameraRig(this.scene, {double aspect = 0.5}) {
    this.aspect = aspect;
    orbit = presetState(ViewPreset.home);
  }

  final SceneInfo scene;

  /// Vertical field of view of the engine's default 28 mm lens.
  static final double verticalFov = 2 * math.atan(12 / 28);

  static const double eyeHeightMetres = 1.6;
  static const double walkSpeedMetres = 2.5;
  static const double closestMetres = 1;

  double _aspect = 0.5;
  ViewerMode mode = ViewerMode.orbit;

  late OrbitState orbit;

  // Walk mode.
  Vector3 position = Vector3.zero();

  /// Height of the surface being walked on. The model's lowest point is
  /// not it: terrain is often a thick slab, and floors sit above the lawn.
  double floorY = 0;
  double walkYaw = 0;
  double walkPitch = 0;

  double get aspect => _aspect;

  /// Width divided by height of the view. Changing it (rotating the phone)
  /// changes how far back the camera must be to fit the model.
  set aspect(double value) {
    if (value > 0 && value.isFinite) _aspect = value;
  }

  /// Near and far clipping distances: close enough to stand in a room,
  /// far enough to see the whole plot.
  double get near => scene.units(0.1);
  double get far => maxDistance * 2 + scene.size.length;

  /// Half-angle of the narrower side of the view.
  double get _halfFov =>
      math.min(verticalFov / 2, math.atan(math.tan(verticalFov / 2) * _aspect));

  /// Distance at which the whole model fits in the view.
  ///
  /// Slightly inside the exact fit: the corners of a plot may touch the
  /// edge at some angles, and the home itself is larger on screen.
  double get fitDistance => scene.size.length / 2 / math.sin(_halfFov) * 0.9;

  double get minDistance => scene.units(closestMetres);
  double get maxDistance => fitDistance * 2;

  /// The current zoom, 1.0 being "whole model in view".
  double get zoom => fitDistance / orbit.distance;

  Vector3 get _lookDirection => mode == ViewerMode.walk
      ? _direction(walkYaw, walkPitch)
      : _direction(orbit.yaw, -orbit.pitch);

  /// Unit vector for a heading: yaw 0 looks along -Z, positive pitch up.
  static Vector3 _direction(double yaw, double pitch) => Vector3(
    -math.sin(yaw) * math.cos(pitch),
    math.sin(pitch),
    -math.cos(yaw) * math.cos(pitch),
  );

  Vector3 get _right {
    final yaw = mode == ViewerMode.walk ? walkYaw : orbit.yaw;

    return Vector3(math.cos(yaw), 0, -math.sin(yaw));
  }

  Vector3 get _up => _right.cross(_lookDirection)..normalize();

  CameraPose get pose {
    if (mode == ViewerMode.walk) {
      return CameraPose(position.clone(), position + _lookDirection);
    }

    return CameraPose(
      orbit.target - _lookDirection * orbit.distance,
      orbit.target.clone(),
    );
  }

  // --- Orbit ---------------------------------------------------------------

  OrbitState presetState(ViewPreset preset) {
    const level = 0.18;
    final (yaw, pitch) = switch (preset) {
      ViewPreset.home => (0.58, 0.37),
      ViewPreset.front => (0.0, level),
      ViewPreset.right => (math.pi / 2, level),
      ViewPreset.back => (math.pi, level),
      ViewPreset.left => (-math.pi / 2, level),
      // Just short of straight down, where "up" stops meaning anything.
      ViewPreset.top => (0.0, _maxPitch),
    };

    return OrbitState(
      target: Vector3.zero(),
      yaw: yaw,
      pitch: pitch,
      distance: fitDistance,
    );
  }

  /// Back to the opening view.
  void applyHome() => orbit = presetState(ViewPreset.home);

  static const double _minPitch = 0.02;
  static const double _maxPitch = 1.55;

  /// Turn around the point being looked at. Angles in radians.
  void orbitBy(double yaw, double pitch) {
    orbit = OrbitState(
      target: orbit.target,
      yaw: orbit.yaw + yaw,
      pitch: (orbit.pitch + pitch).clamp(_minPitch, _maxPitch),
      distance: orbit.distance,
    );
  }

  /// Zoom by a factor: 2 halves the distance.
  void zoomBy(double factor) {
    if (factor <= 0 || !factor.isFinite) return;

    orbit = OrbitState(
      target: orbit.target,
      yaw: orbit.yaw,
      pitch: orbit.pitch,
      distance: (orbit.distance / factor).clamp(minDistance, maxDistance),
    );
  }

  /// Slide the view by a finger movement in screen pixels, so the point
  /// under the fingers stays under them.
  void panBy(Offset pixels, Size viewport) {
    if (viewport.height <= 0) return;

    final perPixel =
        2 * orbit.distance * math.tan(verticalFov / 2) / viewport.height;
    final moved =
        orbit.target -
        _right * (pixels.dx * perPixel) +
        _up * (pixels.dy * perPixel);

    orbit = OrbitState(
      target: _insideModel(moved, margin: 1.2),
      yaw: orbit.yaw,
      pitch: orbit.pitch,
      distance: orbit.distance,
    );
  }

  /// Where a double-tap on [point] should take the camera: centred on it
  /// and closer.
  OrbitState focusedOn(Vector3 point) => OrbitState(
    target: _insideModel(point, margin: 1.2),
    yaw: orbit.yaw,
    pitch: orbit.pitch,
    distance: (orbit.distance * 0.4).clamp(minDistance, maxDistance),
  );

  Vector3 _insideModel(Vector3 point, {required double margin}) {
    final half = scene.size * (0.5 * margin);

    return Vector3(
      point.x.clamp(-half.x, half.x),
      point.y.clamp(-half.y, half.y),
      point.z.clamp(-half.z, half.z),
    );
  }

  // --- Picking -------------------------------------------------------------

  /// Direction, in the scene, of the ray through a screen pixel.
  Vector3 rayThrough(Offset pixel, Size viewport) {
    final tanV = math.tan(verticalFov / 2);
    final x = (2 * pixel.dx / viewport.width - 1) * tanV * _aspect;
    final y = (1 - 2 * pixel.dy / viewport.height) * tanV;

    return (_lookDirection + _right * x + _up * y)..normalize();
  }

  /// The point in the scene drawn at [pixel], given how far in front of
  /// the camera plane it is.
  Vector3 pointAt(Offset pixel, Size viewport, double depth) {
    final ray = rayThrough(pixel, viewport);

    return pose.eye + ray * (depth / ray.dot(_lookDirection));
  }

  // --- Walk ----------------------------------------------------------------

  /// Step into the model, facing the way the camera was looking.
  ///
  /// [surfaces] are points on whatever is drawn down the middle of the
  /// screen, from its centre to its bottom edge (see [walkProbes]). They
  /// decide where the feet go. Looking at the whole home from outside, the
  /// centre is usually a roof, so the lowest point seen (the ground in
  /// front) is the floor. Zoomed in on something, that something is: a
  /// double-tap on a balcony followed by "Walk" stands on the balcony.
  void enterWalk({List<Vector3> surfaces = const []}) {
    final seen = [
      for (final point in surfaces)
        if (point.y >= scene.groundY - 1e-6 &&
            point.y <= scene.groundY + scene.size.y + 1e-6)
          point,
    ];
    final focused = orbit.distance <= scene.units(15);
    final spot = seen.isEmpty
        ? orbit.target
        : (focused ? seen.first : _insideModel(orbit.target, margin: 1));

    floorY = seen.isEmpty
        ? scene.groundY
        : (focused
              ? seen.first.y
              : seen.map((point) => point.y).reduce(math.min));

    final start = _insideModel(spot, margin: 1);

    walkYaw = orbit.yaw;
    walkPitch = 0;
    mode = ViewerMode.walk;
    position = Vector3(start.x, floorY + scene.units(eyeHeightMetres), start.z);
  }

  /// Where on the screen to look for surfaces before [enterWalk]: the
  /// centre first, then steps down to near the bottom edge. Fractions of
  /// the view, (0.5, 0.5) being its centre.
  static const List<Offset> walkProbes = [
    Offset(0.5, 0.5),
    Offset(0.5, 0.6),
    Offset(0.5, 0.7),
    Offset(0.5, 0.8),
    Offset(0.5, 0.9),
  ];

  /// Back outside, looking at the spot that was being walked.
  void exitWalk() {
    final spot = Vector3(position.x, 0, position.z);

    mode = ViewerMode.orbit;
    orbit = OrbitState(
      target: _insideModel(spot, margin: 1.2),
      yaw: walkYaw,
      pitch: 0.6,
      distance: (fitDistance * 0.6).clamp(minDistance, maxDistance),
    );
  }

  /// Turn the head. Angles in radians.
  void lookBy(double yaw, double pitch) {
    walkYaw += yaw;
    walkPitch = (walkPitch + pitch).clamp(-1.3, 1.3);
  }

  /// Move for [seconds] with the joystick at [stick]: x right, y forward,
  /// each from -1 to 1.
  void walk(Offset stick, double seconds) {
    final speed = scene.units(walkSpeedMetres) * seconds;
    final forward = Vector3(-math.sin(walkYaw), 0, -math.cos(walkYaw));
    final moved =
        position + forward * (stick.dy * speed) + _right * (stick.dx * speed);

    // Free to step a few metres outside, not to wander off into nothing.
    final half = scene.size * 0.5 + Vector3.all(scene.units(5));

    position = Vector3(
      moved.x.clamp(-half.x, half.x),
      position.y,
      moved.z.clamp(-half.z, half.z),
    );
  }

  /// Raise or lower the eye, for upper floors and for looking from above.
  void changeHeight(double metres) {
    position.y = (position.y + scene.units(metres)).clamp(
      scene.groundY + scene.units(0.4),
      scene.groundY + scene.size.y + scene.units(3),
    );
  }

  /// Eye height above the surface walking started on, in metres.
  double get heightMetres => (position.y - floorY) * scene.metresPerUnit;
}
