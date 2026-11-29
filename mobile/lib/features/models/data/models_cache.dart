import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:pnehomesar/features/models/domain/home_model.dart';

/// The last model list seen online, kept as a small JSON file so the app
/// can still show (and open downloaded) models with no connection.
class ModelsCache {
  ModelsCache({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  Future<File> _file() async =>
      File('${(await _directory()).path}/models_list.json');

  Future<List<HomeModel>> read() async {
    try {
      final file = await _file();
      if (!file.existsSync()) return const [];

      final decoded = jsonDecode(await file.readAsString()) as List<dynamic>;

      return [
        for (final item in decoded)
          HomeModel.fromJson(item as Map<String, dynamic>),
      ];
    } on Object {
      // A damaged cache is only a cache: behave as if it were empty.
      return const [];
    }
  }

  Future<void> write(List<HomeModel> models) async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(models), flush: true);
    } on Object {
      // Failing to cache must never break the list itself.
    }
  }

  Future<void> clear() async {
    try {
      final file = await _file();
      if (file.existsSync()) await file.delete();
    } on Object {
      // Nothing useful to do.
    }
  }
}
