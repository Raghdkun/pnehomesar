import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/core/widgets/state_views.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';
import 'package:pnehomesar/features/viewer/presentation/orbit_viewer.dart';

enum _Stage { loading, ready, failed }

/// Full-screen 3D view of a downloaded model. Works on every device and
/// with no connection; no AR needed.
class ViewerScreen extends ConsumerStatefulWidget {
  const ViewerScreen({required this.modelId, this.title, super.key});

  final int modelId;
  final String? title;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen> {
  _Stage _stage = _Stage.loading;
  bool _slow = false;
  int _attempt = 0;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    _armSlowTimer();
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  void _armSlowTimer() {
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 12), () {
      if (mounted && _stage == _Stage.loading) setState(() => _slow = true);
    });
  }

  void _retry() {
    setState(() {
      _stage = _Stage.loading;
      _slow = false;
      _attempt++;
    });
    _armSlowTimer();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final download = ref.watch(downloadControllerProvider(widget.modelId));
    final path = switch (download.value) {
      Downloaded(:final path) when File(path).existsSync() => path,
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(title: Text(widget.title ?? '3D view')),
      body: SafeArea(
        top: false,
        child: switch ((download, path)) {
          (AsyncValue(isLoading: true, hasValue: false), _) =>
            const LoadingView(label: 'Opening model'),
          (_, null) => const MessageView(
            icon: Icons.download_for_offline_outlined,
            title: 'Not on this device',
            message: 'Download this model first, then open the 3D view.',
          ),
          (_, final String file) => Stack(
            fit: StackFit.expand,
            children: [
              if (_stage != _Stage.failed)
                ref.watch(orbitViewerBuilderProvider)(
                  // A new key on retry builds a fresh viewer.
                  filePath: file,
                  background: theme.colorScheme.surfaceContainerLow,
                  onLoaded: () {
                    if (mounted) setState(() => _stage = _Stage.ready);
                  },
                  onError: (_) {
                    if (mounted) setState(() => _stage = _Stage.failed);
                  },
                ),
              if (_stage == _Stage.loading)
                ColoredBox(
                  color: theme.colorScheme.surface,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(Gaps.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator.adaptive(),
                          const SizedBox(height: Gaps.md),
                          Text(
                            _slow
                                ? 'Still loading. Large models can take a '
                                      'while to prepare.'
                                : 'Preparing the 3D view',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_stage == _Stage.failed)
                MessageView(
                  key: ValueKey(_attempt),
                  icon: Icons.view_in_ar_outlined,
                  title: 'This model could not be displayed',
                  message:
                      'The device may not have enough free memory for a '
                      'model this size. Close other apps and try again.',
                  actionLabel: 'Try again',
                  onAction: _retry,
                ),
              if (_stage == _Stage.ready)
                Positioned(
                  left: Gaps.md,
                  right: Gaps.md,
                  bottom: Gaps.md,
                  child: IgnorePointer(
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.inverseSurface.withValues(
                            alpha: 0.72,
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Gaps.md,
                            vertical: Gaps.sm,
                          ),
                          child: Text(
                            'Drag to orbit · Pinch to zoom · Two fingers to '
                            'pan',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onInverseSurface,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        },
      ),
    );
  }
}
