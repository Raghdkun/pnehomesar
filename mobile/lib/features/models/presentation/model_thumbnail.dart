import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';

/// A model's thumbnail, or a neutral placeholder. The image endpoint needs
/// the bearer token; the URL carries a version so it is a stable cache key.
class ModelThumbnail extends ConsumerWidget {
  const ModelThumbnail({required this.url, super.key});

  final String? url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final token = ref.watch(sessionHolderProvider).token;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.home_work_outlined,
          size: 40,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    if (url == null || token == null) return placeholder;

    return CachedNetworkImage(
      imageUrl: url!,
      httpHeaders: {'Authorization': 'Bearer $token'},
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}
