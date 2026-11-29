import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:vector_math/vector_math_64.dart';

/// What a GLB says about itself, read from its JSON chunk only. The binary
/// payload (geometry, textures) is never loaded, so this is cheap even for
/// a multi-gigabyte file.
class GlbInfo {
  const GlbInfo({
    required this.min,
    required this.max,
    required this.triangles,
    required this.textures,
    required this.meshes,
  });

  /// Corners of the model's bounding box in metres (glTF's unit), with
  /// every node transform applied.
  final Vector3 min;
  final Vector3 max;
  final int triangles;
  final int textures;
  final int meshes;

  Vector3 get size => max - min;

  Vector3 get center => (min + max) * 0.5;

  /// Longest side of the footprint: what has to fit on a table.
  double get footprint => size.x > size.z ? size.x : size.z;

  bool get hasBounds => min.x <= max.x && min.y <= max.y && min.z <= max.z;
}

typedef GlbInspector = Future<GlbInfo> Function(String path);

/// Parses on a background isolate: the JSON chunk of a large scene can be
/// several megabytes.
Future<GlbInfo> inspectGlb(String path) =>
    Isolate.run(() => readGlbInfo(File(path)));

final glbInspectorProvider = Provider<GlbInspector>((ref) => inspectGlb);

/// Cached per file path for the lifetime of the app.
final FutureProviderFamily<GlbInfo, String> glbInfoProvider =
    FutureProvider.family<GlbInfo, String>(
      (ref, path) => ref.watch(glbInspectorProvider)(path),
    );

GlbInfo readGlbInfo(File file) {
  final handle = file.openSync();

  try {
    final header = ByteData.sublistView(handle.readSync(20));

    if (header.lengthInBytes < 20 ||
        header.getUint32(0, Endian.little) != 0x46546C67 || // "glTF"
        header.getUint32(16, Endian.little) != 0x4E4F534A) {
      // "JSON"
      throw const FormatException('Not a binary glTF file.');
    }

    final jsonLength = header.getUint32(12, Endian.little);
    final json = jsonDecode(
      utf8.decode(handle.readSync(jsonLength)),
    ) as Map<String, dynamic>;

    return _GlbReader(json).read();
  } finally {
    handle.closeSync();
  }
}

class _GlbReader {
  _GlbReader(this.json);

  final Map<String, dynamic> json;

  late final List<dynamic> _nodes = json['nodes'] as List<dynamic>? ?? const [];
  late final List<dynamic> _meshes =
      json['meshes'] as List<dynamic>? ?? const [];
  late final List<dynamic> _accessors =
      json['accessors'] as List<dynamic>? ?? const [];

  final _min = Vector3.all(double.infinity);
  final _max = Vector3.all(double.negativeInfinity);
  int _triangles = 0;

  GlbInfo read() {
    final scenes = json['scenes'] as List<dynamic>? ?? const [];

    if (scenes.isNotEmpty) {
      final index = (json['scene'] as int?) ?? 0;
      final scene =
          scenes[index.clamp(0, scenes.length - 1)] as Map<String, dynamic>;

      for (final root in scene['nodes'] as List<dynamic>? ?? const []) {
        _visit(root as int, Matrix4.identity(), 0);
      }
    }

    return GlbInfo(
      min: _min,
      max: _max,
      triangles: _triangles,
      textures: (json['textures'] as List<dynamic>? ?? const []).length,
      meshes: _meshes.length,
    );
  }

  void _visit(int index, Matrix4 parent, int depth) {
    // A malformed file could contain a cycle; real scenes are never this deep.
    if (depth > 64 || index < 0 || index >= _nodes.length) return;

    final node = _nodes[index] as Map<String, dynamic>;
    final world = parent.multiplied(_localTransform(node));
    final mesh = node['mesh'] as int?;

    if (mesh != null && mesh >= 0 && mesh < _meshes.length) {
      _addMesh(_meshes[mesh] as Map<String, dynamic>, world);
    }

    for (final child in node['children'] as List<dynamic>? ?? const []) {
      _visit(child as int, world, depth + 1);
    }
  }

  Matrix4 _localTransform(Map<String, dynamic> node) {
    final matrix = node['matrix'] as List<dynamic>?;

    if (matrix != null && matrix.length == 16) {
      return Matrix4.fromList([for (final v in matrix) (v as num).toDouble()]);
    }

    List<double>? numbers(String key, int length) {
      final raw = node[key] as List<dynamic>?;

      return raw == null || raw.length != length
          ? null
          : [for (final v in raw) (v as num).toDouble()];
    }

    final t = numbers('translation', 3);
    final r = numbers('rotation', 4);
    final s = numbers('scale', 3);

    return Matrix4.compose(
      t == null ? Vector3.zero() : Vector3(t[0], t[1], t[2]),
      r == null ? Quaternion.identity() : Quaternion(r[0], r[1], r[2], r[3]),
      s == null ? Vector3.all(1) : Vector3(s[0], s[1], s[2]),
    );
  }

  void _addMesh(Map<String, dynamic> mesh, Matrix4 world) {
    for (final raw in mesh['primitives'] as List<dynamic>? ?? const []) {
      final primitive = raw as Map<String, dynamic>;
      final attributes = primitive['attributes'] as Map<String, dynamic>?;
      final positionIndex = attributes?['POSITION'] as int?;

      if (positionIndex == null || positionIndex >= _accessors.length) continue;

      final position = _accessors[positionIndex] as Map<String, dynamic>;
      final indices = primitive['indices'] as int?;
      final count = indices != null && indices < _accessors.length
          ? (_accessors[indices] as Map<String, dynamic>)['count'] as int
          : position['count'] as int;

      // Mode 4 (triangles) is the default and what exporters produce.
      if (((primitive['mode'] as int?) ?? 4) == 4) _triangles += count ~/ 3;

      final lo = position['min'] as List<dynamic>?;
      final hi = position['max'] as List<dynamic>?;

      if (lo == null || hi == null || lo.length < 3 || hi.length < 3) continue;

      // Transform all eight corners of the local box: a rotated box is not
      // described by its two transformed extremes.
      for (var corner = 0; corner < 8; corner++) {
        final point = world.transformed3(
          Vector3(
            (((corner & 1) == 0 ? lo[0] : hi[0]) as num).toDouble(),
            (((corner & 2) == 0 ? lo[1] : hi[1]) as num).toDouble(),
            (((corner & 4) == 0 ? lo[2] : hi[2]) as num).toDouble(),
          ),
        );

        Vector3.min(_min, point, _min);
        Vector3.max(_max, point, _max);
      }
    }
  }
}
