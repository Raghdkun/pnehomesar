import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/features/models/data/downloads/background_transfer_engine.dart';
import 'package:pnehomesar/features/models/data/downloads/device_conditions.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/downloads/transfer_engine.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/domain/models_repository.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';

import '../../../helpers/download_fakes.dart';
import '../../../helpers/fakes.dart';

class _MockModelsRepository extends Mock implements ModelsRepository;

void main() {
  const id = 1;
  final bytes = utf8.encode('glTF binary payload');
  final checksum = sha256.convert(bytes).toString();
  final model = testModel(id).copyWith(fileSize: bytes.length);

  late Directory base;
  late FakeTransferEngine engine;
  late FakeDeviceConditions device;
  late ModelLibrary library;
  late _MockModelsRepository repository;
  late ProviderContainer container;

  DownloadController controller() =>
      container.read(downloadControllerProvider(id).notifier);
  DownloadState current() =>
      container.read(downloadControllerProvider(id)).requireValue;

  /// Lets queued asynchronous work (hashing, file moves) finish.
  Future<void> settle() async {
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final state = container.read(downloadControllerProvider(id)).value;
      if (state is! VerifyingDownload && state is! PreparingDownload) return;
    }
  }

  Future<DownloadState> open() {
    container.listen(downloadControllerProvider(id), (_, _) {});

    return container.read(downloadControllerProvider(id).future);
  }

  ProviderContainer newContainer() => ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      transferEngineProvider.overrideWithValue(engine),
      deviceConditionsProvider.overrideWithValue(device),
      modelLibraryProvider.overrideWithValue(library),
      modelsRepositoryProvider.overrideWithValue(repository),
    ],
  );

  setUp(() {
    base = Directory.systemTemp.createTempSync('download_controller_test');
    engine = FakeTransferEngine(base);
    device = FakeDeviceConditions();
    library = ModelLibrary(baseDirectory: () async => base);
    repository = _MockModelsRepository();

    when(() => repository.downloadLink(id)).thenAnswer(
      (_) async => DownloadLink(
        url: 'https://api.test/api/v1/models/1/file?signature=abc',
        size: bytes.length,
        checksumSha256: checksum,
      ),
    );

    container = newContainer();
  });

  tearDown(() => base.deleteSync(recursive: true));

  test('starts as not downloaded', () async {
    expect(await open(), const DownloadState.notDownloaded());
  });

  test('downloads, verifies the checksum and stores the file', () async {
    await open();
    await controller().start(model);

    expect(current(), const DownloadState.downloading(progress: 0));
    expect(engine.started.single.url, contains('signature=abc'));
    expect(engine.started.single.checksum, checksum);

    engine.progress(id, 0.4);

    final downloading = current() as Downloading;
    expect(downloading.progress, 0.4);
    expect(downloading.bytesPerSecond, 2 * 1024 * 1024);
    expect(downloading.timeRemaining, const Duration(seconds: 90));

    await engine.complete(id, bytes);
    await settle();

    final done = current() as Downloaded;
    expect(done.checksumSha256, checksum);
    expect(done.size, bytes.length);
    expect(File(done.path).readAsBytesSync(), bytes);
    expect((await engine.temporaryFile(id)).existsSync(), isFalse);
    expect((await library.find(id))?.checksumSha256, checksum);
  });

  test(
    'rejects a file whose checksum does not match and keeps nothing',
    () async {
      await open();
      await controller().start(model);

      await engine.complete(id, utf8.encode('tampered or truncated'));
      await settle();

      expect(current(), isA<DownloadFailed>());
      expect((current() as DownloadFailed).message, contains('damaged'));
      expect(await library.find(id), isNull);
      expect((await engine.temporaryFile(id)).existsSync(), isFalse);
    },
  );

  test('refuses to start without enough free storage', () async {
    device.free = bytes.length + kStorageHeadroomBytes - 1;
    await open();

    await controller().start(model);

    expect((current() as DownloadFailed).message, contains('storage'));
    expect(engine.started, isEmpty);
  });

  test('starts when the platform cannot report free storage', () async {
    device.free = null;
    await open();

    await controller().start(model);

    expect(engine.started, hasLength(1));
  });

  test('preflight reports space and mobile data', () async {
    device
      ..free = 10
      ..mobile = true;
    await open();

    final preflight = await controller().preflight(model);

    expect(preflight.enoughSpace, isFalse);
    expect(preflight.onMobileData, isTrue);
    expect(preflight.requiredBytes, bytes.length + kStorageHeadroomBytes);
  });

  test('shows a clear message when the link cannot be obtained', () async {
    when(() => repository.downloadLink(id)).thenThrow(const NotFoundFailure());
    await open();

    await controller().start(model);

    expect(
      (current() as DownloadFailed).message,
      const NotFoundFailure().message,
    );

    when(() => repository.downloadLink(id)).thenThrow(const NetworkFailure());
    await controller().start(model);

    expect(
      (current() as DownloadFailed).message,
      const NetworkFailure().message,
    );
  });

  test('pauses and resumes, keeping the progress', () async {
    await open();
    await controller().start(model);
    engine.progress(id, 0.3);

    await controller().pause();
    expect(current(), const DownloadState.paused(progress: 0.3));

    await controller().resume();
    expect(current(), const DownloadState.downloading(progress: 0.3));

    // A resumed transfer that briefly reports less must not move backwards.
    engine.progress(id, 0.1);
    expect((current() as Downloading).progress, 0.3);

    engine.progress(id, 0.6);
    expect((current() as Downloading).progress, 0.6);
  });

  test('reports a paused transfer the platform paused itself', () async {
    await open();
    await controller().start(model);
    engine
      ..progress(id, 0.5)
      ..emit(const TransferEvent(modelId: id, status: TransferStatus.paused));

    expect(current(), const DownloadState.paused(progress: 0.5));
  });

  test('explains when a paused download cannot be resumed', () async {
    await open();
    await controller().start(model);
    engine.progress(id, 0.3);
    await controller().pause();

    engine.resumeSucceeds = false;
    await controller().resume();

    expect((current() as DownloadFailed).message, contains('start it again'));
  });

  test('cancel discards the partial file', () async {
    await open();
    await controller().start(model);
    engine.progress(id, 0.3);
    (await engine.temporaryFile(id)).writeAsStringSync('partial');

    await controller().cancel();

    expect(current(), const DownloadState.notDownloaded());
    expect((await engine.temporaryFile(id)).existsSync(), isFalse);
  });

  test('explains a removed model and a dropped connection', () async {
    await open();

    final expected = {
      404: 'no longer available',
      null: 'Check your connection',
    };

    for (final entry in expected.entries) {
      await controller().start(model);
      engine.fail(id, httpStatus: entry.key);
      await settle();
      await Future<void>.delayed(Duration.zero);

      expect(
        (current() as DownloadFailed).message,
        contains(entry.value),
        reason: '${entry.key}',
      );
    }
  });

  test('an expired link is renewed once without asking the user', () async {
    await open();
    await controller().start(model);

    engine.fail(id, httpStatus: 403);
    await settle();
    await Future<void>.delayed(Duration.zero);

    // A new link was requested and the download is running again.
    verify(() => repository.downloadLink(id)).called(2);
    expect(engine.started, hasLength(2));
    expect(current(), isA<Downloading>());

    // If the fresh link is refused as well, stop and say so.
    engine.fail(id, httpStatus: 403);
    await settle();
    await Future<void>.delayed(Duration.zero);

    expect((current() as DownloadFailed).message, contains('link expired'));
    expect(engine.started, hasLength(2));
  });

  test('never stays on "preparing" when the transfer cannot start', () async {
    await open();
    engine.startError = StateError('no storage access');

    await controller().start(model);
    await settle();

    expect(
      (current() as DownloadFailed).message,
      contains('could not be started'),
    );
  });

  test('a failed update leaves the stored version in use', () async {
    await open();
    await controller().start(model);
    await engine.complete(id, bytes);
    await settle();
    final stored = current() as Downloaded;

    await controller().start(model);
    engine.fail(id);
    await settle();
    await Future<void>.delayed(Duration.zero);

    final after = current() as Downloaded;
    expect(after.path, stored.path);
    expect(File(after.path).existsSync(), isTrue);
    expect(after.notice, contains('did not finish'));
  });

  test('a second start while one is running is ignored', () async {
    await open();
    await controller().start(model);
    await controller().start(model);

    expect(engine.started, hasLength(1));
  });

  test('delete removes the stored file', () async {
    await open();
    await controller().start(model);
    await engine.complete(id, bytes);
    await settle();
    final path = (current() as Downloaded).path;

    await controller().delete();

    expect(current(), const DownloadState.notDownloaded());
    expect(File(path).existsSync(), isFalse);
    expect(await library.find(id), isNull);
  });

  test('keeps the old version usable while an update downloads', () async {
    await open();
    await controller().start(model);
    await engine.complete(id, bytes);
    await settle();
    final oldPath = (current() as Downloaded).path;

    final newBytes = utf8.encode('a newer export of the same home');
    final newChecksum = sha256.convert(newBytes).toString();
    when(() => repository.downloadLink(id)).thenAnswer(
      (_) async => DownloadLink(
        url: 'https://api.test/new',
        size: newBytes.length,
        checksumSha256: newChecksum,
      ),
    );

    await controller().start(model);
    engine.progress(id, 0.5);

    expect(File(oldPath).existsSync(), isTrue);

    await engine.complete(id, newBytes);
    await settle();

    final updated = current() as Downloaded;
    expect(updated.checksumSha256, newChecksum);
    expect(File(oldPath).existsSync(), isFalse);
    expect(File(updated.path).readAsBytesSync(), newBytes);
  });

  group('after an app restart', () {
    test('a stored model is still downloaded', () async {
      await open();
      await controller().start(model);
      await engine.complete(id, bytes);
      await settle();

      container = newContainer();

      expect(await open(), isA<Downloaded>());
    });

    test('a running transfer shows its progress', () async {
      engine.seed(
        TransferEvent(
          modelId: id,
          status: TransferStatus.running,
          progress: 0.7,
          checksumSha256: checksum,
        ),
      );

      expect(await open(), const DownloadState.downloading(progress: 0.7));
    });

    test('a paused transfer can be resumed', () async {
      engine.seed(
        TransferEvent(
          modelId: id,
          status: TransferStatus.paused,
          progress: 0.2,
          checksumSha256: checksum,
        ),
      );

      expect(await open(), const DownloadState.paused(progress: 0.2));

      await controller().resume();
      expect(current(), const DownloadState.downloading(progress: 0.2));
    });

    test(
      'a transfer that finished in the background is verified and stored',
      () async {
        (await engine.temporaryFile(id)).writeAsBytesSync(bytes);
        engine.seed(
          TransferEvent(
            modelId: id,
            status: TransferStatus.complete,
            checksumSha256: checksum,
          ),
        );

        expect(await open(), const DownloadState.verifying());
        await settle();

        expect(current(), isA<Downloaded>());
        expect((await library.find(id))?.checksumSha256, checksum);
      },
    );
  });
}
