import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:pnehomesar/core/networking/api_client.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';
import 'package:pnehomesar/features/models/data/models_repository_impl.dart';
import 'package:pnehomesar/features/viewer/domain/walk_world.dart';

/// The walls and floors of a downloaded model, for the walk-through.
///
/// The map is fetched once and kept beside the model file, so it works
/// offline afterwards. It is always optional: any failure here (no map on
/// the server yet, no connection the first time, a damaged file) gives
/// null, and walking falls back to passing through things.
final FutureProviderFamily<WalkWorld?, int> walkWorldProvider = FutureProvider
    .autoDispose
    .family<WalkWorld?, int>((ref, modelId) async {
      try {
        final library = ref.watch(modelLibraryProvider);
        final stored = await library.find(modelId);
        if (stored == null) return null;

        final file = File(await library.walkMapPathOf(stored));

        if (!file.existsSync()) {
          final model = await ref
              .read(modelsRepositoryProvider)
              .fetchOne(modelId);

          // Only a map made for the very file on this device will line up
          // with what is drawn.
          if (model.walkMap == null ||
              model.checksumSha256 != stored.checksumSha256) {
            return null;
          }

          final partial = File('${file.path}.part');
          await ref
              .read(dioProvider)
              .download(
                '/models/$modelId/walk-map',
                partial.path,
                options: Options(receiveTimeout: const Duration(minutes: 2)),
              );
          await partial.rename(file.path);
        }

        final path = file.path;

        try {
          // Sorting the triangles takes a moment: off the UI thread.
          return await Isolate.run(
            () => WalkWorld.parse(File(path).readAsBytesSync()),
          );
        } on FormatException {
          // Damaged on disk: fetch it afresh next time.
          await file.delete();

          return null;
        }
      } on Object {
        return null;
      }
    });
