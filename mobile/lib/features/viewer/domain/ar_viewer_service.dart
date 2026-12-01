import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart';

/// Whether this device can do AR at all.
enum ArAvailability {
  supported,

  /// No ARKit / ARCore on this device. AR modes are hidden.
  unsupported,
}

/// How confident the device is about where it is in the room.
enum ArTracking {
  /// Starting up, or the camera sees too little (dark, blank wall, fast
  /// movement).
  limited,
  normal,
}

sealed class ArEvent {
  const ArEvent();
}

/// The user tapped a detected surface.
final class ArSurfaceTapped extends ArEvent {
  const ArSurfaceTapped(this.surface);

  final ArSurfacePoint surface;
}

final class ArTrackingChanged extends ArEvent {
  const ArTrackingChanged(this.tracking);

  final ArTracking tracking;
}

/// The model could not be loaded into the scene, reported after
/// [ArSession.placeModel] was called (possibly after it returned true:
/// Android loads in the background).
final class ArModelLoadFailed extends ArEvent {
  const ArModelLoadFailed();
}

/// The AR session itself failed (camera taken by another app, and so on).
final class ArSessionFailed extends ArEvent {
  const ArSessionFailed(this.message);

  final String message;
}

/// A point on a real surface, in the session's world coordinates. Opaque to
/// screens: they pass it back to [ArSession.placeModel].
class ArSurfacePoint {
  const ArSurfacePoint(this.worldTransform);

  final Matrix4 worldTransform;
}

/// Where a model sits relative to the surface point it was placed on.
class ArPlacement {
  const ArPlacement({required this.scale, this.rotationY = 0, this.pivot});

  /// 1.0 is life size: one model unit is one metre.
  final double scale;

  /// Rotation around the vertical axis, in radians.
  final double rotationY;

  /// Moves the model so its base is centred on the tapped point, in model
  /// units (before scaling). Exports often have their origin far from the
  /// geometry. Null leaves the model's own origin on the point.
  final Vector3? pivot;

  Vector3 get offset => pivot ?? Vector3.zero();

  ArPlacement copyWith({double? scale, double? rotationY}) => ArPlacement(
    scale: scale ?? this.scale,
    rotationY: rotationY ?? this.rotationY,
    pivot: pivot,
  );

  /// Rotate about the tapped point, then centre, then scale.
  Matrix4 toMatrix() => Matrix4.identity()
    ..rotateY(rotationY)
    ..translateByVector3(offset * scale)
    ..scaleByVector3(Vector3.all(scale));
}

/// One running AR view. Created by the view, owned by the screen.
abstract interface class ArSession {
  Stream<ArEvent> get events;

  /// Whether [ArTrackingChanged] events will ever arrive. Where they do
  /// not, the screen must not wait for one before inviting a tap.
  bool get reportsTracking;

  /// Load the GLB at [filePath] and anchor it to [surface]. Returns false
  /// when the model could not be loaded.
  Future<bool> placeModel({
    required String filePath,
    required ArSurfacePoint surface,
    required ArPlacement placement,
  });

  /// Move, turn or resize the placed model without reloading it.
  Future<void> updatePlacement(ArPlacement placement);

  /// Take the model out of the scene so it can be placed again.
  Future<void> removeModel();

  /// Stop the camera and free the model, textures and tracking data.
  Future<void> dispose();
}

/// The seam between the app and whichever AR plugin is in use. Screens
/// depend only on this file; swapping the plugin means writing one new
/// implementation of this interface.
abstract interface class ArViewerService {
  Future<ArAvailability> availability();

  /// The largest GLB this device can load in AR without the app being
  /// closed for lack of memory, in bytes. Null when the device imposes no
  /// limit of its own beyond the app's general ones.
  Future<int?> maxModelBytes();

  /// The live camera view with surface detection. Calls [onSessionCreated]
  /// once it is running.
  Widget buildView({required ValueChanged<ArSession> onSessionCreated});
}
