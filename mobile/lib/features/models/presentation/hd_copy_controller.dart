import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show AsyncNotifierProviderFamily;
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/core/networking/api_client.dart';
import 'package:pnehomesar/features/models/data/downloads/checksum.dart';
import 'package:pnehomesar/features/models/data/downloads/device_conditions.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';

/// The sharper "HD" copy of one model on this device. It is an extra for
/// the 3D view: the standard copy stays, because AR can only read that one.
sealed class HdCopyState {
  const HdCopyState();
}

final class HdAbsent extends HdCopyState {
  const HdAbsent({this.message});

  /// Why the last attempt did not work, if one was made.
  final String? message;
}

final class HdDownloading extends HdCopyState {
  const HdDownloading(this.progress);

  /// 0.0 to 1.0.
  final double progress;
}

final class HdReady extends HdCopyState {
  const HdReady({required this.path, required this.checksumStart});

  final String path;

  /// First 16 characters of the stored copy's checksum, to tell whether
  /// the server now has a newer one.
  final String checksumStart;

  bool isCurrentFor(HomeModel model) =>
      model.hd == null || model.hd!.checksumSha256.startsWith(checksumStart);
}

/// Fetches a signed URL into a file, reporting progress. Replaced in tests.
typedef HdFetcher = Future<void> Function(
  String url,
  String savePath, {
  required void Function(double progress) onProgress,
  required CancelToken cancel,
});

final hdFetcherProvider = Provider<HdFetcher>((ref) {
  final dio = ref.watch(dioProvider);

  return (url, savePath, {required onProgress, required cancel}) =>
      dio.download(
        url,
        savePath,
        cancelToken: cancel,
        options: Options(receiveTimeout: const Duration(minutes: 30)),
        onReceiveProgress: (received, total) {
          if (total > 0) onProgress(received / total);
        },
      );
});

class HdCopyController extends AsyncNotifier<HdCopyState> {
  HdCopyController(this.modelId);

  final int modelId;
  CancelToken? _cancel;

  ModelLibrary get _library => ref.read(modelLibraryProvider);

  @override
  Future<HdCopyState> build() async {
    // The HD copy goes when the standard download goes (removed by the
    // user, taken away by an admin, or cleared on sign-out). Listening,
    // not watching: a refresh of that state must not restart this one.
    ref
      ..listen(downloadControllerProvider(modelId), (previous, next) {
        if (previous?.value is Downloaded &&
            next.hasValue &&
            next.value is! Downloaded &&
            next.value is! PreparingDownload &&
            next.value is! Downloading &&
            next.value is! VerifyingDownload) {
          _cancel?.cancel();
          state = const AsyncData(HdAbsent());
        }
      })
      ..onDispose(() => _cancel?.cancel());

    return await _stored();
  }

  Future<HdCopyState> _stored({String? message}) async {
    final files = await _library.hdFiles(modelId);

    if (files.isEmpty) return HdAbsent(message: message);

    final name = files.first.uri.pathSegments.last;

    return HdReady(
      path: files.first.path,
      checksumStart: name.substring(
        ModelLibrary.hdPrefix(modelId).length,
        name.length - '.glb'.length,
      ),
    );
  }

  /// Download (or update) the HD copy. Runs while the app is open; if it is
  /// interrupted it starts again from the beginning next time.
  Future<void> start() async {
    if (state.value is HdDownloading) return;

    state = const AsyncData(HdDownloading(0));

    final cancel = _cancel = CancelToken();
    File? partial;

    try {
      final link = await ref
          .read(modelsRepositoryProvider)
          .downloadLink(modelId, hd: true);
      final free = await ref.read(deviceConditionsProvider).freeBytes();

      if (free != null && free < link.size + kStorageHeadroomBytes) {
        state = AsyncData(
          await _stored(
            message:
                'There is not enough free storage on this device for the HD '
                'version.',
          ),
        );
        return;
      }

      final target = await _library.hdPathFor(modelId, link.checksumSha256);
      partial = File('$target.part');

      await ref.read(hdFetcherProvider)(
        link.url,
        partial.path,
        cancel: cancel,
        onProgress: (progress) {
          if (!cancel.isCancelled) {
            state = AsyncData(HdDownloading(progress.clamp(0, 1).toDouble()));
          }
        },
      );

      final actual = await ref.read(fileHasherProvider)(partial.path);

      if (actual != link.checksumSha256) {
        throw const FormatException('checksum');
      }

      // Out with any older HD copy, in with this one.
      await _library.deleteHd(modelId);
      await partial.rename(target);

      state = AsyncData(await _stored());
    } on Object catch (error) {
      if (partial != null && partial.existsSync()) await partial.delete();

      final cancelled =
          cancel.isCancelled ||
          (error is DioException && error.type == DioExceptionType.cancel);

      state = AsyncData(
        await _stored(
          message: cancelled
              ? null
              : switch (error) {
                  AppFailure(:final message) => message,
                  FormatException() =>
                    'The HD version was damaged in transit. Please try '
                        'again.',
                  _ =>
                    'The HD version did not finish downloading. Check your '
                        'connection and try again.',
                },
        ),
      );
    } finally {
      if (identical(_cancel, cancel)) _cancel = null;
    }
  }

  void cancel() => _cancel?.cancel();

  Future<void> remove() async {
    cancel();
    await _library.deleteHd(modelId);
    state = const AsyncData(HdAbsent());
  }
}

final AsyncNotifierProviderFamily<HdCopyController, HdCopyState, int>
hdCopyControllerProvider = AsyncNotifierProvider.family(HdCopyController.new);

/// Total memory of this device in bytes, or null when it cannot be read.
final deviceMemoryProvider = FutureProvider<int?>((ref) async {
  try {
    return await const MethodChannel('pnehomesar/ar')
        .invokeMethod<int>('deviceMemoryBytes');
  } on Object {
    return null;
  }
});

/// Below this much memory the HD copy is not offered: the 3D view already
/// needs over a gigabyte for a large home.
const int kHdMinDeviceMemoryBytes = 5 * 1024 * 1024 * 1024 + 512 * 1024 * 1024;

/// Whether to offer the HD copy of [model] on this device.
bool offersHd(HomeModel model, int? deviceMemoryBytes) =>
    model.hd != null &&
    (deviceMemoryBytes == null || deviceMemoryBytes >= kHdMinDeviceMemoryBytes);
