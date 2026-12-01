import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/networking/api_client.dart';
import 'package:pnehomesar/core/networking/failure_mapper.dart';
import 'package:pnehomesar/features/models/data/models_api.dart';
import 'package:pnehomesar/features/models/data/models_cache.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';
import 'package:pnehomesar/features/models/domain/models_repository.dart';

class ModelsRepositoryImpl implements ModelsRepository {
  ModelsRepositoryImpl({required this._api, required this._cache});

  final ModelsApi _api;
  final ModelsCache _cache;

  /// Pages fetched so far in this run, so the offline copy holds everything
  /// the user has scrolled through, not just the first page.
  final Map<int, List<HomeModel>> _pages = {};

  @override
  Future<ModelsPage> fetchPage(int page) async {
    try {
      final result = await _api.list(page: page);

      if (page == 1) _pages.clear();
      _pages[page] = result.items;

      final pageNumbers = _pages.keys.toList()..sort();
      await _cache.write([for (final n in pageNumbers) ..._pages[n]!]);

      return result;
    } on Object catch (error) {
      throw toFailure(error);
    }
  }

  @override
  Future<HomeModel> fetchOne(int id) async {
    try {
      return await _api.show(id);
    } on Object catch (error) {
      throw toFailure(error);
    }
  }

  @override
  Future<DownloadLink> downloadLink(int id, {bool hd = false}) async {
    try {
      return await _api.downloadLink(id, hd: hd);
    } on Object catch (error) {
      throw toFailure(error);
    }
  }

  @override
  Future<List<HomeModel>> cached() => _cache.read();

  @override
  Future<void> clearCache() {
    _pages.clear();
    return _cache.clear();
  }
}

final modelsCacheProvider = Provider<ModelsCache>((ref) => ModelsCache());

final modelsRepositoryProvider = Provider<ModelsRepository>(
  (ref) => ModelsRepositoryImpl(
    api: ModelsApi(ref.watch(dioProvider)),
    cache: ref.watch(modelsCacheProvider),
  ),
);
