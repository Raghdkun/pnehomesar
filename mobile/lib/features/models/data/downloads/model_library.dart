import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pnehomesar/features/models/domain/model_download.dart';

/// The GLB files kept on this device, with a small JSON index beside them.
///
/// Files live in the app's private support directory: not visible to other
/// apps, not in the user's Files or gallery, and removed with the app.
class ModelLibrary {
  ModelLibrary({Future<Directory> Function()? baseDirectory})
    : _baseDirectory = baseDirectory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _baseDirectory;

  static const _folder = 'models';
  static const _indexName = 'index.json';

  Map<int, DownloadedModel>? _index;

  Future<Directory> directory() async {
    final directory = Directory('${(await _baseDirectory()).path}/$_folder');
    await directory.create(recursive: true);

    return directory;
  }

  Future<Map<int, DownloadedModel>> _load() async {
    final cached = _index;
    if (cached != null) return cached;

    final index = <int, DownloadedModel>{};

    try {
      final file = File('${(await directory()).path}/$_indexName');

      if (file.existsSync()) {
        final decoded = jsonDecode(await file.readAsString()) as List<dynamic>;

        for (final item in decoded) {
          final entry = DownloadedModel.fromJson(item as Map<String, dynamic>);
          index[entry.modelId] = entry;
        }
      }
    } on Object {
      // An unreadable index means the files cannot be trusted either.
      // Start clean; models can be downloaded again.
      index.clear();
    }

    return _index = index;
  }

  Future<void> _persist() async {
    final file = File('${(await directory()).path}/$_indexName');

    await file.writeAsString(jsonEncode(_index!.values.toList()), flush: true);
  }

  /// Absolute path of a stored model, valid for this app launch.
  Future<String> pathOf(DownloadedModel entry) async =>
      '${(await directory()).path}/${entry.fileName}';

  /// The stored copy of a model, or null. An index entry whose file has
  /// gone missing is dropped rather than reported as downloaded.
  Future<DownloadedModel?> find(int modelId) async {
    final index = await _load();
    final entry = index[modelId];

    if (entry == null) return null;

    if (!File(await pathOf(entry)).existsSync()) {
      index.remove(modelId);
      await _persist();

      return null;
    }

    return entry;
  }

  Future<List<DownloadedModel>> all() async => (await _load()).values.toList();

  Future<int> totalBytes() async =>
      (await all()).fold<int>(0, (sum, entry) => sum + entry.size);

  /// Move a fully downloaded and verified file into the library, replacing
  /// any earlier version of the same model.
  Future<DownloadedModel> adopt({
    required int modelId,
    required File file,
    required String checksumSha256,
  }) async {
    final index = await _load();
    final previous = index[modelId];
    final fileName = '${modelId}_${checksumSha256.substring(0, 16)}.glb';
    final target = File('${(await directory()).path}/$fileName');

    if (target.existsSync()) await target.delete();
    await file.rename(target.path);

    final entry = DownloadedModel(
      modelId: modelId,
      fileName: fileName,
      checksumSha256: checksumSha256,
      size: await target.length(),
      downloadedAt: DateTime.now(),
    );

    index[modelId] = entry;
    await _persist();

    if (previous != null && previous.fileName != fileName) {
      await _deleteFile(previous);
    }

    return entry;
  }

  Future<void> delete(int modelId) async {
    final index = await _load();
    final entry = index.remove(modelId);

    if (entry == null) return;

    await _deleteFile(entry);
    await _persist();
  }

  /// Remove everything: on sign-out and from Settings.
  Future<void> deleteAll() async {
    final directory = await this.directory();

    if (directory.existsSync()) await directory.delete(recursive: true);
    _index = {};
  }

  /// Drop models the user can no longer access. Returns the removed IDs.
  Future<List<int>> retainOnly(Set<int> modelIds) async {
    final index = await _load();
    final removed = index.keys.where((id) => !modelIds.contains(id)).toList();

    for (final id in removed) {
      await _deleteFile(index.remove(id)!);
    }

    if (removed.isNotEmpty) await _persist();

    return removed;
  }

  Future<void> _deleteFile(DownloadedModel entry) async {
    final file = File(await pathOf(entry));

    if (file.existsSync()) await file.delete();

    // Its walk map goes with it.
    final map = File(await walkMapPathOf(entry));
    if (map.existsSync()) await map.delete();
  }

  /// Where a stored model's walk map is kept: beside the model, under the
  /// same name, so each version of a model has its own.
  Future<String> walkMapPathOf(DownloadedModel entry) async {
    final path = await pathOf(entry);

    return '${path.substring(0, path.length - '.glb'.length)}.pnec';
  }
}

final modelLibraryProvider = Provider<ModelLibrary>((ref) => ModelLibrary());
