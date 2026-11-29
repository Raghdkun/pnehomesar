import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/models/data/downloads/checksum.dart';

void main() {
  test('hashes a file the same way the server does', () async {
    final directory = Directory.systemTemp.createTempSync('checksum_test');
    addTearDown(() => directory.deleteSync(recursive: true));

    // Larger than one read buffer, so the streaming path is exercised.
    final bytes = Uint8List.fromList(
      List.generate(300 * 1024, (index) => index % 251),
    );
    final file = File('${directory.path}/model.glb')..writeAsBytesSync(bytes);

    expect(await sha256OfFile(file.path), sha256.convert(bytes).toString());
  });

  test('matches a known SHA-256', () async {
    final directory = Directory.systemTemp.createTempSync('checksum_test');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/abc')..writeAsStringSync('abc');

    expect(
      await sha256OfFile(file.path),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });
}
