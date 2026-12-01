import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/features/viewer/data/walk_settings.dart';
import 'package:pnehomesar/features/viewer/domain/camera_rig.dart';
import 'package:pnehomesar/features/viewer/domain/scene_camera.dart';
import 'package:pnehomesar/features/viewer/domain/walk_world.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

/// Everything the user touches in the 3D view, laid over the rendered
/// model: gestures, zoom buttons, ready-made views, and walking through
/// the home with a joystick.
class ViewerControls extends ConsumerStatefulWidget {
  const ViewerControls({required this.camera, this.world, super.key});

  final SceneCamera camera;

  /// The model's walls and floors. May arrive after the view has opened.
  final WalkWorld? world;

  @override
  ConsumerState<ViewerControls> createState() => _ViewerControlsState();
}

class _ViewerControlsState extends ConsumerState<ViewerControls>
    with SingleTickerProviderStateMixin {
  late final CameraRig _rig = CameraRig(
    widget.camera.scene,
    world: widget.world,
  );

  @override
  void didUpdateWidget(ViewerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    _rig.world = widget.world;
  }

  late final Ticker _ticker = createTicker(_onTick);

  Size _viewport = Size.zero;
  Duration _lastTick = Duration.zero;

  // The engine applies one pose at a time; newer ones wait their turn.
  bool _dirty = true;
  bool _sending = false;

  // An animated move between two orbit views.
  OrbitState? _from;
  OrbitState? _to;
  double _progress = 1;

  // Gesture bookkeeping.
  double _lastScale = 1;
  Offset _lastFocal = Offset.zero;
  Offset? _doubleTapAt;
  Offset _stick = Offset.zero;

  static const _moveDuration = Duration(milliseconds: 380);

  @override
  void initState() {
    super.initState();
    _wake();
  }

  /// The frame loop runs only while something is moving: a glide, the
  /// joystick, or a pose waiting to be sent. An idle view costs nothing.
  void _wake() {
    if (_ticker.isActive) return;

    _lastTick = Duration.zero;
    _ticker.start();
  }

  void _changed() {
    _dirty = true; // then start the loop
    _wake();
  }

  StreamSubscription<({double x, double y})>? _rotation;
  DateTime? _lastRotation;

  /// Turning the phone turns the view, while walking with that setting on.
  void _listenToRotation({required bool on}) {
    if (!on) {
      unawaited(_rotation?.cancel());
      _rotation = null;
      _lastRotation = null;

      return;
    }

    _rotation ??= ref.read(phoneRotationProvider).listen((rate) {
      final now = DateTime.now();
      final seconds = _lastRotation == null
          ? 0.0
          : now.difference(_lastRotation!).inMicroseconds / 1e6;
      _lastRotation = now;

      // A gap (the app was in the background) is not a turn.
      if (seconds <= 0 || seconds > 0.25 || _rig.mode != ViewerMode.walk) {
        return;
      }

      // Held upright: turning the phone left is a positive turn about the
      // axis up the screen; tipping its top away is negative about the
      // axis across it.
      _rig.lookBy(rate.y * seconds, rate.x * seconds);
      _changed();
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    unawaited(_rotation?.cancel());
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final seconds =
        (elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond;
    _lastTick = elapsed;

    final to = _to;
    final from = _from;

    if (to != null && from != null) {
      _progress = math.min(
        1,
        _progress + seconds * 1000 / _moveDuration.inMilliseconds,
      );
      _rig.orbit = OrbitState.lerp(
        from,
        to,
        Curves.easeOutCubic.transform(_progress),
      );
      _dirty = true; // in the loop already

      if (_progress >= 1) {
        _from = null;
        _to = null;
        setState(() {});
      }
    }

    final walking = _rig.mode == ViewerMode.walk;

    if (walking && (_stick != Offset.zero || _rig.moving)) {
      // A dropped frame must not become a leap through a wall.
      _rig.step(_stick, math.min(seconds, 0.1));
      _dirty = true; // in the loop already
    }

    if (_dirty && !_sending) unawaited(_send());

    final moving =
        _to != null || _stick != Offset.zero || (walking && _rig.moving);
    if (!moving && !_dirty && !_sending) _ticker.stop();
  }

  Future<void> _send() async {
    _sending = true;
    _dirty = false;

    try {
      final pose = _rig.pose;
      await widget.camera.setPose(pose.eye, pose.target);
    } on Object {
      // The view is closing; nothing to steer.
    } finally {
      _sending = false;
      // A newer pose may have arrived while this one was being applied.
      if (_dirty && mounted) _wake();
    }
  }

  void _setViewport(Size size) {
    if (size == _viewport || size.isEmpty) return;

    _viewport = size;
    _rig.aspect = size.width / size.height;
    _applyLens();
    _changed();
  }

  /// The lens depends on the shape of the view and on the mode: walking
  /// uses a wider one.
  void _applyLens() {
    unawaited(
      widget.camera
          .setLens(
            near: _rig.near,
            far: _rig.far,
            aspect: _rig.aspect,
            focalLength: _rig.focalLength,
          )
          .catchError((Object _) {}),
    );
  }

  /// Glide to another orbit view, or jump when the user has asked the
  /// system for less motion.
  void _moveTo(OrbitState target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() {
        _from = null;
        _to = null;
        _rig.orbit = target;
        _changed();
      });

      return;
    }

    setState(() {
      _from = _rig.orbit;
      _to = target;
      _progress = 0;
    });
    _wake();
  }

  void _stopMove() {
    _from = null;
    _to = null;
  }

  void _zoom(double factor) {
    final now = _to ?? _rig.orbit;

    _moveTo(
      OrbitState(
        target: now.target,
        yaw: now.yaw,
        pitch: now.pitch,
        distance: (now.distance / factor).clamp(
          _rig.minDistance,
          _rig.maxDistance,
        ),
      ),
    );
  }

  void _onScaleStart(ScaleStartDetails details) {
    _stopMove();
    _lastScale = 1;
    _lastFocal = details.localFocalPoint;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final moved = details.localFocalPoint - _lastFocal;
    _lastFocal = details.localFocalPoint;

    // Half a turn for a drag across the whole width.
    final perPixel = math.pi / math.max(_viewport.width, 1);

    setState(() {
      if (_rig.mode == ViewerMode.walk) {
        final settings = ref.read(walkSettingsProvider);
        final turn = perPixel * settings.lookSensitivity;

        _rig.lookBy(
          moved.dx * turn,
          moved.dy * turn * (settings.invertLook ? -1 : 1),
        );
      } else if (details.pointerCount >= 2) {
        _rig
          ..zoomBy(details.scale / _lastScale)
          ..panBy(moved, _viewport);
        _lastScale = details.scale;
      } else {
        _rig.orbitBy(-moved.dx * perPixel, moved.dy * perPixel);
      }

      _changed();
    });
  }

  Future<void> _onDoubleTap() async {
    final at = _doubleTapAt;
    if (at == null || _rig.mode != ViewerMode.orbit) return;

    final depth = await widget.camera.depthAt(
      Offset(at.dx / _viewport.width, at.dy / _viewport.height),
      near: _rig.near,
      far: _rig.far,
    );

    if (!mounted || _rig.mode != ViewerMode.orbit) return;

    // On the model: fly to that spot. On empty background: just zoom in.
    if (depth == null) {
      _zoom(2);
    } else {
      _moveTo(_rig.focusedOn(_rig.pointAt(at, _viewport, depth)));
    }
  }

  bool _changingMode = false;

  Future<void> _setMode(ViewerMode mode) async {
    if (mode == _rig.mode || _changingMode) return;

    _changingMode = true;
    _stopMove();
    // Let a glide in progress settle on its final view before measuring.
    _changed();

    // Find the ground: what is drawn down the middle of the screen.
    var surfaces = const <Vector3>[];

    if (mode == ViewerMode.walk) {
      final depths = await Future.wait([
        for (final probe in CameraRig.walkProbes)
          widget.camera.depthAt(probe, near: _rig.near, far: _rig.far),
      ]);

      surfaces = [
        for (final (index, depth) in depths.indexed)
          if (depth != null)
            _rig.pointAt(
              Offset(
                CameraRig.walkProbes[index].dx * _viewport.width,
                CameraRig.walkProbes[index].dy * _viewport.height,
              ),
              _viewport,
              depth,
            ),
      ];
    }

    _changingMode = false;
    if (!mounted) return;

    setState(() {
      _stick = Offset.zero;

      if (mode == ViewerMode.walk) {
        _rig.enterWalk(surfaces: surfaces);
      } else {
        _rig.exitWalk();
      }

      _applyLens();
      _changed();
    });

    _listenToRotation(
      on: mode == ViewerMode.walk && ref.read(walkSettingsProvider).motionLook,
    );
  }

  /// Walking: tap a spot to go there.
  Future<void> _onTap(Offset at) async {
    if (_rig.mode != ViewerMode.walk || _viewport.isEmpty) return;

    final depth = await widget.camera.depthAt(
      Offset(at.dx / _viewport.width, at.dy / _viewport.height),
      near: _rig.near,
      far: _rig.far,
    );

    if (!mounted || depth == null || _rig.mode != ViewerMode.walk) return;

    _rig.goTo(_rig.pointAt(at, _viewport, depth));
    _changed();
  }

  Future<void> _openWalkSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _WalkSettingsSheet(),
    );

    if (!mounted) return;

    _listenToRotation(
      on:
          _rig.mode == ViewerMode.walk &&
          ref.read(walkSettingsProvider).motionLook,
    );
  }

  @override
  Widget build(BuildContext context) {
    final walking = _rig.mode == ViewerMode.walk;

    return LayoutBuilder(
      builder: (context, constraints) {
        _setViewport(constraints.biggest);

        return Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              key: const Key('viewer-gestures'),
              behavior: HitTestBehavior.opaque,
              onScaleStart: _onScaleStart,
              onScaleUpdate: _onScaleUpdate,
              // Walking uses a single tap, which must not wait to see
              // whether a second one follows.
              onTapUp: walking
                  ? (details) => _onTap(details.localPosition)
                  : null,
              onDoubleTapDown: walking
                  ? null
                  : (details) => _doubleTapAt = details.localPosition,
              onDoubleTap: walking ? null : _onDoubleTap,
            ),
            Positioned(
              top: Gaps.sm,
              left: Gaps.md,
              right: Gaps.md,
              child: Center(
                child: SegmentedButton<ViewerMode>(
                  key: const Key('viewer-mode'),
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.surface
                        .withValues(alpha: 0.9),
                  ),
                  segments: const [
                    ButtonSegment(
                      value: ViewerMode.orbit,
                      icon: Icon(Icons.threed_rotation_rounded),
                      label: Text('Look around'),
                    ),
                    ButtonSegment(
                      value: ViewerMode.walk,
                      icon: Icon(Icons.directions_walk_rounded),
                      label: Text('Walk inside'),
                    ),
                  ],
                  selected: {_rig.mode},
                  onSelectionChanged: (choice) => _setMode(choice.first),
                ),
              ),
            ),
            if (walking)
              ..._walkControls(context)
            else
              ..._orbitControls(context),
          ],
        );
      },
    );
  }

  List<Widget> _orbitControls(BuildContext context) => [
    Positioned(
      right: Gaps.md,
      bottom: 124,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RoundButton(
            key: const Key('viewer-zoom-in'),
            icon: Icons.add_rounded,
            label: 'Zoom in',
            onPressed: () => _zoom(1.6),
          ),
          const SizedBox(height: Gaps.sm),
          _RoundButton(
            key: const Key('viewer-zoom-out'),
            icon: Icons.remove_rounded,
            label: 'Zoom out',
            onPressed: () => _zoom(1 / 1.6),
          ),
        ],
      ),
    ),
    Positioned(
      left: 0,
      right: 0,
      bottom: Gaps.md,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Hint(
            'Drag to turn · Pinch to zoom · Double-tap a spot to go there',
          ),
          const SizedBox(height: Gaps.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
            child: Row(
              children: [
                for (final (preset, label, icon) in const [
                  (ViewPreset.home, 'Reset', Icons.restart_alt_rounded),
                  (ViewPreset.front, 'Front', null),
                  (ViewPreset.right, 'Right', null),
                  (ViewPreset.back, 'Back', null),
                  (ViewPreset.left, 'Left', null),
                  (ViewPreset.top, 'From above', null),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: Gaps.sm),
                    child: ActionChip(
                      key: Key('viewer-preset-${preset.name}'),
                      avatar: icon == null ? null : Icon(icon, size: 18),
                      label: Text(label),
                      onPressed: () => _moveTo(_rig.presetState(preset)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  ];

  List<Widget> _walkControls(BuildContext context) => [
    Positioned(
      left: Gaps.lg,
      bottom: Gaps.lg,
      child: _Joystick(
        key: const Key('viewer-joystick'),
        onChanged: (stick) {
          _stick = stick;
          _wake();
        },
      ),
    ),
    Positioned(
      right: Gaps.md,
      bottom: Gaps.lg,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RoundButton(
            key: const Key('viewer-walk-settings'),
            icon: Icons.tune_rounded,
            label: 'Walking settings',
            onPressed: _openWalkSettings,
          ),
          const SizedBox(height: Gaps.md),
          _RoundButton(
            key: const Key('viewer-height-up'),
            icon: Icons.keyboard_arrow_up_rounded,
            label: 'Go up',
            onPressed: () => setState(() {
              _rig.changeHeight(0.5);
              _changed();
            }),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
            child: _Hint(
              '${_rig.heightMetres.toStringAsFixed(1)} m',
              key: const Key('viewer-height'),
            ),
          ),
          _RoundButton(
            key: const Key('viewer-height-down'),
            icon: Icons.keyboard_arrow_down_rounded,
            label: 'Go down',
            onPressed: () => setState(() {
              _rig.changeHeight(-0.5);
              _changed();
            }),
          ),
        ],
      ),
    ),
    const Positioned(
      left: Gaps.md,
      right: Gaps.md,
      top: 64,
      child: Center(
        child: _Hint('Stick or tap the floor to move · Drag to look'),
      ),
    ),
  ];
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    onPressed: onPressed,
    tooltip: label,
    iconSize: 26,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: Icon(icon),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.inverseSurface.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Gaps.md,
            vertical: Gaps.sm,
          ),
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onInverseSurface,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

/// A thumb stick: push it the way you want to go. Reports x (right) and
/// y (forward), each from -1 to 1, and zero when released.
class _Joystick extends StatefulWidget {
  const _Joystick({required this.onChanged, super.key});

  final ValueChanged<Offset> onChanged;

  @override
  State<_Joystick> createState() => _JoystickState();
}

class _JoystickState extends State<_Joystick> {
  static const double _size = 132;
  static const double _knob = 56;
  static const double _reach = (_size - _knob) / 2;

  Offset _offset = Offset.zero;

  void _update(Offset local) {
    var offset = local - const Offset(_size / 2, _size / 2);
    if (offset.distance > _reach) {
      offset = offset / offset.distance * _reach;
    }

    setState(() => _offset = offset);
    // Screen y grows downwards; pushing up means forward.
    widget.onChanged(Offset(offset.dx / _reach, -offset.dy / _reach));
  }

  void _release() {
    setState(() => _offset = Offset.zero);
    widget.onChanged(Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      label: 'Movement stick. Drag to walk.',
      child: GestureDetector(
        onPanStart: (details) => _update(details.localPosition),
        onPanUpdate: (details) => _update(details.localPosition),
        onPanEnd: (_) => _release(),
        onPanCancel: _release,
        child: Container(
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.surface.withValues(alpha: 0.55),
            border: Border.all(color: scheme.outline),
          ),
          alignment: Alignment.center,
          child: Transform.translate(
            offset: _offset,
            child: Container(
              width: _knob,
              height: _knob,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.primary,
              ),
              child: Icon(
                Icons.open_with_rounded,
                color: scheme.onPrimary,
                size: 26,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WalkSettingsSheet extends ConsumerWidget {
  const _WalkSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(walkSettingsProvider);
    final controller = ref.read(walkSettingsProvider.notifier);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.md, 0, Gaps.md, Gaps.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Walking', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Gaps.md),
            const Text('How fast the view turns when you drag'),
            Slider(
              key: const Key('walk-sensitivity'),
              value: settings.lookSensitivity,
              min: WalkSettings.minSensitivity,
              max: WalkSettings.maxSensitivity,
              divisions: 21,
              label: '${settings.lookSensitivity.toStringAsFixed(1)}×',
              semanticFormatterCallback: (value) =>
                  '${value.toStringAsFixed(1)} times',
              onChanged: (value) =>
                  controller.change(settings.copyWith(lookSensitivity: value)),
            ),
            SwitchListTile.adaptive(
              key: const Key('walk-invert'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Drag up to look down'),
              value: settings.invertLook,
              onChanged: (value) =>
                  controller.change(settings.copyWith(invertLook: value)),
            ),
            SwitchListTile.adaptive(
              key: const Key('walk-motion'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Turn the phone to look around'),
              subtitle: const Text('Hold the phone upright, like a window.'),
              value: settings.motionLook,
              onChanged: (value) =>
                  controller.change(settings.copyWith(motionLook: value)),
            ),
          ],
        ),
      ),
    );
  }
}
