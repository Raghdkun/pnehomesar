import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/features/auth/presentation/auth_controller.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';

part 'models_list_controller.freezed.dart';

@freezed
abstract class ModelsListState with _$ModelsListState {
  const factory ModelsListState({
    @Default(<HomeModel>[]) List<HomeModel> items,
    @Default(1) int page,
    @Default(false) bool hasMore,
    @Default(false) bool loadingMore,

    /// The list came from the offline copy because the network failed.
    @Default(false) bool offline,

    /// Loading the next page failed; the items already shown stay.
    AppFailure? loadMoreFailure,
  }) = _ModelsListState;
}

class ModelsListController extends AsyncNotifier<ModelsListState> {
  @override
  Future<ModelsListState> build() async {
    // Rebuild from scratch for a different user: never show one person's
    // list to the next.
    ref.watch(authControllerProvider.select((auth) => auth.value?.id));

    return await _firstPage();
  }

  Future<ModelsListState> _firstPage() async {
    final repository = ref.read(modelsRepositoryProvider);

    try {
      final page = await repository.fetchPage(1);

      return ModelsListState(items: page.items, hasMore: page.hasMore);
    } on NetworkFailure {
      final cached = await repository.cached();
      if (cached.isEmpty) rethrow;

      return ModelsListState(items: cached, offline: true);
    }
  }

  /// Pull to refresh. Keeps the current list on screen while reloading, and
  /// if that fails with a list already showing, reports it without
  /// replacing the list by an error screen.
  Future<AppFailure?> refresh() async {
    final previous = state.value;

    try {
      state = AsyncData(await _firstPage());
      return null;
    } on AppFailure catch (failure, stack) {
      if (previous != null && previous.items.isNotEmpty) {
        state = AsyncData(
          previous.copyWith(offline: failure is NetworkFailure),
        );
        return failure;
      }

      state = AsyncError(failure, stack);
      return failure;
    }
  }

  Future<void> loadMore() async {
    final current = state.value;

    if (current == null ||
        !current.hasMore ||
        current.loadingMore ||
        current.offline) {
      return;
    }

    state = AsyncData(
      current.copyWith(loadingMore: true, loadMoreFailure: null),
    );

    try {
      final next = await ref
          .read(modelsRepositoryProvider)
          .fetchPage(current.page + 1);

      state = AsyncData(
        current.copyWith(
          items: [...current.items, ...next.items],
          page: next.currentPage,
          hasMore: next.hasMore,
          loadingMore: false,
          loadMoreFailure: null,
        ),
      );
    } on AppFailure catch (failure) {
      state = AsyncData(
        current.copyWith(loadingMore: false, loadMoreFailure: failure),
      );
    }
  }
}

final modelsListControllerProvider =
    AsyncNotifierProvider<ModelsListController, ModelsListState>(
      ModelsListController.new,
    );

/// One model for the detail screen: the copy already in the list first (so
/// the screen opens instantly and works offline), then the server's.
final FutureProviderFamily<HomeModel, int> modelDetailProvider = FutureProvider
    .autoDispose
    .family<HomeModel, int>((ref, id) async {
      final repository = ref.watch(modelsRepositoryProvider);
      final listed = ref
          .read(modelsListControllerProvider)
          .value
          ?.items
          .where((model) => model.id == id)
          .firstOrNull;

      try {
        return await repository.fetchOne(id);
      } on NetworkFailure {
        final fallback =
            listed ??
            (await repository.cached()).where((m) => m.id == id).firstOrNull;
        if (fallback == null) rethrow;

        return fallback;
      }
    });
