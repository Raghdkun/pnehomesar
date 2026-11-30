import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/features/auth/domain/user.dart';
import 'package:pnehomesar/features/auth/presentation/auth_controller.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/models_repository.dart';
import 'package:pnehomesar/features/models/presentation/models_list_controller.dart';

import '../../helpers/fakes.dart';

class _MockModelsRepository extends Mock implements ModelsRepository;

class _SignedIn extends AuthController {
  @override
  Future<User?> build() async => testUser;
}

ModelsPage _page(List<int> ids, {int page = 1, int lastPage = 1}) => ModelsPage(
  items: [for (final id in ids) testModel(id)],
  currentPage: page,
  lastPage: lastPage,
  total: ids.length,
);

void main() {
  late _MockModelsRepository repository;
  late ProviderContainer container;

  ModelsListController controller() =>
      container.read(modelsListControllerProvider.notifier);
  ModelsListState current() =>
      container.read(modelsListControllerProvider).requireValue;

  /// Opens the list the way the screen does: something is listening to it.
  Future<ModelsListState> load() {
    container.listen(modelsListControllerProvider, (_, _) {});

    return container.read(modelsListControllerProvider.future);
  }

  setUp(() async {
    repository = _MockModelsRepository();
    when(() => repository.cached()).thenAnswer((_) async => []);

    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        modelsRepositoryProvider.overrideWithValue(repository),
        authControllerProvider.overrideWith(_SignedIn.new),
      ],
    );

    // As in the app: the user is known before the list is first shown.
    await container.read(authControllerProvider.future);
  });

  test('loads the first page', () async {
    when(() => repository.fetchPage(1))
        .thenAnswer((_) async => _page([1, 2], lastPage: 2));

    final state = await load();

    expect(state.items.map((m) => m.id), [1, 2]);
    expect(state.hasMore, isTrue);
    expect(state.offline, isFalse);
  });

  test('an empty list is data, not an error', () async {
    when(() => repository.fetchPage(1)).thenAnswer((_) async => _page([]));

    final state = await load();

    expect(state.items, isEmpty);
    expect(state.hasMore, isFalse);
  });

  test('loadMore appends the next page and stops at the last one', () async {
    when(() => repository.fetchPage(1))
        .thenAnswer((_) async => _page([1, 2], lastPage: 2));
    when(() => repository.fetchPage(2))
        .thenAnswer((_) async => _page([3], page: 2, lastPage: 2));

    await load();
    await controller().loadMore();

    expect(current().items.map((m) => m.id), [1, 2, 3]);
    expect(current().hasMore, isFalse);

    await controller().loadMore();

    verify(() => repository.fetchPage(2)).called(1);
    verifyNever(() => repository.fetchPage(3));
  });

  test('a model that shifted onto the next page is not listed twice', () async {
    // A model was added on the server between the two requests.
    when(() => repository.fetchPage(1))
        .thenAnswer((_) async => _page([1, 2], lastPage: 2));
    when(() => repository.fetchPage(2))
        .thenAnswer((_) async => _page([2, 3], page: 2, lastPage: 2));

    await load();
    await controller().loadMore();

    expect(current().items.map((m) => m.id), [1, 2, 3]);
  });

  test('loadMore ignores a second call while one is running', () async {
    when(() => repository.fetchPage(1))
        .thenAnswer((_) async => _page([1], lastPage: 3));
    when(() => repository.fetchPage(2)).thenAnswer((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return _page([2], page: 2, lastPage: 3);
    });

    await load();
    await Future.wait([controller().loadMore(), controller().loadMore()]);

    verify(() => repository.fetchPage(2)).called(1);
    expect(current().items.map((m) => m.id), [1, 2]);
  });

  test('a failed loadMore keeps the list and can be retried', () async {
    when(() => repository.fetchPage(1))
        .thenAnswer((_) async => _page([1], lastPage: 2));
    when(() => repository.fetchPage(2)).thenThrow(const ServerFailure());

    await load();
    await controller().loadMore();

    expect(current().items.map((m) => m.id), [1]);
    expect(current().loadMoreFailure, isA<ServerFailure>());
    expect(current().loadingMore, isFalse);

    when(() => repository.fetchPage(2))
        .thenAnswer((_) async => _page([2], page: 2, lastPage: 2));
    await controller().loadMore();

    expect(current().items.map((m) => m.id), [1, 2]);
    expect(current().loadMoreFailure, isNull);
  });

  test('offline with a saved list: shows it and marks it offline', () async {
    when(() => repository.fetchPage(1)).thenThrow(const NetworkFailure());
    when(() => repository.cached())
        .thenAnswer((_) async => [testModel(1), testModel(2)]);

    final state = await load();

    expect(state.items, hasLength(2));
    expect(state.offline, isTrue);
    expect(state.hasMore, isFalse);

    // Nothing to page through while offline.
    await controller().loadMore();
    verifyNever(() => repository.fetchPage(2));
  });

  test('offline with nothing saved is an error', () async {
    when(() => repository.fetchPage(1)).thenThrow(const NetworkFailure());

    await expectLater(load(), throwsA(isA<NetworkFailure>()));
  });

  test('a server error is not hidden behind the offline copy', () async {
    when(() => repository.fetchPage(1)).thenThrow(const ServerFailure());
    when(() => repository.cached()).thenAnswer((_) async => [testModel(1)]);

    await expectLater(load(), throwsA(isA<ServerFailure>()));
  });

  test('refresh replaces the list', () async {
    when(() => repository.fetchPage(1)).thenAnswer((_) async => _page([1, 2]));
    await load();

    when(() => repository.fetchPage(1)).thenAnswer((_) async => _page([2, 3]));
    final failure = await controller().refresh();

    expect(failure, isNull);
    expect(current().items.map((m) => m.id), [2, 3]);
  });

  test('a failed refresh keeps the list on screen and reports why', () async {
    when(() => repository.fetchPage(1)).thenAnswer((_) async => _page([1, 2]));
    await load();

    when(() => repository.fetchPage(1)).thenThrow(const ServerFailure());
    final failure = await controller().refresh();

    expect(failure, isA<ServerFailure>());
    expect(current().items.map((m) => m.id), [1, 2]);
  });

  test('refresh recovers from offline', () async {
    when(() => repository.fetchPage(1)).thenThrow(const NetworkFailure());
    when(() => repository.cached()).thenAnswer((_) async => [testModel(1)]);
    await load();
    expect(current().offline, isTrue);

    when(() => repository.fetchPage(1)).thenAnswer((_) async => _page([1, 4]));
    await controller().refresh();

    expect(current().offline, isFalse);
    expect(current().items.map((m) => m.id), [1, 4]);
  });
}
