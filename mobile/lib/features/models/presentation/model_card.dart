import 'package:flutter/material.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/core/widgets/formatters.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/presentation/model_thumbnail.dart';

class ModelCard extends StatelessWidget {
  const ModelCard({
    required this.model,
    required this.onTap,
    this.status,
    super.key,
  });

  final HomeModel model;
  final VoidCallback onTap;

  /// Download state shown under the name (added by the download feature).
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 10,
              child: ModelThumbnail(url: model.thumbnailUrl),
            ),
            Padding(
              padding: const EdgeInsets.all(Gaps.md - 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    model.name,
                    style: theme.textTheme.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: Gaps.xs),
                  DefaultTextStyle.merge(
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    child: status ?? Text(formatBytes(model.fileSize)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
