import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:storage_space/storage_space.dart';

/// What the device can tell us before a large download starts.
abstract interface class DeviceConditions {
  /// Bytes available to apps, or null when the platform will not say.
  Future<int?> freeBytes();

  /// True when the connection is mobile data rather than Wi-Fi or Ethernet.
  Future<bool> onMobileData();
}

class PlatformDeviceConditions implements DeviceConditions {
  const PlatformDeviceConditions();

  @override
  Future<int?> freeBytes() async {
    try {
      return (await getStorageSpace(
        lowOnSpaceThreshold: 0,
        fractionDigits: 1,
      )).free;
    } on Object {
      return null;
    }
  }

  @override
  Future<bool> onMobileData() async {
    try {
      final results = await Connectivity().checkConnectivity();

      return results.contains(ConnectivityResult.mobile) &&
          !results.contains(ConnectivityResult.wifi) &&
          !results.contains(ConnectivityResult.ethernet);
    } on Object {
      return false;
    }
  }
}

final deviceConditionsProvider = Provider<DeviceConditions>(
  (ref) => const PlatformDeviceConditions(),
);
