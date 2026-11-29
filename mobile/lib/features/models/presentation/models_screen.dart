import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pnehomesar/core/routing/app_router.dart';
import 'package:pnehomesar/core/theme/app_theme.dart';
import 'package:pnehomesar/core/widgets/state_views.dart';
import 'package:pnehomesar/features/models/presentation/download_section.dart';
import 'package:pnehomesar/features/models/presentation/model_card.dart';
import 'package:pnehomesar/features/models/presentation/models_list_controller.dart';

class ModelsScreen extends ConsumerStatefulWidget {
  const ModelsScreen({super.key});

  @override
  ConsumerState<ModelsScreen> createState() => _ModelsScreenState();
}

class _ModelsScreenState extends ConsumerState<ModelsScreen> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    // Start fetching a little before the end is reached.
    if (_scroll.position.extentAfter < 400) {
      unawaited(ref.read(modelsListControllerProvider.notifier).loadMore());
    }
  }

  Future<void> _refresh() async {
    final failure = await ref
        .read(modelsListControllerProvider.notifier)
        .refresh();

    if (failure != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(modelsListControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('My models'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push(AppRoutes.settings),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator.adaptive(
          onRefresh: _refresh,
          child: switch (list) {
            // A retry after an error: show progress, not the stale error.
            AsyncValue(isLoading: true, hasValue: false) => const LoadingView(
              label: 'Loading your models',
            ),
            AsyncData(:final value) when value.items.isEmpty =>
              const MessageView(
                icon: Icons.home_work_outlined,
                title: 'No models yet',
                message:
                    'Models appear here once your administrator assigns them '
                    'to you. Pull down to check again.',
              ),
            AsyncData(:final value) => _Grid(state: value, scroll: _scroll),
            AsyncError(:final error) => MessageView.failure(
              error,
              onRetry: () => ref.invalidate(modelsListControllerProvider),
            ),
            _ => const LoadingView(label: 'Loading your models'),
          },
        ),
      ),
    );
  }
}

class _Grid extends ConsumerWidget {
  const _Grid({required this.state, required this.scroll});

  final ModelsListState state;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // Taller tiles when the user has enlarged system text, so two lines of
    // a name still fit.
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    return CustomScrollView(
      controller: scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (state.offline)
          SliverToBoxAdapter(
            child: Semantics(
              liveRegion: true,
              child: Container(
                color: theme.colorScheme.secondaryContainer,
                padding: const EdgeInsets.symmetric(
                  horizontal: Gaps.md,
                  vertical: Gaps.sm,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.wifi_off_rounded,
                      size: 18,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: Gaps.sm),
                    Expanded(
                      child: Text(
                        'You are offline. Showing the list from your last '
                        'visit.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.all(Gaps.md),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              // Two columns on a phone, more on tablets and in landscape.
              final width = constraints.crossAxisExtent;
              final columns = (width / 260).ceil().clamp(2, 8);
              final tileWidth = (width - Gaps.md * (columns - 1)) / columns;
              // Image at 16:10, then padding and up to three lines of text
              // that grow with the system text size.
              final tileHeight = tileWidth * 10 / 16 + 24 + 64 * textScale;

              return SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: Gaps.md,
                  crossAxisSpacing: Gaps.md,
                  mainAxisExtent: tileHeight,
                ),
                itemCount: state.items.length,
                itemBuilder: (context, index) {
                  final model = state.items[index];

                  return ModelCard(
                    key: ValueKey(model.id),
                    model: model,
                    status: DownloadStatusLabel(model: model),
                    onTap: () => context.push(AppRoutes.model(model.id)),
                  );
                },
              );
            },
          ),
        ),
        if (state.loadingMore)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(Gaps.lg),
              child: LoadingView(label: 'Loading more models'),
            ),
          ),
        if (state.loadMoreFailure != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(Gaps.md),
              child: Column(
                children: [
                  Text(
                    state.loadMoreFailure!.message,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Gaps.sm),
                  OutlinedButton(
                    onPressed: () => ref
                        .read(modelsListControllerProvider.notifier)
                        .loadMore(),
                    child: const Text('Load more'),
                  ),
                ],
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: Gaps.lg)),
      ],
    );
  }
}
