import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/features/models/data/downloads/background_transfer_engine.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';

/// Removes everything a signed-in user left on the device: downloaded
/// models, unfinished transfers and the saved model list. Runs whenever a
/// session ends, so the next person to sign in starts with nothing.
class LocalDataCleaner {
  const LocalDataCleaner(this._ref);

  final Ref _ref;

  Future<void> clearDownloads() async {
    await _ref.read(transferEngineProvider).cancelAll();
    await _ref.read(modelLibraryProvider).deleteAll();
  }

  Future<void> clearEverything() async {
    await clearDownloads();
    await _ref.read(modelsRepositoryProvider).clearCache();
  }
}

final localDataCleanerProvider = Provider<LocalDataCleaner>(
  LocalDataCleaner.new,
);
