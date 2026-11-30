import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show AsyncNotifierProviderFamily;
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/features/models/data/downloads/background_transfer_engine.dart';
import 'package:pnehomesar/features/models/data/downloads/checksum.dart';
import 'package:pnehomesar/features/models/data/downloads/device_conditions.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/downloads/transfer_engine.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';

/// Space kept free on top of the file itself, so the download does not
/// leave the phone unable to take a photo or update an app.
const int kStorageHeadroomBytes = 200 * 1024 * 1024;

/// What the UI should check with the user before a download starts.
class DownloadPreflight {
  const DownloadPreflight({
    required this.requiredBytes,
    required this.freeBytes,
    required this.onMobileData,
  });

  final int requiredBytes;

  /// Null when the platform would not report it.
  final int? freeBytes;
  final bool onMobileData;

  bool get enoughSpace => freeBytes == null || freeBytes! >= requiredBytes;
}

/// One model's download: start, progress, pause, resume, cancel, verify,
/// store, delete. Survives leaving the screen and restarting the app.
class DownloadController extends AsyncNotifier<DownloadState> {
  DownloadController(this.modelId);

  final int modelId;

  /// Checksum the file being downloaded must have.
  String? _expectedChecksum;
  bool _verifying = false;

  /// Name for the system download notification, kept for automatic restarts.
  String? _displayName;

  /// An expired link is renewed automatically, once per download.
  bool _renewedLink = false;

  TransferEngine get _engine => ref.read(transferEngineProvider);
  ModelLibrary get _library => ref.read(modelLibraryProvider);

  @override
  Future<DownloadState> build() async {
    final subscription = ref
        .watch(transferEngineProvider)
        .events
        .where((event) => event.modelId == modelId)
        .listen(_onEvent);
    ref.onDispose(subscription.cancel);

    return await _restore();
  }

  /// Work out where things stand: on first use and after an app restart.
  Future<DownloadState> _restore() async {
    final stored = await _library.find(modelId);

    if (stored != null) return await _downloaded(stored);

    final transfer = await _engine.current(modelId);
    _expectedChecksum = transfer?.checksumSha256 ?? _expectedChecksum;

    switch (transfer?.status) {
      case TransferStatus.queued || TransferStatus.running:
        return DownloadState.downloading(progress: transfer?.progress ?? 0);
      case TransferStatus.paused:
        return DownloadState.paused(progress: transfer?.progress ?? 0);
      case TransferStatus.complete:
        // Finished while the app was closed: it still needs checking.
        unawaited(_verify());
        return const DownloadState.verifying();
      case TransferStatus.failed || TransferStatus.cancelled || null:
        return const DownloadState.notDownloaded();
    }
  }

  Future<DownloadState> _downloaded(
    DownloadedModel stored, {
    String? notice,
  }) async => DownloadState.downloaded(
    path: await _library.pathOf(stored),
    size: stored.size,
    checksumSha256: stored.checksumSha256,
    notice: notice,
  );

  /// A download that did not work out. If an earlier version of the model
  /// is still stored (this was an update), that copy stays usable and the
  /// problem is shown beside it instead of replacing it.
  Future<void> _failWith(String message) async {
    final stored = await _library.find(modelId);

    state = AsyncData(
      stored == null
          ? DownloadState.failed(message: message)
          : await _downloaded(stored, notice: message),
    );
  }

  /// Facts for the confirmation shown before starting.
  Future<DownloadPreflight> preflight(HomeModel model) async {
    final conditions = ref.read(deviceConditionsProvider);

    return DownloadPreflight(
      requiredBytes: (model.fileSize ?? 0) + kStorageHeadroomBytes,
      freeBytes: await conditions.freeBytes(),
      onMobileData: await conditions.onMobileData(),
    );
  }

  /// Start (or restart) the download. Any stored older version stays usable
  /// until the new file has been verified.
  Future<void> start(HomeModel model) async {
    final current = state.value;

    if (current is PreparingDownload ||
        current is Downloading ||
        current is VerifyingDownload) {
      return;
    }

    _displayName = model.name;
    _renewedLink = false;

    await _begin();
  }

  Future<void> _begin() async {
    state = const AsyncData(DownloadState.preparing());

    try {
      final link = await ref
          .read(modelsRepositoryProvider)
          .downloadLink(modelId);
      final free = await ref.read(deviceConditionsProvider).freeBytes();

      if (free != null && free < link.size + kStorageHeadroomBytes) {
        await _failWith(
          'There is not enough free storage on this device for this '
          'model. Free up some space and try again.',
        );
        return;
      }

      _expectedChecksum = link.checksumSha256;

      await _engine.start(
        modelId: modelId,
        url: link.url,
        checksumSha256: link.checksumSha256,
        displayName: _displayName ?? 'Model',
      );

      // The engine may already have reported progress or a failure.
      if (state.value is PreparingDownload) {
        state = const AsyncData(DownloadState.downloading(progress: 0));
      }
    } on AppFailure catch (failure) {
      await _failWith(failure.message);
    } on Object {
      // The transfer plugin itself refused (no storage access, and so on).
      // Never leave the screen stuck on "Preparing".
      await _failWith('The download could not be started. Please try again.');
    }
  }

  Future<void> pause() async {
    final current = state.value;

    if (current is Downloading && await _engine.pause(modelId)) {
      state = AsyncData(DownloadState.paused(progress: current.progress));
    }
  }

  Future<void> resume() async {
    final current = state.value;

    if (current is! DownloadPaused) return;

    if (await _engine.resume(modelId)) {
      state = AsyncData(DownloadState.downloading(progress: current.progress));
    } else {
      // The partial file is gone or the server will not continue it.
      state = const AsyncData(
        DownloadState.failed(
          message: 'The download could not be resumed. Please start it again.',
        ),
      );
    }
  }

  /// Stop an unfinished download and discard what was fetched.
  Future<void> cancel() async {
    await _engine.cancel(modelId);
    state = AsyncData(await _restore());
  }

  /// Remove the stored file from this device.
  Future<void> delete() async {
    await _engine.cancel(modelId);
    await _library.delete(modelId);
    state = const AsyncData(DownloadState.notDownloaded());
  }

  void _onEvent(TransferEvent event) {
    _expectedChecksum = event.checksumSha256 ?? _expectedChecksum;

    final current = state.value;
    final progress = switch (current) {
      Downloading(:final progress) ||
      DownloadPaused(:final progress) => progress,
      _ => 0.0,
    };

    switch (event.status) {
      case TransferStatus.queued:
        state = AsyncData(DownloadState.downloading(progress: progress));
      case TransferStatus.running:
        state = AsyncData(
          DownloadState.downloading(
            // Never show progress going backwards after a resume.
            progress: (event.progress ?? progress) < progress
                ? progress
                : event.progress ?? progress,
            bytesPerSecond: event.bytesPerSecond,
            timeRemaining: event.timeRemaining,
          ),
        );
      case TransferStatus.paused:
        state = AsyncData(DownloadState.paused(progress: progress));
      case TransferStatus.complete:
        unawaited(_verify());
      case TransferStatus.cancelled:
        if (current is! Downloaded) {
          state = const AsyncData(DownloadState.notDownloaded());
        }
      case TransferStatus.failed:
        unawaited(_fail(event));
    }
  }

  Future<void> _fail(TransferEvent event) async {
    await _engine.cancel(modelId);

    // Links last two hours. One that ran out (a long pause, a slow line) is
    // replaced without bothering the user; the download starts over, because
    // the transfer plugin cannot continue a partial file from a new address.
    if (event.httpStatus == 403 && !_renewedLink) {
      _renewedLink = true;
      await _begin();
      return;
    }

    await _failWith(switch (event.httpStatus) {
      403 => 'The download link expired. Please start the download again.',
      404 =>
        'This model is no longer available. It may have been removed or '
            'unassigned.',
      _ =>
        'The download did not finish. Check your connection and try '
            'again.',
    });
  }

  /// Check the finished file against the server's checksum before trusting
  /// it, then move it into the library.
  Future<void> _verify() async {
    if (_verifying) return;
    _verifying = true;

    state = const AsyncData(DownloadState.verifying());

    try {
      final file = await _engine.temporaryFile(modelId);
      final expected = _expectedChecksum;

      if (!file.existsSync() || expected == null) {
        throw const FormatException('nothing to verify');
      }

      final actual = await ref.read(fileHasherProvider)(file.path);

      if (actual != expected) {
        await _engine.cancel(modelId);
        await _failWith(
          'The downloaded file was damaged in transit. Please download '
          'it again.',
        );
        return;
      }

      final stored = await _library.adopt(
        modelId: modelId,
        file: file,
        checksumSha256: actual,
      );

      await _engine.cancel(modelId);
      state = AsyncData(await _downloaded(stored));
    } on Object {
      await _engine.cancel(modelId);
      await _failWith(
        'The downloaded file could not be saved. Please download it '
        'again.',
      );
    } finally {
      _verifying = false;
    }
  }
}

final AsyncNotifierProviderFamily<DownloadController, DownloadState, int>
downloadControllerProvider = AsyncNotifierProvider.family(
  DownloadController.new,
);

/// Total size of everything downloaded, for Settings.
final FutureProvider<int> downloadedBytesProvider =
    FutureProvider.autoDispose<int>(
      (ref) => ref.watch(modelLibraryProvider).totalBytes(),
    );
