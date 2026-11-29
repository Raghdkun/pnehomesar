import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:thermion_flutter/thermion_flutter.dart';
import 'package:vector_math/vector_math_64.dart' as v;

/// The 3D orbit view, rendered by Thermion (Google's Filament engine).
///
/// The model is scaled to fit the view whatever its real size, so a 30 m
/// house and a 2 m kiosk both open framed. One finger orbits, two fingers
/// pan, pinch zooms.
class ThermionOrbitViewer extends StatefulWidget {
  const ThermionOrbitViewer({
    required this.filePath,
    required this.background,
    required this.onLoaded,
    required this.onError,
    super.key,
  });

  final String filePath;
  final Color background;
  final VoidCallback onLoaded;
  final ValueChanged<Object> onError;

  @override
  State<ThermionOrbitViewer> createState() => _ThermionOrbitViewerState();
}

class _ThermionOrbitViewerState extends State<ThermionOrbitViewer> {
  FlutterExceptionHandler? _previousHandler;

  // Created once: the viewer widget refuses a different light or camera
  // object on rebuild, and this widget rebuilds when loading finishes.
  final _keyLight = DirectLight.sun(
    intensity: 90000,
    castShadows: false,
    direction: v.Vector3(0.5, -1, -0.6)..normalize(),
  );
  // Far enough to frame a unit cube with margin on a portrait phone.
  final _cameraPosition = v.Vector3(3.4, 2.4, 5.2);

  @override
  void initState() {
    super.initState();

    // The viewer widget reports load failures (a corrupt file, a model too
    // large for the device) only through FlutterError. Catch its reports
    // while this view is on screen and turn them into an error state.
    _previousHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.library == 'thermion_flutter') {
        // The user sees a plain message; the detail goes to the log.
        debugPrint('3D viewer error: ${details.exceptionAsString()}');
        debugPrintStack(stackTrace: details.stack, maxFrames: 12);
        if (mounted) widget.onError(details.exception);
        return;
      }

      _previousHandler?.call(details);
    };
  }

  @override
  void dispose() {
    FlutterError.onError = _previousHandler;
    super.dispose();
  }

  /// Fill lights around the model, so faces turned away from the sun are
  /// shaded rather than black. They are point lights because the engine
  /// honours only one directional light.
  Future<void> _addFillLights(ThermionViewer viewer) async {
    for (final position in [
      v.Vector3(4, 1.5, 2),
      v.Vector3(-4, 2, 3),
      v.Vector3(-3, 1.5, -4),
      v.Vector3(3, 2.5, -4),
      v.Vector3(0, -4, 0),
    ]) {
      await viewer.addDirectLight(
        DirectLight.point(
          intensity: 6000000,
          position: position,
          falloffRadius: 40,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ViewerWidget(
      // The plugin strips the scheme and opens the rest as a raw path, so
      // the path must not be percent-encoded (iOS paths contain a space).
      assetPath: 'file://${widget.filePath}',
      background: widget.background,
      // Free the engine and GPU memory as soon as the screen closes.
      destroyEngineOnUnload: true,
      initialCameraPosition: _cameraPosition,
      directLight: _keyLight,
      onViewerAvailable: _addFillLights,
      onAssetLoaded: (_, asset) async {
        // Scale and centre the model to fit the view whatever its real
        // size. thermion_flutter 0.7.0 accepts transformToUnitCube on the
        // widget but does not apply it, so it is done here.
        await asset.transformToUnitCube();
        if (mounted) widget.onLoaded();
      },
      initial: const SizedBox.expand(),
    );
  }
}
