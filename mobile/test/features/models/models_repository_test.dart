import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/core/networking/api_client.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';
import 'package:pnehomesar/features/models/data/models_api.dart';
import 'package:pnehomesar/features/models/data/models_cache.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';

import '../../helpers/fakes.dart';

void main() {
  late FakeApiAdapter api;
  late Directory directory;
  late ModelsRepositoryImpl repository;

  setUp(() {
    api = FakeApiAdapter();
    directory = Directory.systemTemp.createTempSync('models_cache_test');

    final dio = buildDio(
      SessionHolder()..token = '1|token',
      baseUrl: 'https://api.test/api/v1',
    )..httpClientAdapter = api;

    repository = ModelsRepositoryImpl(
      api: ModelsApi(dio),
      cache: ModelsCache(directory: () async => directory),
    );
  });

  tearDown(() => directory.deleteSync(recursive: true));

  test('fetchPage parses models and pagination', () async {
    api.json('GET', '/api/v1/models', pageJson([1, 2], lastPage: 3, total: 50));

    final page = await repository.fetchPage(1);

    expect(page.items.map((m) => m.id), [1, 2]);
    expect(page.items.first.areaSqm, 185);
    expect(page.items.first.checksumSha256, 'checksum-1');
    expect(page.items.first.fileSize, 41943040);
    expect(page.hasMore, isTrue);
    expect(page.total, 50);
    expect(api.requests.single.queryParameters, {'page': 1, 'per_page': 20});
    expect(api.requests.single.headers['Authorization'], 'Bearer 1|token');
  });

  test('tolerates optional fields being null', () async {
    api.json('GET', '/api/v1/models', {
      'data': [
        {'id': 9, 'name': 'Bare'},
      ],
      'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
    });

    final model = (await repository.fetchPage(1)).items.single;

    expect(model.name, 'Bare');
    expect(model.description, isNull);
    expect(model.fileSize, isNull);
    expect(model.isLargeForAr, isFalse);
  });

  test('keeps every fetched page for offline use', () async {
    api.on(
      'GET',
      '/api/v1/models',
      (request) => FakeResponse(
        200,
        request.queryParameters['page'] == 1
            ? pageJson([1, 2], lastPage: 2)
            : pageJson([3], page: 2, lastPage: 2),
      ),
    );

    await repository.fetchPage(1);
    await repository.fetchPage(2);

    expect((await repository.cached()).map((m) => m.id), [1, 2, 3]);
  });

  test('a fresh first page replaces the offline copy', () async {
    api.json('GET', '/api/v1/models', pageJson([1, 2]));
    await repository.fetchPage(1);

    // Model 2 was unassigned in the meantime.
    api.json('GET', '/api/v1/models', pageJson([1]));
    await repository.fetchPage(1);

    expect((await repository.cached()).map((m) => m.id), [1]);
  });

  test(
    'offline: fetchPage throws NetworkFailure and the cache survives',
    () async {
      api.json('GET', '/api/v1/models', pageJson([1, 2]));
      await repository.fetchPage(1);

      api.offline = true;

      await expectLater(
        repository.fetchPage(1),
        throwsA(isA<NetworkFailure>()),
      );
      expect((await repository.cached()).map((m) => m.id), [1, 2]);
    },
  );

  test(
    'fetchOne returns the model, or NotFoundFailure when unassigned',
    () async {
      api.json('GET', '/api/v1/models/5', {
        'data': modelJson(5, name: 'Villa'),
      });

      expect((await repository.fetchOne(5)).name, 'Villa');

      await expectLater(
        repository.fetchOne(6),
        throwsA(isA<NotFoundFailure>()),
      );
    },
  );

  test('clearCache removes the offline copy', () async {
    api.json('GET', '/api/v1/models', pageJson([1]));
    await repository.fetchPage(1);

    await repository.clearCache();

    expect(await repository.cached(), isEmpty);
  });

  test('a damaged cache file reads as empty instead of crashing', () async {
    File('${directory.path}/models_list.json').writeAsStringSync('{not json');

    expect(await repository.cached(), isEmpty);
  });
}
