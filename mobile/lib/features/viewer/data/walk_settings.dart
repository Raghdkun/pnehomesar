import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// How walking through a home responds to the user. Kept on the device.
class WalkSettings {
  const WalkSettings({
    this.lookSensitivity = 1,
    this.invertLook = false,
    this.motionLook = false,
  });

  factory WalkSettings.fromJson(Map<String, dynamic> json) => WalkSettings(
    lookSensitivity: ((json['look_sensitivity'] as num?) ?? 1).toDouble().clamp(
      minSensitivity,
      maxSensitivity,
    ),
    invertLook: (json['invert_look'] as bool?) ?? false,
    motionLook: (json['motion_look'] as bool?) ?? false,
  );

  static const double minSensitivity = 0.4;
  static const double maxSensitivity = 2.5;

  /// Multiplies how far the view turns for a drag. 1 is the default.
  final double lookSensitivity;

  /// Drag up to look down, as some people expect from games.
  final bool invertLook;

  /// Turn the phone to look around.
  final bool motionLook;

  WalkSettings copyWith({
    double? lookSensitivity,
    bool? invertLook,
    bool? motionLook,
  }) => WalkSettings(
    lookSensitivity: lookSensitivity ?? this.lookSensitivity,
    invertLook: invertLook ?? this.invertLook,
    motionLook: motionLook ?? this.motionLook,
  );

  Map<String, dynamic> toJson() => {
    'look_sensitivity': lookSensitivity,
    'invert_look': invertLook,
    'motion_look': motionLook,
  };
}

/// Where the settings file lives. Overridden in tests.
final walkSettingsFileProvider = Provider<Future<File> Function()>(
  (ref) =>
      () async => File(
        '${(await getApplicationSupportDirectory()).path}/walk_settings.json',
      ),
);

class WalkSettingsController extends Notifier<WalkSettings> {
  @override
  WalkSettings build() {
    unawaited(_load());

    return const WalkSettings();
  }

  Future<void> _load() async {
    try {
      final file = await ref.read(walkSettingsFileProvider)();

      if (file.existsSync()) {
        state = WalkSettings.fromJson(
          jsonDecode(await file.readAsString()) as Map<String, dynamic>,
        );
      }
    } on Object {
      // An unreadable file just means the defaults.
    }
  }

  Future<void> change(WalkSettings settings) async {
    state = settings;

    try {
      final file = await ref.read(walkSettingsFileProvider)();
      // A few bytes: written at once, so the choice survives the app
      // being closed straight afterwards.
      file.writeAsStringSync(jsonEncode(settings.toJson()), flush: true);
    } on Object {
      // The setting still applies for this session.
    }
  }
}

final walkSettingsProvider =
    NotifierProvider<WalkSettingsController, WalkSettings>(
      WalkSettingsController.new,
    );

/// How fast the phone is turning, in radians per second, about its own
/// axes: x across the screen, y up the screen. Overridden in tests; on a
/// device without a gyroscope the stream simply stays silent.
final phoneRotationProvider = Provider<Stream<({double x, double y})>>(
  (ref) =>
      gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval)
          .map((event) => (x: event.x, y: event.y)),
);
