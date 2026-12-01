import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:pnehomesar/features/viewer/domain/walk_world.dart';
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
  SceneInfo({required this.size, required this.metresPerUnit, Vector3? centre})
    : centre = centre ?? Vector3.zero();

  /// For a file that does not say how big it is: treated as a home 20 m
  /// across.
  SceneInfo.unknown()
    : size = Vector3(2, 1, 2),
      metresPerUnit = 10,
      centre = Vector3.zero();

  /// Width, height and depth of the model in scene units.
  final Vector3 size;

  /// Real metres in one scene unit (one glTF unit is one metre; the view
  /// rescales the model to a fixed size).
  final double metresPerUnit;

  /// Where the scene's origin is in the model's own coordinates, in
  /// metres. Needed to line the walk map up with what is drawn.
  final Vector3 centre;

  /// A point of the scene, in the model's own metres.
  Vector3 toModel(Vector3 scene) => scene * metresPerUnit + centre;

  double heightToModel(double sceneY) => sceneY * metresPerUnit + centre.y;

  double heightToScene(double modelY) => (modelY - centre.y) / metresPerUnit;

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
  CameraRig(this.scene, {double aspect = 0.5, this.world}) {
    this.aspect = aspect;
    orbit = presetState(ViewPreset.home);
  }

  final SceneInfo scene;

  /// The model's walls and floors, when the server has provided them.
  /// With it, walking stops at walls, follows floors and climbs stairs.
  /// Without it, walking passes through everything at one height.
  WalkWorld? world;

  /// How close the walker's centre may come to a wall, in metres.
  static const double bodyRadiusMetres = 0.3;

  /// The tallest step that is simply walked up, in metres. A stair is
  /// about 0.18; a chair seat is 0.45 and must not count as one, or the
  /// walker climbs the furniture.
  static const double stepUpMetres = 0.3;

  /// The furthest drop that is walked down; beyond it is an edge to stop
  /// at, like a balcony.
  static const double maxDropMetres = 1.2;

  /// Lens focal lengths in millimetres (on a 24 mm tall sensor). Indoors a
  /// wider lens shows more of a room, as a phone's wide camera does.
  static const double orbitLens = 28;
  static const double walkLens = 18;

  double get focalLength => mode == ViewerMode.walk ? walkLens : orbitLens;

  double get verticalFov => 2 * math.atan(12 / focalLength);

  static const double eyeHeightMetres = 1.6;
  static const double walkSpeedMetres = 2.2;
  static const double runSpeedMetres = 4.5;
  static const double closestMetres = 1;

  /// Seconds for movement to pick up or die away: long enough not to
  /// jerk, short enough to stop where you meant to.
  static const double _easeSeconds = 0.12;

  double _aspect = 0.5;

  // Walk mode movement.
  Vector3 _velocity = Vector3.zero();
  Vector3? _destination;
  double _heightOffset = 0;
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

    // With a map there is no need to guess from the screen, where the
    // lowest thing in view may be the side of the terrain. Start on the
    // lowest real floor that is not below the ground outdoors: the ground
    // floor inside the home, the lawn outside it, never the basement.
    final map = world;
    if (map != null) {
      final spotInModel = scene.toModel(start);

      if (focused && seen.isNotEmpty) {
        // Zoomed in on something: stand on that.
        final exact = map.floorBelow(
          spotInModel.x,
          spotInModel.z,
          scene.heightToModel(seen.first.y) + stepUpMetres,
        );
        if (exact != null) floorY = scene.heightToScene(exact);
      } else {
        final ground = map.outdoorGround;
        final floors = map.floorsAt(spotInModel.x, spotInModel.z);
        final entry = floors
            .where((height) => ground == null || height >= ground - 0.5)
            .firstOrNull;

        if (entry != null) floorY = scene.heightToScene(entry);
      }
    }

    walkYaw = orbit.yaw;
    walkPitch = 0;
    _velocity = Vector3.zero();
    _destination = null;
    _heightOffset = 0;
    mode = ViewerMode.walk;
    position = Vector3(start.x, floorY + scene.units(eyeHeightMetres), start.z);

    _faceOpenSpace();
  }

  /// Arriving nose to a wall is a poor welcome. Of eight directions, face
  /// the one with the longest clear view, keeping the current one unless
  /// another is clearly better.
  void _faceOpenSpace() {
    final map = world;
    if (map == null) return;

    final from = scene.toModel(position);
    const reach = 12.0;

    double open(double yaw) =>
        map.blockedAt(
          from.x,
          from.y - 0.2,
          from.z,
          -math.sin(yaw),
          -math.cos(yaw),
          reach,
        ) ??
        reach;

    var best = walkYaw;
    var bestOpen = open(walkYaw) * 1.25;

    for (var i = 1; i < 8; i++) {
      final yaw = walkYaw + i * math.pi / 4;
      final distance = open(yaw);

      if (distance > bestOpen) {
        best = yaw;
        bestOpen = distance;
      }
    }

    walkYaw = best;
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

  /// Whether a call to [step] would still change anything with the stick
  /// released: coasting to a stop, gliding to a tapped spot, or settling
  /// onto a new floor height.
  bool get moving =>
      _destination != null ||
      _velocity.length > scene.units(0.02) ||
      (position.y - _restingY).abs() > scene.units(0.005);

  double get _restingY => floorY + scene.units(eyeHeightMetres) + _heightOffset;

  /// Advance walking by [seconds] with the joystick at [stick]: x right,
  /// y forward, each from -1 to 1. Speed eases in and out; pushing the
  /// stick all the way runs.
  void step(Offset stick, double seconds) {
    if (seconds <= 0) return;

    final push = math.min(stick.distance, 1).toDouble();
    var wanted = Vector3.zero();

    if (push > 0.05) {
      // Taking the stick cancels a glide: the user is steering now.
      _destination = null;

      final forward = Vector3(-math.sin(walkYaw), 0, -math.cos(walkYaw));
      final heading = (forward * stick.dy + _right * stick.dx)..normalize();
      final metres = push > 0.92
          ? runSpeedMetres
          : walkSpeedMetres * (push / 0.92);

      wanted = heading * scene.units(metres);
    } else if (_destination case final Vector3 destination) {
      final offset = Vector3(
        destination.x - position.x,
        0,
        destination.z - position.z,
      );
      final metres = offset.length * scene.metresPerUnit;

      if (metres < 0.05) {
        _destination = null;
      } else {
        // Brisk across a room, slowing over the last metre.
        wanted =
            offset.normalized() *
            scene.units((metres * 3).clamp(0.4, runSpeedMetres));
      }
    }

    final ease = 1 - math.exp(-seconds / _easeSeconds);

    _velocity += (wanted - _velocity) * ease;

    var travel = Vector3(_velocity.x, 0, _velocity.z) * seconds;

    if (world != null) {
      final intended = travel.length;
      travel = _aroundWalls(travel);

      // A glide to a tapped spot that runs into a wall is over: it must
      // not push against the wall for ever.
      if (_destination != null &&
          intended > 1e-9 &&
          travel.length < intended * 0.2) {
        _destination = null;
        _velocity = Vector3.zero();
      }
    }

    // Free to step a few metres outside, not to wander off into nothing.
    final half = scene.size * 0.5 + Vector3.all(scene.units(5));
    final x = (position.x + travel.x).clamp(-half.x, half.x);
    final z = (position.z + travel.z).clamp(-half.z, half.z);

    if (_standOn(x, z)) {
      position
        ..x = x
        ..z = z;
    } else {
      // An edge too high to step off: stop here.
      _velocity = Vector3.zero();
      _destination = null;
    }

    position.y += (_restingY - position.y) * ease;
  }

  /// Find the floor at a spot about to be stepped onto, and adopt it.
  /// False when stepping there would mean a fall.
  bool _standOn(double x, double z) {
    final map = world;
    if (map == null) return true;

    final spot = scene.toModel(Vector3(x, 0, z));
    final current = scene.heightToModel(floorY);
    final floor = map.floorBelow(spot.x, spot.z, current + stepUpMetres);

    // Nothing below at all: off the edge of the map (outside the plot).
    // Carry on level rather than trap the walker.
    if (floor == null) return true;

    if (current - floor > maxDropMetres) return false;

    floorY = scene.heightToScene(floor);

    return true;
  }

  /// Shorten a step so it ends a body's width from whatever is in the
  /// way; if blocked, slide along the wall instead of stopping dead.
  Vector3 _aroundWalls(Vector3 travel) {
    if (travel.length < 1e-9) return travel;

    final free = _clearDistance(travel);
    if (free >= travel.length) return travel;

    final along = travel.normalized() * free;
    final rest = travel - along;
    // Whichever of the two level directions is still open.
    final slideX = Vector3(rest.x, 0, 0);
    final slideZ = Vector3(0, 0, rest.z);
    final openX = slideX.length < 1e-9 ? 0.0 : _clearDistance(slideX);
    final openZ = slideZ.length < 1e-9 ? 0.0 : _clearDistance(slideZ);

    if (openX >= slideX.length && slideX.length >= slideZ.length) {
      return along + slideX;
    }
    if (openZ >= slideZ.length) return along + slideZ;
    if (openX >= slideX.length) return along + slideX;

    return along;
  }

  /// How far a step in this direction can go before the body would touch
  /// something, in scene units. Checked at knee, hip and chest height.
  /// The lowest is just above two stair risers: low enough to meet a chair
  /// seat, high enough that the stairs ahead do not look like a wall.
  double _clearDistance(Vector3 travel) {
    final map = world!;
    final length = travel.length;
    final direction = travel / length;
    final from = scene.toModel(position);
    final floor = scene.heightToModel(floorY);
    final reach = length * scene.metresPerUnit + bodyRadiusMetres;
    var clear = length;

    for (final height in const [0.4, 0.9, 1.4]) {
      final hit = map.blockedAt(
        from.x,
        floor + height,
        from.z,
        direction.x,
        direction.z,
        reach,
      );

      if (hit != null) {
        clear = math.min(
          clear,
          math.max(0, scene.units(hit - bodyRadiusMetres)),
        );
      }
    }

    return clear;
  }

  /// Glide to a spot that was tapped. Stops a little short of it, so a tap
  /// on a wall or a sofa walks up to it rather than into it. A spot at a
  /// slightly different height (a step, the next stair, a terrace) becomes
  /// the new floor; one far above or below (a ceiling, a wall high up) only
  /// gives the direction.
  void goTo(Vector3 point) {
    final offset = Vector3(point.x - position.x, 0, point.z - position.z);
    final distance = offset.length;
    final shortBy = scene.units(0.5);

    if (distance <= shortBy) return;

    _destination = position + offset * ((distance - shortBy) / distance);

    // With a walk map the floor is followed step by step on the way.
    if (world == null && (point.y - floorY).abs() <= scene.units(1)) {
      floorY = point.y;
    }
  }

  /// Raise or lower the eye, for upper floors and for looking from above.
  void changeHeight(double metres) {
    if (_changeFloor(up: metres > 0)) return;

    final lowest = scene.groundY + scene.units(0.4);
    final highest = scene.groundY + scene.size.y + scene.units(3);

    _heightOffset =
        (_restingY + scene.units(metres)).clamp(lowest, highest) -
        floorY -
        scene.units(eyeHeightMetres);
    // The arrows act at once; gliding is for walking.
    position.y = _restingY;
  }

  /// With a walk map, the arrows go to the floor above or below this
  /// spot, when there is one.
  bool _changeFloor({required bool up}) {
    final map = world;
    if (map == null) return false;

    final spot = scene.toModel(position);
    final current = scene.heightToModel(floorY);
    final found = up
        ? map.floorBelow(spot.x, spot.z, current + 4.5)
        : map.floorBelow(spot.x, spot.z, current - 1.5);

    // Going up, a surface only counts if there is room to stand under the
    // one above: a table top or a kitchen counter is not a floor.
    if (found == null || (up && found < current + 2)) return false;

    floorY = scene.heightToScene(found);
    _heightOffset = 0;
    _velocity = Vector3.zero();
    _destination = null;
    position.y = _restingY;

    return true;
  }

  /// Eye height above the surface walking started on, in metres.
  double get heightMetres => (_restingY - floorY) * scene.metresPerUnit;
}
