import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// SHA-256 of a file as lowercase hex.
typedef FileHasher = Future<String> Function(String path);

/// Hashes on a background isolate, reading the file as a stream: a 2 GB
/// model neither freezes the UI nor has to fit in memory.
Future<String> sha256OfFile(String path) => Isolate.run(() async {
  final digest = await sha256.bind(File(path).openRead()).first;

  return digest.toString();
});

final fileHasherProvider = Provider<FileHasher>((ref) => sha256OfFile);
