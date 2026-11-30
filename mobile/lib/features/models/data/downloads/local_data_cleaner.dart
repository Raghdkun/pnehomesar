import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/features/models/data/downloads/background_transfer_engine.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/models/presentation/download_controller.dart';

/// Removes everything a signed-in user left on the device: downloaded
/// models, unfinished transfers and the saved model list. Runs whenever a
/// session ends, so the next person to sign in starts with nothing.
class LocalDataCleaner {
  const LocalDataCleaner(this._ref);

  final Ref _ref;

  /// Each step runs even if an earlier one fails: a transfer plugin error
  /// must not leave the previous user's files on the device.
  Future<void> _each(List<Future<void> Function()> steps) async {
    for (final step in steps) {
      try {
        await step();
      } on Object {
        // Keep going; the remaining steps matter more than this error.
      }
    }
  }

  Future<void> clearDownloads() async {
    await _each([
      () => _ref.read(transferEngineProvider).cancelAll(),
      () => _ref.read(modelLibraryProvider).deleteAll(),
    ]);

    // Screens must not keep showing "Downloaded" for files that are gone.
    _ref.invalidate(downloadControllerProvider);
  }

  Future<void> clearEverything() async {
    await clearDownloads();
    await _each([() => _ref.read(modelsRepositoryProvider).clearCache()]);
  }
}

final localDataCleanerProvider = Provider<LocalDataCleaner>(
  LocalDataCleaner.new,
);
