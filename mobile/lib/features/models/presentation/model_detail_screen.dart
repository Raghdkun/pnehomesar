import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/core/widgets/formatters.dart';
import 'package:pnehomesar/core/widgets/state_views.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/presentation/download_section.dart';
import 'package:pnehomesar/features/models/presentation/model_thumbnail.dart';
import 'package:pnehomesar/features/models/presentation/models_list_controller.dart';

class ModelDetailScreen extends ConsumerWidget {
  const ModelDetailScreen({required this.modelId, super.key});

  final int modelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(modelDetailProvider(modelId));

    // The copy from the list opens the screen at once; the server's answer
    // replaces it when it arrives, or takes the model away if it is gone.
    final listed = ref.watch(
      modelsListControllerProvider.select(
        (list) =>
            list.value?.items.where((item) => item.id == modelId).firstOrNull,
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(model.value?.name ?? listed?.name ?? 'Model')),
      body: SafeArea(
        top: false,
        child: switch (model) {
          AsyncData(:final value) => _Detail(model: value),
          AsyncValue(isLoading: true, hasValue: false) =>
            listed == null
                ? const LoadingView(label: 'Loading model')
                : _Detail(model: listed),
          AsyncError(:final error) when error is NotFoundFailure =>
            const MessageView(
              icon: Icons.search_off_rounded,
              title: 'No longer available',
              message:
                  'This model was removed or is no longer assigned to you.',
            ),
          AsyncError() when listed != null => _Detail(model: listed),
          AsyncError(:final error) => MessageView.failure(
            error,
            onRetry: () => ref.invalidate(modelDetailProvider(modelId)),
          ),
          _ => const LoadingView(label: 'Loading model'),
        },
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.model});

  final HomeModel model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final facts = <(IconData, String)>[
      if (model.bedrooms != null)
        (
          Icons.bed_outlined,
          '${model.bedrooms} bedroom${model.bedrooms == 1 ? '' : 's'}',
        ),
      if (model.areaSqm != null)
        (Icons.square_foot_outlined, formatArea(model.areaSqm!)),
      (Icons.sd_storage_outlined, formatBytes(model.fileSize)),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Side by side on tablets and in landscape, stacked on phones.
        final wide = constraints.maxWidth >= 720;
        final image = ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 16 / 10,
            child: ModelThumbnail(url: model.thumbnailUrl),
          ),
        );
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(model.name, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.md),
            Wrap(
              spacing: Gaps.md,
              runSpacing: Gaps.sm,
              children: [
                for (final (icon, label) in facts)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: Gaps.xs),
                      Text(label, style: theme.textTheme.bodyMedium),
                    ],
                  ),
              ],
            ),
            if (model.description?.trim().isNotEmpty ?? false) ...[
              const SizedBox(height: Gaps.md),
              Text(
                model.description!.trim(),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ],
            if (model.scaleNote?.trim().isNotEmpty ?? false) ...[
              const SizedBox(height: Gaps.md),
              Text(
                'Scale: ${model.scaleNote!.trim()}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: Gaps.lg),
            const Divider(height: 1),
            const SizedBox(height: Gaps.lg),
            DownloadSection(model: model),
          ],
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(Gaps.md),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: image),
                        const SizedBox(width: Gaps.lg),
                        Expanded(child: info),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        image,
                        const SizedBox(height: Gaps.md),
                        info,
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}
