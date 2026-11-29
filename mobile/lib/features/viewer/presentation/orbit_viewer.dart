import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/features/viewer/presentation/thermion_orbit_viewer.dart';

/// Builds the widget that renders a local GLB with orbit, zoom and pan.
///
/// The screen knows nothing about the rendering library; it only receives
/// "loaded" or "failed". Swapping the renderer means overriding this one
/// provider.
typedef OrbitViewerBuilder = Widget Function({
  required String filePath,
  required Color background,
  required VoidCallback onLoaded,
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
