import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pnehomesar/features/viewer/data/glb_inspector.dart';
import 'package:pnehomesar/features/viewer/domain/camera_rig.dart';
import 'package:pnehomesar/features/viewer/domain/scene_camera.dart';
import 'package:thermion_flutter/thermion_flutter.dart';
import 'package:vector_math/vector_math_64.dart' as v;

/// The 3D view, rendered by Thermion (Google's Filament engine).
///
/// The model is scaled to a fixed size whatever its real size, so a 30 m
/// house and a 2 m kiosk both open framed. This widget only draws: the
/// camera is steered from outside through the [SceneCamera] it hands to
/// [onLoaded]. (The engine's own gestures cannot zoom in past the starting
/// distance.)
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
  final ValueChanged<SceneCamera> onLoaded;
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

  /// Scale and centre the model so it fills the view whatever its real
  /// size or wherever its origin is.
  ///
  /// The bounds come from the file's own description rather than from the
  /// engine: for a real Unreal export the engine's bounding box was many
  /// times too large and the model appeared as a speck. (thermion_flutter
  /// 0.7.0 also accepts `transformToUnitCube` on the widget without
  /// applying it.)
  Future<SceneInfo> _fitToView(ThermionAsset<dynamic> asset) async {
    try {
      final info = await inspectGlb(widget.filePath);
      final size = info.size;
      final longest = [size.x, size.y, size.z].reduce(math.max);

      if (!info.hasBounds || longest <= 0) throw StateError('no bounds');

      final scale = 2 / longest;

      await asset.setTransform(
        v.Matrix4.identity()
          ..scaleByVector3(v.Vector3.all(scale))
          ..translateByVector3(-info.center),
      );

      return SceneInfo(
        size: size * scale,
        metresPerUnit: 1 / scale,
        centre: info.center,
      );
    } on Object {
      await asset.transformToUnitCube();

      return SceneInfo.unknown();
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
      // Gestures are handled by the app's own controls.
      manipulatorType: ManipulatorType.NONE,
      onAssetLoaded: (viewer, asset) async {
        final scene = await _fitToView(asset);
        final camera = await viewer.getActiveCamera();

        if (mounted) {
          widget.onLoaded(_ThermionSceneCamera(viewer, camera, scene));
        }
      },
      initial: const SizedBox.expand(),
    );
  }
}

class _ThermionSceneCamera implements SceneCamera {
  _ThermionSceneCamera(this._viewer, this._camera, this.scene);

  final ThermionViewer _viewer;
  final Camera<dynamic> _camera;

  @override
  final SceneInfo scene;

  @override
  Future<void> setLens({
    required double near,
    required double far,
    required double aspect,
    required double focalLength,
  }) => _camera.setLensProjection(
    near: near,
    far: far,
    aspect: aspect,
    focalLength: focalLength,
  );

  @override
  Future<void> setPose(v.Vector3 eye, v.Vector3 target) =>
      _camera.lookAt(eye, focus: target);

  @override
  Future<double?> depthAt(
    Offset position, {
    required double near,
    required double far,
  }) async {
    final answer = Completer<double?>();

    try {
      // The engine counts in the pixels of its own drawing surface, which
      // are not the screen's logical points.
      final viewport = await _viewer.view.getViewport();
      final x = (position.dx * viewport.width).round();
      final y = (position.dy * viewport.height).round();

      await _viewer.view.pick(x, y, (result) {
        if (answer.isCompleted) return;

        // The engine draws with the far plane at infinity and depth
        // reversed: 1 at the near plane, falling towards 0 with distance,
        // and exactly 0 where nothing was drawn. (Checked on the real
        // model: the finite-far formula landed about a sixth short.)
        final depth = result.depth;

        answer.complete(
          depth <= 1e-7 || depth > 1 || !depth.isFinite ? null : near / depth,
        );
      });
    } on Object {
      return null;
    }

    // A pick takes a few frames; if the engine never answers, carry on.
    return await answer.future.timeout(
      const Duration(milliseconds: 600),
      onTimeout: () => null,
    );
  }
}
