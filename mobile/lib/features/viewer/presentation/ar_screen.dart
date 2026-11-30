import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/core/widgets/state_views.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';
import 'package:pnehomesar/features/viewer/data/ar_flutter_plugin_viewer_service.dart';
import 'package:pnehomesar/features/viewer/data/camera_permission.dart';
import 'package:pnehomesar/features/viewer/data/glb_inspector.dart';
import 'package:pnehomesar/features/viewer/domain/ar_viewer_service.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

enum ArMode {
  /// A small-scale model on a table, to walk around.
  tabletop,

  /// The model at 1:1, to walk through.
  lifeSize,
}

/// How wide the model appears on a table when first placed, in metres.
const double kTabletopWidthMetres = 0.4;

enum _Stage {
  /// Looking for a surface; nothing placed yet.
  scanning,

  /// A tap was received; the model is loading into the scene.
  placing,
  placed,
  failed,
}

/// The AR view for one downloaded model, in tabletop or life-size mode.
class ArScreen extends ConsumerStatefulWidget {
  const ArScreen({
    required this.modelId,
    required this.mode,
    this.title,
    super.key,
  });

  final int modelId;
  final ArMode mode;
  final String? title;

  @override
  ConsumerState<ArScreen> createState() => _ArScreenState();
}

class _ArScreenState extends ConsumerState<ArScreen>
    with WidgetsBindingObserver {
  CameraAccess? _camera;
  ArSession? _session;
  StreamSubscription<ArEvent>? _events;

  _Stage _stage = _Stage.scanning;
  ArTracking _tracking = ArTracking.limited;
  ArPlacement? _placement;
  ArPlacement? _initialPlacement;
  ArSurfacePoint? _surface;
  String? _sessionError;

  /// The scene reported that the model being placed could not be loaded.
  bool _loadFailed = false;

  // Values at the start of a pinch or twist gesture.
  double _gestureScale = 1;
  double _gestureRotation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_checkCamera(request: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Stops the camera and frees the model as soon as the screen closes.
    unawaited(_events?.cancel());
    unawaited(_session?.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from Settings: the permission may have changed.
    if (state == AppLifecycleState.resumed && _camera != CameraAccess.granted) {
      unawaited(_checkCamera(request: false));
    }
  }

  Future<void> _checkCamera({required bool request}) async {
    final permission = ref.read(cameraPermissionProvider);
    var access = await permission.status();

    if (access == CameraAccess.denied && request) {
      access = await permission.request();
    }

    if (mounted) setState(() => _camera = access);
  }

  void _onSession(ArSession session) {
    _session = session;
    _events = session.events.listen(_onEvent);

    // Without tracking updates there is nothing to wait for: go straight
    // to inviting a tap instead of asking the user to keep scanning forever.
    if (!session.reportsTracking && mounted) {
      setState(() => _tracking = ArTracking.normal);
    }
  }

  void _onEvent(ArEvent event) {
    if (!mounted) return;

    switch (event) {
      case ArSurfaceTapped(:final surface):
        if (_stage == _Stage.scanning) unawaited(_place(surface));
      case ArTrackingChanged(:final tracking):
        setState(() => _tracking = tracking);
      case ArModelLoadFailed():
        _loadFailed = true;

        // Already shown as placed (Android loads in the background): take
        // it back. While still placing, _place picks the flag up.
        if (_stage == _Stage.placed) {
          unawaited(_session?.removeModel());
          setState(() => _stage = _Stage.failed);
        }
      case ArSessionFailed(:final message):
        setState(() => _sessionError = message);
    }
  }

  /// Starting scale, and the offset that puts the model's base on the
  /// tapped point however far its origin is from its geometry.
  ArPlacement _initial(GlbInfo? info) {
    final hasBounds = info != null && info.hasBounds && info.footprint > 0;
    final scale = widget.mode == ArMode.lifeSize || !hasBounds
        ? 1.0
        : (kTabletopWidthMetres / info.footprint).clamp(0.0005, 1.0);

    return ArPlacement(
      scale: scale,
      pivot: hasBounds
          ? Vector3(-info.center.x, -info.min.y, -info.center.z)
          : null,
    );
  }

  Future<void> _place(ArSurfacePoint surface) async {
    final session = _session;
    final path = _modelPath();

    if (session == null || path == null) return;

    _loadFailed = false;
    setState(() => _stage = _Stage.placing);

    GlbInfo? info;
    try {
      info = await ref.read(glbInfoProvider(path).future);
    } on Object {
      // Without bounds the model is placed at its own origin and scale.
    }

    final placement = _placement ?? _initial(info);
    final placed = await session.placeModel(
      filePath: path,
      surface: surface,
      placement: placement,
    );

    if (!mounted) return;

    setState(() {
      _surface = surface;
      _placement = placement;
      _initialPlacement ??= _initial(info);
      _stage = placed && !_loadFailed ? _Stage.placed : _Stage.failed;
    });
  }

  Future<void> _reposition() async {
    await _session?.removeModel();
    if (mounted) setState(() => _stage = _Stage.scanning);
  }

  Future<void> _reset() async {
    final initial = _initialPlacement;
    if (initial == null) return;

    setState(() => _placement = initial);
    await _session?.updatePlacement(initial);
  }

  void _onGestureStart(ScaleStartDetails details) {
    _gestureScale = _placement?.scale ?? 1;
    _gestureRotation = _placement?.rotationY ?? 0;
  }

  void _onGestureUpdate(ScaleUpdateDetails details) {
    final current = _placement;
    final initial = _initialPlacement;

    if (current == null || initial == null || details.pointerCount < 2) return;

    final next = current.copyWith(
      // Life size is the point of that mode: only rotation is allowed.
      scale: widget.mode == ArMode.lifeSize
          ? 1
          : (_gestureScale * details.scale).clamp(
              initial.scale * 0.25,
              math.min(initial.scale * 6, 1),
            ),
      // Screen rotation is clockwise-positive; the vertical axis is not.
      rotationY: _gestureRotation - details.rotation,
    );

    setState(() => _placement = next);
    unawaited(_session?.updatePlacement(next));
  }

  String? _modelPath() =>
      switch (ref.read(downloadControllerProvider(widget.modelId)).value) {
        Downloaded(:final path) when File(path).existsSync() => path,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final download = ref.watch(downloadControllerProvider(widget.modelId));
    final hasFile = switch (download.value) {
      Downloaded(:final path) => File(path).existsSync(),
      _ => false,
    };
    final title =
        widget.title ??
        (widget.mode == ArMode.tabletop ? 'AR tabletop' : 'AR life-size');

    final Widget body;

    if (download.isLoading && !download.hasValue) {
      body = const LoadingView(label: 'Opening model');
    } else if (!hasFile) {
      body = const MessageView(
        icon: Icons.download_for_offline_outlined,
        title: 'Not on this device',
        message: 'Download this model first, then open it in AR.',
      );
    } else {
      body = switch (_camera) {
        null => const LoadingView(label: 'Checking camera access'),
        CameraAccess.denied => MessageView(
          icon: Icons.photo_camera_outlined,
          title: 'Camera access is needed',
          message:
              'AR shows the model through your camera. Nothing is recorded '
              'or sent anywhere.',
          actionLabel: 'Allow camera',
          onAction: () => _checkCamera(request: true),
        ),
        CameraAccess.blocked => MessageView(
          icon: Icons.no_photography_outlined,
          title: 'Camera access is turned off',
          message:
              'Turn on Camera for PNEHOMES AR in Settings, then come back. '
              'The 3D view works without the camera.',
          actionLabel: 'Open Settings',
          onAction: () => ref.read(cameraPermissionProvider).openSettings(),
        ),
        CameraAccess.granted => _ArView(
          mode: widget.mode,
          stage: _stage,
          tracking: _tracking,
          placement: _placement,
          sessionError: _sessionError,
          view: ref
              .watch(arViewerServiceProvider)
              .buildView(onSessionCreated: _onSession),
          onGestureStart: _onGestureStart,
          onGestureUpdate: _onGestureUpdate,
          onReposition: _reposition,
          onReset: _reset,
          onRetry: () {
            final surface = _surface;
            setState(() => _stage = _Stage.scanning);
            if (surface != null) unawaited(_place(surface));
          },
        ),
      };
    }

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(top: false, child: body),
    );
  }
}

class _ArView extends StatelessWidget {
  const _ArView({
    required this.mode,
    required this.stage,
    required this.tracking,
    required this.placement,
    required this.sessionError,
    required this.view,
    required this.onGestureStart,
    required this.onGestureUpdate,
    required this.onReposition,
    required this.onReset,
    required this.onRetry,
  });

  final ArMode mode;
  final _Stage stage;
  final ArTracking tracking;
  final ArPlacement? placement;
  final String? sessionError;
  final Widget view;
  final GestureScaleStartCallback onGestureStart;
  final GestureScaleUpdateCallback onGestureUpdate;
  final VoidCallback onReposition;
  final VoidCallback onReset;
  final VoidCallback onRetry;

  String get _hint {
    if (sessionError != null) return sessionError!;

    return switch (stage) {
      _Stage.scanning when tracking == ArTracking.limited =>
        'Move your phone slowly from side to side so it can find the floor '
            'or a table. Good light helps.',
      _Stage.scanning =>
        mode == ArMode.tabletop
            ? 'Tap a table or the floor where the dots appear to place the '
                  'model.'
            : 'Tap the floor where the dots appear. The model is placed at '
                  'full size, so stand somewhere with room around you.',
      _Stage.placing => 'Loading the model. Large models take a moment.',
      _Stage.placed when mode == ArMode.tabletop =>
        'Walk around it. Pinch to resize, twist with two fingers to turn.',
      _Stage.placed =>
        'Walk through it. Twist with two fingers to turn it. Watch your '
            'step: real obstacles are still there.',
      _Stage.failed =>
        'The model could not be shown in AR. It may be too large for this '
            "device's memory. The 3D view may still open it.",
    };
  }

  @override
  Widget build(BuildContext context) {
    final placed = stage == _Stage.placed;
    final scale = placement?.scale ?? 1;

    return Stack(
      fit: StackFit.expand,
      children: [
        view,
        // Only once the model is down: before that, taps must reach the AR
        // view so a surface can be chosen.
        if (placed)
          Positioned.fill(
            child: GestureDetector(
              key: const Key('ar-gestures'),
              behavior: HitTestBehavior.translucent,
              onScaleStart: onGestureStart,
              onScaleUpdate: onGestureUpdate,
            ),
          ),
        Positioned(
          top: Gaps.md,
          left: Gaps.md,
          right: Gaps.md,
          child: IgnorePointer(
            child: Semantics(
              liveRegion: true,
              child: _Bubble(
                key: const Key('ar-hint'),
                icon: switch (stage) {
                  _Stage.failed => Icons.error_outline_rounded,
                  _Stage.placing => Icons.hourglass_top_rounded,
                  _Stage.placed => Icons.touch_app_outlined,
                  _Stage.scanning => Icons.center_focus_weak_rounded,
                },
                text: _hint,
              ),
            ),
          ),
        ),
        if (stage == _Stage.placing)
          const Center(child: CircularProgressIndicator.adaptive()),
        Positioned(
          left: Gaps.md,
          right: Gaps.md,
          bottom: Gaps.md,
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: Gaps.sm,
            runSpacing: Gaps.sm,
            children: [
              if (placed)
                _Bubble(
                  key: const Key('ar-scale'),
                  text: mode == ArMode.lifeSize || scale >= 0.999
                      ? 'Life size 1:1'
                      : 'Scale 1:${(1 / scale).round()}',
                ),
              if (placed) ...[
                FilledButton.tonalIcon(
                  key: const Key('ar-reposition'),
                  onPressed: onReposition,
                  icon: const Icon(Icons.open_with_rounded),
                  label: const Text('Reposition'),
                ),
                FilledButton.tonalIcon(
                  key: const Key('ar-reset'),
                  onPressed: onReset,
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Reset'),
                ),
              ],
              if (stage == _Stage.failed) ...[
                FilledButton.tonalIcon(
                  key: const Key('ar-retry'),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('Back'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Text that stays readable over any camera image.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, this.icon, super.key});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Gaps.md,
          vertical: Gaps.sm + 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: Colors.white),
              const SizedBox(width: Gaps.sm),
            ],
            Flexible(
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
