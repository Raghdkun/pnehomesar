import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pnehomesar/core/routing/app_router.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/core/widgets/formatters.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';
import 'package:pnehomesar/features/models/presentation/hd_copy_controller.dart';
import 'package:pnehomesar/features/viewer/data/ar_flutter_plugin_viewer_service.dart';
import 'package:pnehomesar/features/viewer/data/glb_inspector.dart';
import 'package:pnehomesar/features/viewer/domain/ar_viewer_service.dart';
import 'package:pnehomesar/features/viewer/domain/model_limits.dart';

/// Download controls and the ways to explore a model, on its detail screen.
class DownloadSection extends ConsumerWidget {
  const DownloadSection({required this.model, super.key});

  final HomeModel model;

  DownloadController _controller(WidgetRef ref) =>
      ref.read(downloadControllerProvider(model.id).notifier);

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final controller = _controller(ref);
    final preflight = await controller.preflight(model);

    if (!context.mounted) return;

    if (!preflight.enoughSpace) {
      await showAdaptiveDialog<void>(
        context: context,
        builder: (context) => AlertDialog.adaptive(
          title: const Text('Not enough storage'),
          content: Text(
            'This model is ${formatBytes(model.fileSize)} and this device has '
            '${formatBytes(preflight.freeBytes)} free. Free up some space and '
            'try again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    if (preflight.onMobileData) {
      final proceed = await showAdaptiveDialog<bool>(
        context: context,
        builder: (context) => AlertDialog.adaptive(
          title: const Text('Download on mobile data?'),
          content: Text(
            'You are not on Wi-Fi. This download is '
            '${formatBytes(model.fileSize)} and may use your data allowance.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Wait for Wi-Fi'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Download'),
            ),
          ],
        ),
      );

      if (proceed != true) return;
    }

    await controller.start(model);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: const Text('Remove download?'),
        content: Text(
          'This frees ${formatBytes(model.fileSize)} on this device. You can '
          'download the model again later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep'),
          ),
          TextButton(
            key: const Key('confirm-remove-download'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed ?? false) await _controller(ref).delete();
  }

  Future<void> _explain(
    BuildContext context, {
    required String title,
    required String message,
  }) => showAdaptiveDialog<void>(
    context: context,
    builder: (context) => AlertDialog.adaptive(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  Future<void> _open3d(BuildContext context) async {
    if (ModelLimits.blocksViewer(model.fileSize)) {
      await _explain(
        context,
        title: 'Too large to display',
        message:
            'This model is ${formatBytes(model.fileSize)}. Phones cannot '
            'hold a model this size in memory, and trying would close the '
            'app. Ask your administrator for a lighter version of this '
            'model.',
      );
      return;
    }

    if (ModelLimits.warnsViewer(model.fileSize)) {
      final proceed = await showAdaptiveDialog<bool>(
        context: context,
        builder: (context) => AlertDialog.adaptive(
          title: const Text('Large model'),
          content: Text(
            'This model is ${formatBytes(model.fileSize)}. Displaying it '
            'needs a lot of memory, and on some phones the app may close. '
            'Other apps running in the background make that more likely.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Open anyway'),
            ),
          ],
        ),
      );

      if (proceed != true || !context.mounted) return;
    }

    await context.push(AppRoutes.viewer(model.id), extra: model.name);
  }

  Future<void> _openAr(
    BuildContext context,
    WidgetRef ref, {
    required String path,
    required bool lifeSize,
  }) async {
    int? triangles;

    try {
      triangles = (await ref.read(glbInfoProvider(path).future)).triangles;
    } on Object {
      // Unknown complexity: the file-size limit still applies.
    }

    int? deviceLimit;

    try {
      deviceLimit = await ref.read(arMaxModelBytesProvider.future);
    } on Object {
      // Unknown: the general limits still apply.
    }

    if (!context.mounted) return;

    if (deviceLimit != null && (model.fileSize ?? 0) > deviceLimit) {
      await _explain(
        context,
        title: 'Too large for AR on this phone',
        message:
            'This model is ${formatBytes(model.fileSize)}. This phone can '
            'open models up to about ${formatBytes(deviceLimit)} in AR; a '
            'larger one would close the app. The 3D view can still open '
            'it. Ask your administrator for a lighter version for AR.',
      );
      return;
    }

    if (ModelLimits.blocksAr(fileSize: model.fileSize, triangles: triangles)) {
      final detail = triangles == null
          ? ''
          : ' with ${_millions(triangles)} triangles';

      await _explain(
        context,
        title: 'Too detailed for AR',
        message:
            'This model is ${formatBytes(model.fileSize)}$detail. AR needs '
            'memory for the camera as well, and a model this '
            'heavy would close the app. Ask your administrator for a '
            'lighter version for AR.',
      );
      return;
    }

    await context.push(
      AppRoutes.ar(model.id, lifeSize: lifeSize),
      extra: model.name,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final download = ref.watch(downloadControllerProvider(model.id));

    return switch (download) {
      AsyncData(:final value) => switch (value) {
        NotDownloaded() => _Panel(
          message: ModelLimits.blocksViewer(model.fileSize)
              ? 'This model is very large. It can be downloaded, but phones '
                    'cannot display a model this size. Ask your '
                    'administrator for a lighter version.'
              : 'Download this model to explore it. It stays on this device '
                    'and works without a connection.',
          actions: [
            FilledButton.icon(
              key: const Key('download-start'),
              onPressed: model.fileSize == null
                  ? null
                  : () => _start(context, ref),
              icon: const Icon(Icons.download_rounded),
              label: Text('Download (${formatBytes(model.fileSize)})'),
            ),
          ],
        ),
        PreparingDownload() => const _Panel(
          message: 'Preparing the download',
          showProgress: true,
        ),
        Downloading(
          :final progress,
          :final bytesPerSecond,
          :final timeRemaining,
        ) =>
          _Panel(
            message: [
              'Downloading ${(progress * 100).toStringAsFixed(0)}%',
              if (bytesPerSecond != null)
                '${formatBytes(bytesPerSecond.round())}/s',
              if (timeRemaining != null && timeRemaining > Duration.zero)
                '${_formatRemaining(timeRemaining)} left',
            ].join(' · '),
            hint:
                'You can leave this screen. The download continues in the '
                'background.',
            progress: progress,
            showProgress: true,
            actions: [
              OutlinedButton.icon(
                key: const Key('download-pause'),
                onPressed: () => _controller(ref).pause(),
                icon: const Icon(Icons.pause_rounded),
                label: const Text('Pause'),
              ),
              TextButton(
                key: const Key('download-cancel'),
                onPressed: () => _controller(ref).cancel(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        DownloadPaused(:final progress) => _Panel(
          message: 'Paused at ${(progress * 100).toStringAsFixed(0)}%',
          hint: 'What has been downloaded so far is kept.',
          progress: progress,
          showProgress: true,
          actions: [
            FilledButton.icon(
              key: const Key('download-resume'),
              onPressed: () => _controller(ref).resume(),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Resume'),
            ),
            TextButton(
              key: const Key('download-cancel'),
              onPressed: () => _controller(ref).cancel(),
              child: const Text('Cancel'),
            ),
          ],
        ),
        VerifyingDownload() => const _Panel(
          message: 'Checking the downloaded file',
          hint: 'Large models take a moment to verify.',
          showProgress: true,
        ),
        Downloaded(:final checksumSha256, :final path, :final notice) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (notice != null) ...[
              _Notice(
                key: const Key('download-notice'),
                icon: Icons.error_outline_rounded,
                text: '$notice The version already on this device still works.',
              ),
              const SizedBox(height: Gaps.md),
            ],
            if (model.checksumSha256 != null &&
                model.checksumSha256 != checksumSha256) ...[
              _Notice(
                icon: Icons.update_rounded,
                text:
                    'A newer version of this model is available. The one on '
                    'this device still works.',
                action: TextButton(
                  key: const Key('download-update'),
                  onPressed: () => _start(context, ref),
                  child: const Text('Update'),
                ),
              ),
              const SizedBox(height: Gaps.md),
            ],
            if (model.isLargeForAr) ...[
              const _Notice(
                icon: Icons.memory_rounded,
                text:
                    'This is a large model. Some phones may not have enough '
                    'memory to display it.',
              ),
              const SizedBox(height: Gaps.md),
            ],
            FilledButton.icon(
              key: const Key('open-3d'),
              onPressed: () => _open3d(context),
              icon: const Icon(Icons.threed_rotation_rounded),
              label: const Text('View in 3D'),
            ),
            if (offersHd(model, ref.watch(deviceMemoryProvider).value)) ...[
              const SizedBox(height: Gaps.sm),
              _HdRow(model: model),
            ],
            // AR modes exist only where the device supports AR.
            if (ref.watch(arAvailabilityProvider).value ==
                ArAvailability.supported) ...[
              const SizedBox(height: Gaps.sm),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('open-ar-tabletop'),
                      onPressed: () =>
                          _openAr(context, ref, path: path, lifeSize: false),
                      icon: const Icon(Icons.table_restaurant_outlined),
                      label: const Text('AR tabletop'),
                    ),
                  ),
                  const SizedBox(width: Gaps.sm),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('open-ar-life-size'),
                      onPressed: () =>
                          _openAr(context, ref, path: path, lifeSize: true),
                      icon: const Icon(Icons.directions_walk_rounded),
                      label: const Text('AR life-size'),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: Gaps.sm),
            Row(
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: Gaps.xs),
                Expanded(
                  child: Text(
                    'Downloaded to this device',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  key: const Key('download-delete'),
                  onPressed: () => _delete(context, ref),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
        ),
        DownloadFailed(:final message) => _Panel(
          message: message,
          isError: true,
          actions: [
            FilledButton.icon(
              key: const Key('download-retry'),
              onPressed: () => _start(context, ref),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      },
      AsyncError() => _Panel(
        message: 'The download state could not be read.',
        isError: true,
        actions: [
          FilledButton(
            onPressed: () =>
                ref.invalidate(downloadControllerProvider(model.id)),
            child: const Text('Try again'),
          ),
        ],
      ),
      _ => const _Panel(message: 'Checking this device', showProgress: true),
    };
  }
}

String _millions(int count) => count >= 1000000
    ? '${(count / 1000000).toStringAsFixed(1)} million'
    : '${(count / 1000).round()} thousand';

String _formatRemaining(Duration duration) {
  if (duration.inHours >= 1) {
    return '${duration.inHours} h ${duration.inMinutes.remainder(60)} min';
  }
  if (duration.inMinutes >= 1) return '${duration.inMinutes} min';

  return '${duration.inSeconds} s';
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.message,
    this.hint,
    this.progress,
    this.showProgress = false,
    this.isError = false,
    this.actions = const [],
  });

  final String message;
  final String? hint;
  final double? progress;
  final bool showProgress;
  final bool isError;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showProgress) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              semanticsLabel: 'Download progress',
            ),
          ),
          const SizedBox(height: Gaps.sm),
        ],
        Semantics(
          liveRegion: isError,
          child: Text(
            message,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: isError ? theme.colorScheme.error : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: Gaps.xs),
          Text(
            hint!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: Gaps.md),
          Wrap(spacing: Gaps.sm, runSpacing: Gaps.sm, children: actions),
        ],
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    this.action,
    super.key,
  });

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(Gaps.md - 4),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.onSecondaryContainer),
          const SizedBox(width: Gaps.sm),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// One-line download state for a card in the model list.
class DownloadStatusLabel extends ConsumerWidget {
  const DownloadStatusLabel({required this.model, super.key});

  final HomeModel model;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = formatBytes(model.fileSize);
    final state = ref.watch(downloadControllerProvider(model.id)).value;

    final (icon, text) = switch (state) {
      Downloaded(:final checksumSha256)
          when model.checksumSha256 != null &&
              model.checksumSha256 != checksumSha256 =>
        (Icons.update_rounded, 'Update available'),
      Downloaded() => (Icons.check_circle_rounded, 'Downloaded'),
      Downloading(:final progress) => (
        Icons.downloading_rounded,
        'Downloading ${(progress * 100).toStringAsFixed(0)}%',
      ),
      DownloadPaused(:final progress) => (
        Icons.pause_circle_outline_rounded,
        'Paused ${(progress * 100).toStringAsFixed(0)}%',
      ),
      PreparingDownload() ||
      VerifyingDownload() => (Icons.downloading_rounded, 'Preparing'),
      DownloadFailed() => (Icons.error_outline_rounded, 'Download failed'),
      _ => (Icons.cloud_download_outlined, size),
    };

    return Row(
      children: [
        Icon(icon, size: 14, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: Gaps.xs),
        Expanded(
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

/// The HD copy for the 3D view: get it, watch it arrive, or remove it.
class _HdRow extends ConsumerWidget {
  const _HdRow({required this.model});

  final HomeModel model;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(hdCopyControllerProvider(model.id)).value;
    final controller = ref.read(hdCopyControllerProvider(model.id).notifier);
    final size = formatBytes(model.hd?.size);

    return switch (state) {
      null => const SizedBox.shrink(),
      HdDownloading(:final progress) => Column(
        key: const Key('hd-downloading'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Getting the HD version: ${(progress * 100).round()}%',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              TextButton(
                key: const Key('hd-cancel'),
                onPressed: controller.cancel,
                child: const Text('Cancel'),
              ),
            ],
          ),
          LinearProgressIndicator(
            value: progress > 0 ? progress : null,
            semanticsLabel: 'HD version download progress',
          ),
          const SizedBox(height: Gaps.xs),
          Text(
            'Keep the app open until it finishes.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
      HdReady() && final ready => Row(
        key: const Key('hd-ready'),
        children: [
          Icon(Icons.hd_rounded, color: theme.colorScheme.primary),
          const SizedBox(width: Gaps.sm),
          Expanded(
            child: Text(
              ready.isCurrentFor(model)
                  ? 'HD version on this device. The 3D view uses it.'
                  : 'A newer HD version is available.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (!ready.isCurrentFor(model))
            TextButton(
              key: const Key('hd-update'),
              onPressed: controller.start,
              child: const Text('Update'),
            ),
          TextButton(
            key: const Key('hd-remove'),
            onPressed: controller.remove,
            child: const Text('Remove HD'),
          ),
        ],
      ),
      HdAbsent(:final message) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            key: const Key('hd-get'),
            onPressed: controller.start,
            icon: const Icon(Icons.hd_outlined),
            label: Text('Get HD version ($size)'),
          ),
          const SizedBox(height: Gaps.xs),
          Text(
            message ??
                'Sharper surfaces in the 3D view and when walking inside. '
                    'AR keeps using the standard version.',
            key: const Key('hd-note'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: message == null ? null : theme.colorScheme.error,
            ),
          ),
        ],
      ),
    };
  }
}
