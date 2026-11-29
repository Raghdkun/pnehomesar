import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/models/data/downloads/model_library.dart';

void main() {
  late Directory base;
  late ModelLibrary library;

  File incoming(String name, String content) =>
      File('${base.path}/$name')..writeAsStringSync(content);

  setUp(() {
    base = Directory.systemTemp.createTempSync('model_library_test');
    library = ModelLibrary(baseDirectory: () async => base);
  });

  tearDown(() => base.deleteSync(recursive: true));

  test('adopts a file and finds it again', () async {
    final entry = await library.adopt(
      modelId: 7,
      file: incoming('a.part', 'glTF-bytes'),
      checksumSha256: 'a' * 64,
    );

    expect(entry.size, 10);
    expect(File(await library.pathOf(entry)).readAsStringSync(), 'glTF-bytes');
    expect(File('${base.path}/a.part').existsSync(), isFalse);
    expect((await library.find(7))?.checksumSha256, 'a' * 64);
    expect(await library.find(8), isNull);
  });

  test('survives an app restart', () async {
    await library.adopt(
      modelId: 7,
      file: incoming('a.part', 'bytes'),
      checksumSha256: 'a' * 64,
    );

    final reopened = ModelLibrary(baseDirectory: () async => base);

    expect((await reopened.find(7))?.size, 5);
    expect(await reopened.totalBytes(), 5);
  });

  test('stores file names, not absolute paths', () async {
    final entry = await library.adopt(
      modelId: 7,
      file: incoming('a.part', 'bytes'),
      checksumSha256: 'a' * 64,
    );

    expect(entry.fileName, isNot(contains('/')));
    expect(
      File('${base.path}/models/index.json').readAsStringSync(),
      isNot(contains(base.path)),
    );
  });

  test('a new version replaces the old file', () async {
    final old = await library.adopt(
      modelId: 7,
      file: incoming('a.part', 'old'),
      checksumSha256: 'a' * 64,
    );
    final oldPath = await library.pathOf(old);

    final fresh = await library.adopt(
      modelId: 7,
      file: incoming('b.part', 'newer'),
      checksumSha256: 'b' * 64,
    );

    expect(File(oldPath).existsSync(), isFalse);
    expect(File(await library.pathOf(fresh)).readAsStringSync(), 'newer');
    expect(await library.all(), hasLength(1));
  });

  test('forgets an entry whose file has gone missing', () async {
    final entry = await library.adopt(
      modelId: 7,
      file: incoming('a.part', 'bytes'),
      checksumSha256: 'a' * 64,
    );
    File(await library.pathOf(entry)).deleteSync();

    expect(await library.find(7), isNull);
    expect(await library.all(), isEmpty);
  });

  test('deletes one model and leaves the others', () async {
    await library.adopt(
      modelId: 1,
      file: incoming('a.part', 'one'),
      checksumSha256: 'a' * 64,
    );
    final kept = await library.adopt(
      modelId: 2,
      file: incoming('b.part', 'two'),
      checksumSha256: 'b' * 64,
    );

    await library.delete(1);

    expect(await library.find(1), isNull);
    expect(File(await library.pathOf(kept)).existsSync(), isTrue);
  });

  test('deleteAll removes every file', () async {
    await library.adopt(
      modelId: 1,
      file: incoming('a.part', 'one'),
      checksumSha256: 'a' * 64,
    );

    await library.deleteAll();

    expect(await library.all(), isEmpty);
    expect(await library.totalBytes(), 0);
    final directory = Directory('${base.path}/models');
    expect(
      directory.existsSync()
          ? directory.listSync().whereType<File>()
          : <File>[],
      isEmpty,
    );
  });

  test('retainOnly drops models the user no longer has', () async {
    for (final id in [1, 2, 3]) {
      await library.adopt(
        modelId: id,
        file: incoming('$id.part', 'x'),
        checksumSha256: '$id' * 64,
      );
    }

    final removed = await library.retainOnly({2});

    expect(removed, unorderedEquals([1, 3]));
    expect((await library.all()).map((e) => e.modelId), [2]);
  });

  test('a damaged index reads as empty instead of crashing', () async {
    Directory('${base.path}/models').createSync();
    File('${base.path}/models/index.json').writeAsStringSync('{broken');

    expect(await library.all(), isEmpty);
  });
}
