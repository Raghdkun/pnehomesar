import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/features/viewer/domain/scene_camera.dart';
import 'package:pnehomesar/features/viewer/presentation/thermion_orbit_viewer.dart';

/// Builds the widget that renders a local GLB.
///
/// The screen knows nothing about the rendering library. When the model is
/// on screen it receives a [SceneCamera] to steer, or else "failed".
/// Swapping the renderer means overriding this one provider.
typedef OrbitViewerBuilder = Widget Function({
  required String filePath,
  required Color background,
  required ValueChanged<SceneCamera> onLoaded,
  required ValueChanged<Object> onError,
});

final orbitViewerBuilderProvider = Provider<OrbitViewerBuilder>(
  (ref) =>
      ({
        required filePath,
        required background,
        required onLoaded,
        required onError,
      }) => ThermionOrbitViewer(
        filePath: filePath,
        background: background,
        onLoaded: onLoaded,
        onError: onError,
      ),
);
