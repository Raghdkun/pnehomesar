import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pnehomesar/features/auth/domain/user.dart';
import 'package:pnehomesar/features/auth/presentation/auth_controller.dart';
import 'package:pnehomesar/features/models/data/downloads/background_transfer_engine.dart';
import 'package:pnehomesar/features/models/data/downloads/device_conditions.dart';
import 'package:pnehomesar/features/models/data/downloads/local_data_cleaner.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/domain/models_repository.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';
import 'package:pnehomesar/features/models/presentation/models_list_controller.dart';

import '../../../helpers/download_fakes.dart';
import '../../../helpers/fakes.dart';

class _MockModelsRepository extends Mock implements ModelsRepository;

class _SignedIn extends AuthController {
  @override
  Future<User?> build() async => testUser;
}

void main() {
  late Directory base;
  late FakeTransferEngine engine;
  late ModelLibrary library;
  late _MockModelsRepository repository;
  late ProviderContainer container;

  Future<DownloadedModel> store(int id) async {
    final file = File('${base.path}/incoming_$id')
      ..writeAsStringSync('glTF$id');

    return await library.adopt(
      modelId: id,
      file: file,
      checksumSha256: '$id' * 64,
    );
  }

  setUp(() {
    base = Directory.systemTemp.createTempSync('local_data_cleaner_test');
    engine = FakeTransferEngine(base);
    library = ModelLibrary(baseDirectory: () async => base);
    repository = _MockModelsRepository();
    when(() => repository.clearCache()).thenAnswer((_) async {});
    when(() => repository.cached()).thenAnswer((_) async => []);

    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        transferEngineProvider.overrideWithValue(engine),
        deviceConditionsProvider.overrideWithValue(FakeDeviceConditions()),
        modelLibraryProvider.overrideWithValue(library),
        modelsRepositoryProvider.overrideWithValue(repository),
        authControllerProvider.overrideWith(_SignedIn.new),
      ],
    );
  });

  tearDown(() => base.deleteSync(recursive: true));

  test('a screen showing "Downloaded" is corrected after cleanup', () async {
    await store(1);
    container.listen(downloadControllerProvider(1), (_, _) {});

    expect(
      await container.read(downloadControllerProvider(1).future),
      isA<Downloaded>(),
    );

    await container.read(localDataCleanerProvider).clearEverything();

    expect(
      await container.read(downloadControllerProvider(1).future),
      const DownloadState.notDownloaded(),
    );
  });

  test(
    'files and the saved list still go when the transfer plugin fails',
    () async {
      final stored = await store(1);
      final path = await library.pathOf(stored);
      engine.cancelAllError = StateError('plugin unavailable');

      await container.read(localDataCleanerProvider).clearEverything();

      expect(File(path).existsSync(), isFalse);
      expect(await library.find(1), isNull);
      verify(() => repository.clearCache()).called(1);
    },
  );

  test('a download is kept when the fetched list is shorter than the '
      'server says it should be', () async {
    await store(2);

    // Two models exist, but one went missing between page requests.
    when(() => repository.fetchPage(1)).thenAnswer(
      (_) async => ModelsPage(
        items: [testModel(1)],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      ),
    );

    await container.read(authControllerProvider.future);
    container.listen(modelsListControllerProvider, (_, _) {});
    await container.read(modelsListControllerProvider.future);

    expect(await library.find(2), isNotNull);

    // Once the list is complete and the model is not in it, it goes.
    when(() => repository.fetchPage(1)).thenAnswer(
      (_) async => ModelsPage(
        items: [testModel(1)],
        currentPage: 1,
        lastPage: 1,
        total: 1,
      ),
    );
    await container.read(modelsListControllerProvider.notifier).refresh();

    expect(await library.find(2), isNull);
  });
}
