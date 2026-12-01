import 'dart:typed_data';

import 'package:pnehomesar/features/viewer/domain/walk_world.dart';

/// Builds a walk map from rectangles, in metres.
class WorldBuilder {
  final _positions = <double>[];
  final _indices = <int>[];

  void _quad(List<List<double>> corners) {
    final base = _positions.length ~/ 3;
    corners.forEach(_positions.addAll);
    _indices.addAll([base, base + 1, base + 2, base, base + 2, base + 3]);
  }

  /// A level rectangle at height [y].
  void floor(double x0, double z0, double x1, double z1, double y) => _quad([
    [x0, y, z0],
    [x1, y, z0],
    [x1, y, z1],
    [x0, y, z1],
  ]);

  /// An upright rectangle from ([x0], [z0]) to ([x1], [z1]), between
  /// heights [y0] and [y1].
  void wall(double x0, double z0, double x1, double z1, double y0, double y1) =>
      _quad([
        [x0, y0, z0],
        [x1, y0, z1],
        [x1, y1, z1],
        [x0, y1, z0],
      ]);

  WalkWorld build() => WalkWorld.fromTriangles(
    Float32List.fromList(_positions),
    Uint32List.fromList(_indices),
  );

  /// The same triangles in the server's file format.
  Uint8List bytes() {
    final vertices = _positions.length ~/ 3;
    final triangles = _indices.length ~/ 3;
    final data = ByteData(40 + vertices * 12 + triangles * 12);

    for (final (i, unit) in 'PNEC'.codeUnits.indexed) {
      data.setUint8(i, unit);
    }
    data
      ..setUint32(4, 1, Endian.little)
      ..setUint32(8, vertices, Endian.little)
      ..setUint32(12, triangles, Endian.little);
    for (final (i, value) in _positions.indexed) {
      data.setFloat32(40 + i * 4, value, Endian.little);
    }
    for (final (i, value) in _indices.indexed) {
      data.setUint32(40 + vertices * 12 + i * 4, value, Endian.little);
    }

    return data.buffer.asUint8List();
  }
}
