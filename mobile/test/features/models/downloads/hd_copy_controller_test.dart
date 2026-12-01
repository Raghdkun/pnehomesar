import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/features/models/data/downloads/background_transfer_engine.dart';
import 'package:pnehomesar/features/models/data/downloads/device_conditions.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/domain/models_repository.dart';
import 'package:pnehomesar/features/models/presentation/hd_copy_controller.dart';

import '../../../helpers/download_fakes.dart';
import '../../../helpers/fakes.dart';

class _MockModelsRepository extends Mock implements ModelsRepository;

void main() {
  const id = 1;
  final standard = utf8.encode('standard copy');
  final hdBytes = utf8.encode('the sharper HD copy of the same home');
  final hdChecksum = sha256.convert(hdBytes).toString();

  late Directory base;
  late ModelLibrary library;
  late FakeDeviceConditions device;
  late _MockModelsRepository repository;
  late ProviderContainer container;

  /// What the "network" delivers, and how.
  late List<int> served;
  Object? fetchError;
  var holdAtHalf = false;
  final progressSeen = <double>[];

  HdCopyController controller() =>
      container.read(hdCopyControllerProvider(id).notifier);
  HdCopyState current() =>
      container.read(hdCopyControllerProvider(id)).requireValue;

  Future<HdCopyState> open() {
    container.listen(hdCopyControllerProvider(id), (_, next) {
      if (next.value case HdDownloading(:final progress)) {
        progressSeen.add(progress);
      }
    });

    return container.read(hdCopyControllerProvider(id).future);
  }

  setUp(() async {
    base = Directory.systemTemp.createTempSync('hd_copy_test');
    library = ModelLibrary(baseDirectory: () async => base);
    device = FakeDeviceConditions();
    repository = _MockModelsRepository();
    served = hdBytes;
    fetchError = null;
    holdAtHalf = false;
    progressSeen.clear();

    // The standard copy is on the device: HD is an extra to it.
    final file = File('${base.path}/incoming')..writeAsBytesSync(standard);
    await library.adopt(
      modelId: id,
      file: file,
      checksumSha256: sha256.convert(standard).toString(),
    );

    when(() => repository.downloadLink(id, hd: true)).thenAnswer(
      (_) async => DownloadLink(
        url: 'https://api.test/api/v1/models/1/file?variant=hd&signature=x',
        size: hdBytes.length,
        checksumSha256: hdChecksum,
      ),
    );

    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        transferEngineProvider.overrideWithValue(FakeTransferEngine(base)),
        deviceConditionsProvider.overrideWithValue(device),
        modelLibraryProvider.overrideWithValue(library),
        modelsRepositoryProvider.overrideWithValue(repository),
        hdFetcherProvider.overrideWithValue((
          url,
          savePath, {
          required onProgress,
          required cancel,
        }) async {
          onProgress(0.5);
          if (holdAtHalf) {
            await cancel.whenCancel;
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(),
              reason: 'cancelled',
            );
          }
          if (fetchError case final Object error) {
            File(savePath).writeAsBytesSync(served.sublist(0, 4));
            // The fake stands in for any failure of the transfer.
            // ignore: only_throw_errors
            throw error;
          }
          File(savePath).writeAsBytesSync(served);
          onProgress(1);
        }),
      ],
    );
  });

  tearDown(() => base.deleteSync(recursive: true));

  test('starts with no HD copy', () async {
    expect(await open(), isA<HdAbsent>());
  });

  test(
    'downloads the HD copy, checks it and keeps it beside the model',
    () async {
      await open();
      await controller().start();

      final ready = current() as HdReady;
      expect(File(ready.path).readAsBytesSync(), hdBytes);
      expect(ready.path, contains('1_hd_${hdChecksum.substring(0, 16)}'));
      expect(progressSeen, containsAllInOrder([0.0, 0.5, 1.0]));
      // The standard copy is still there for AR.
      expect(await library.find(id), isNotNull);
      expect(
        Directory('${base.path}/models')
            .listSync()
            .where((e) => e.path.endsWith('.part')),
        isEmpty,
      );
    },
  );

  test('is found again after the app restarts', () async {
    await open();
    await controller().start();
    container.invalidate(hdCopyControllerProvider(id));

    expect(
      await container.read(hdCopyControllerProvider(id).future),
      isA<HdReady>(),
    );
  });

  test('rejects a damaged file and leaves nothing behind', () async {
    served = utf8.encode('not what the server promised');
    await open();
    await controller().start();

    final state = current() as HdAbsent;
    expect(state.message, contains('damaged'));
    expect(await library.hdFiles(id), isEmpty);
    expect(
      Directory('${base.path}/models')
          .listSync()
          .where((e) => e.path.endsWith('.part')),
      isEmpty,
    );
  });

  test(
    'explains a dropped connection and cleans up the partial file',
    () async {
      fetchError = DioException.connectionError(
        requestOptions: RequestOptions(),
        reason: 'offline',
      );
      await open();
      await controller().start();

      expect((current() as HdAbsent).message, contains('did not finish'));
      expect(await library.hdFiles(id), isEmpty);
    },
  );

  test('shows the reason when the link is refused', () async {
    when(() => repository.downloadLink(id, hd: true))
        .thenThrow(const NotFoundFailure());
    await open();
    await controller().start();

    expect((current() as HdAbsent).message, isNotNull);
  });

  test('refuses without enough free storage', () async {
    device.free = 1024;
    await open();
    await controller().start();

    expect((current() as HdAbsent).message, contains('storage'));
  });

  test('can be cancelled part-way without an error message', () async {
    holdAtHalf = true;
    await open();
    final running = controller().start();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(current(), isA<HdDownloading>());

    controller().cancel();
    await running;

    expect((current() as HdAbsent).message, isNull);
  });

  test('an update replaces the older HD copy', () async {
    await open();
    await controller().start();
    final old = (current() as HdReady).path;

    final newer = utf8.encode('a re-made, even sharper HD copy');
    final newerChecksum = sha256.convert(newer).toString();
    served = newer;
    when(() => repository.downloadLink(id, hd: true)).thenAnswer(
      (_) async => DownloadLink(
        url: 'https://api.test/new',
        size: newer.length,
        checksumSha256: newerChecksum,
      ),
    );

    final model = testModel(id).copyWith(
      hd: HdInfo(size: newer.length, checksumSha256: newerChecksum),
    );
    expect((current() as HdReady).isCurrentFor(model), isFalse);

    await controller().start();

    final ready = current() as HdReady;
    expect(ready.isCurrentFor(model), isTrue);
    expect(File(old).existsSync(), isFalse);
    expect(await library.hdFiles(id), hasLength(1));
  });

  test('remove deletes only the HD copy', () async {
    await open();
    await controller().start();
    await controller().remove();

    expect(current(), isA<HdAbsent>());
    expect(await library.hdFiles(id), isEmpty);
    expect(await library.find(id), isNotNull);
  });

  test(
    'removing the model removes its HD copy, and storage counts both',
    () async {
      await open();
      await controller().start();

      expect(await library.totalBytes(), standard.length + hdBytes.length);

      await library.delete(id);

      expect(await library.hdFiles(id), isEmpty);
      expect(await library.totalBytes(), 0);
    },
  );

  test('is offered only on phones with enough memory, and only when the '
      'server has one', () {
    const gb = 1024 * 1024 * 1024;
    final withHd = testModel(id)
        .copyWith(hd: const HdInfo(size: 1, checksumSha256: 'x'));

    expect(offersHd(withHd, 8 * gb), isTrue);
    expect(offersHd(withHd, 6 * gb), isTrue);
    expect(offersHd(withHd, 4 * gb), isFalse);
    // Unknown: let the user decide.
    expect(offersHd(withHd, null), isTrue);
    expect(offersHd(testModel(id), 8 * gb), isFalse);
  });
}
