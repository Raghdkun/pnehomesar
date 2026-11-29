import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

enum CameraAccess {
  granted,

  /// Not granted yet, or refused this time: asking again is possible.
  denied,

  /// Refused for good (Android "Don't ask again", iOS after the first
  /// refusal) or blocked by parental controls. Only Settings can change it.
  blocked,
}

abstract interface class CameraPermission {
  Future<CameraAccess> status();

  /// Shows the system prompt when the platform still allows one.
  Future<CameraAccess> request();

  Future<void> openSettings();
}

class PlatformCameraPermission implements CameraPermission {
  const PlatformCameraPermission();

  static CameraAccess _map(PermissionStatus status) => switch (status) {
    PermissionStatus.granted ||
    PermissionStatus.limited ||
    PermissionStatus.provisional => CameraAccess.granted,
    PermissionStatus.permanentlyDenied ||
    PermissionStatus.restricted => CameraAccess.blocked,
    PermissionStatus.denied => CameraAccess.denied,
  };

  @override
  Future<CameraAccess> status() async => _map(await Permission.camera.status);

  @override
  Future<CameraAccess> request() async =>
      _map(await Permission.camera.request());

  @override
  Future<void> openSettings() => openAppSettings();
}

final cameraPermissionProvider = Provider<CameraPermission>(
  (ref) => const PlatformCameraPermission(),
);
