import 'dart:math' as math;
import 'dart:typed_data';

/// A model's walls, floors and stairs as plain triangles (the server's
/// "walk map"), with the two questions walking needs answered quickly:
/// what is under my feet, and what is in my way.
///
/// Everything here is in metres and in the model's own axes (Y up).
class WalkWorld {
  WalkWorld._(
    this._positions,
    this._indices,
    this._minX,
    this._minZ,
    this._maxX,
    this._maxZ,
    this._columns,
    this._rows,
    this._cellStart,
    this._cellTriangles,
  );

  /// Reads the server's format (see backend/resources/node/collision.mjs).
  /// Throws [FormatException] for anything else.
  factory WalkWorld.parse(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);

    if (bytes.length < 40 ||
        String.fromCharCodes(bytes.sublist(0, 4)) != 'PNEC' ||
        data.getUint32(4, Endian.little) != 1) {
      throw const FormatException('Not a walk map.');
    }

    final vertices = data.getUint32(8, Endian.little);
    final triangles = data.getUint32(12, Endian.little);
    const header = 40;
    final expected = header + vertices * 12 + triangles * 12;

    if (triangles == 0 || bytes.length < expected) {
      throw const FormatException('The walk map is incomplete.');
    }

    final positions = Float32List(vertices * 3);
    for (var i = 0; i < positions.length; i++) {
      positions[i] = data.getFloat32(header + i * 4, Endian.little);
    }

    final indices = Uint32List(triangles * 3);
    final indexStart = header + vertices * 12;
    for (var i = 0; i < indices.length; i++) {
      final index = data.getUint32(indexStart + i * 4, Endian.little);
      if (index >= vertices) {
        throw const FormatException('The walk map is damaged.');
      }
      indices[i] = index;
    }

    return WalkWorld.fromTriangles(positions, indices);
  }

  /// Sorts the triangles into a grid of one-metre squares seen from above,
  /// so a question about one spot looks at a handful of triangles, not all.
  factory WalkWorld.fromTriangles(Float32List positions, Uint32List indices) {
    var minX = double.infinity;
    var minZ = double.infinity;
    var maxX = double.negativeInfinity;
    var maxZ = double.negativeInfinity;

    for (var i = 0; i < positions.length; i += 3) {
      minX = math.min(minX, positions[i]);
      maxX = math.max(maxX, positions[i]);
      minZ = math.min(minZ, positions[i + 2]);
      maxZ = math.max(maxZ, positions[i + 2]);
    }

    final columns = math.max(1, ((maxX - minX) / _cell).floor() + 1);
    final rows = math.max(1, ((maxZ - minZ) / _cell).floor() + 1);
    final triangles = indices.length ~/ 3;
    final counts = Int32List(columns * rows + 1);

    // Two passes: count what goes in each square, then fill.
    void eachSquare(int triangle, void Function(int square) visit) {
      final a = indices[triangle * 3] * 3;
      final b = indices[triangle * 3 + 1] * 3;
      final c = indices[triangle * 3 + 2] * 3;
      final x0 = math.min(positions[a], math.min(positions[b], positions[c]));
      final x1 = math.max(positions[a], math.max(positions[b], positions[c]));
      final z0 = math.min(
        positions[a + 2],
        math.min(positions[b + 2], positions[c + 2]),
      );
      final z1 = math.max(
        positions[a + 2],
        math.max(positions[b + 2], positions[c + 2]),
      );
      final c0 = ((x0 - minX) / _cell).floor().clamp(0, columns - 1);
      final c1 = ((x1 - minX) / _cell).floor().clamp(0, columns - 1);
      final r0 = ((z0 - minZ) / _cell).floor().clamp(0, rows - 1);
      final r1 = ((z1 - minZ) / _cell).floor().clamp(0, rows - 1);

      for (var row = r0; row <= r1; row++) {
        for (var column = c0; column <= c1; column++) {
          visit(row * columns + column);
        }
      }
    }

    for (var t = 0; t < triangles; t++) {
      eachSquare(t, (square) => counts[square + 1]++);
    }
    for (var i = 1; i < counts.length; i++) {
      counts[i] += counts[i - 1];
    }

    final filled = Int32List(columns * rows);
    final members = Int32List(counts.last);
    for (var t = 0; t < triangles; t++) {
      eachSquare(t, (square) {
        members[counts[square] + filled[square]++] = t;
      });
    }

    return WalkWorld._(
      positions,
      indices,
      minX,
      minZ,
      maxX,
      maxZ,
      columns,
      rows,
      counts,
      members,
    );
  }

  static const double _cell = 1;

  final Float32List _positions;
  final Uint32List _indices;
  final double _minX;
  final double _minZ;
  final double _maxX;
  final double _maxZ;
  final int _columns;
  final int _rows;
  final Int32List _cellStart;
  final Int32List _cellTriangles;

  int get triangleCount => _indices.length ~/ 3;

  int? _square(double x, double z) {
    final column = ((x - _minX) / _cell).floor();
    final row = ((z - _minZ) / _cell).floor();

    if (column < 0 || row < 0 || column >= _columns || row >= _rows) {
      return null;
    }

    return row * _columns + column;
  }

  /// Every surface height at ([x], [z]), lowest first.
  List<double> surfacesAt(double x, double z) {
    final heights = <double>[];
    var from = double.infinity;

    // Walk down through the surfaces one at a time.
    for (var i = 0; i < 64; i++) {
      final next = floorBelow(x, z, from);
      if (next == null) break;

      heights.add(next);
      from = next - 0.01;
    }

    return heights.reversed.toList();
  }

  /// The surfaces at ([x], [z]) a person could stand on: those with head
  /// room above them. A slab's underside, a table under a ceiling lamp
  /// and the top of a wardrobe are not among them.
  List<double> floorsAt(double x, double z, {double headRoom = 1.9}) {
    final surfaces = surfacesAt(x, z);

    return [
      for (final (i, height) in surfaces.indexed)
        if (i == surfaces.length - 1 || surfaces[i + 1] - height >= headRoom)
          height,
    ];
  }

  /// Height of the ground outdoors: the typical top surface around the
  /// edge of the map, where there is no building. Null for an empty map.
  late final double? outdoorGround = () {
    final tops = <double>[];

    for (var i = 0; i < 24; i++) {
      final angle = i * math.pi / 12;
      // A ring just inside the edge of the plot.
      final x = (_minX + _maxX) / 2 + math.cos(angle) * (_maxX - _minX) * 0.46;
      final z = (_minZ + _maxZ) / 2 + math.sin(angle) * (_maxZ - _minZ) * 0.46;
      final top = floorBelow(x, z, double.infinity);

      if (top != null) tops.add(top);
    }

    if (tops.isEmpty) return null;

    tops.sort();

    return tops[tops.length ~/ 2];
  }();

  /// Height of the highest surface at ([x], [z]) that is at or below
  /// [fromY]: the floor someone whose knees are at [fromY] stands on. Null
  /// when there is nothing below.
  double? floorBelow(double x, double z, double fromY) {
    final square = _square(x, z);
    if (square == null) return null;

    double? best;

    for (var i = _cellStart[square]; i < _cellStart[square + 1]; i++) {
      final t = _cellTriangles[i] * 3;
      final a = _indices[t] * 3;
      final b = _indices[t + 1] * 3;
      final c = _indices[t + 2] * 3;
      final ax = _positions[a];
      final az = _positions[a + 2];
      final bx = _positions[b];
      final bz = _positions[b + 2];
      final cx = _positions[c];
      final cz = _positions[c + 2];

      // Seen from above: is the point inside this triangle?
      final area = (bx - ax) * (cz - az) - (cx - ax) * (bz - az);
      // Walls are edge-on from above and hold nobody up.
      if (area.abs() < 1e-7) continue;

      final u = ((x - ax) * (cz - az) - (cx - ax) * (z - az)) / area;
      final v = ((bx - ax) * (z - az) - (x - ax) * (bz - az)) / area;
      if (u < -1e-6 || v < -1e-6 || u + v > 1 + 1e-6) continue;

      final y =
          _positions[a + 1] +
          u * (_positions[b + 1] - _positions[a + 1]) +
          v * (_positions[c + 1] - _positions[a + 1]);

      if (y <= fromY + 1e-6 && (best == null || y > best)) best = y;
    }

    return best;
  }

  /// Distance to the nearest surface along a level line from ([x], [y],
  /// [z]) in direction ([dirX], [dirZ]) (a unit vector), no further than
  /// [reach]. Null when the way is clear.
  double? blockedAt(
    double x,
    double y,
    double z,
    double dirX,
    double dirZ,
    double reach,
  ) {
    final endX = x + dirX * reach;
    final endZ = z + dirZ * reach;
    final c0 = ((math.min(x, endX) - _minX) / _cell).floor();
    final c1 = ((math.max(x, endX) - _minX) / _cell).floor();
    final r0 = ((math.min(z, endZ) - _minZ) / _cell).floor();
    final r1 = ((math.max(z, endZ) - _minZ) / _cell).floor();

    double? nearest;

    for (var row = math.max(r0, 0); row <= math.min(r1, _rows - 1); row++) {
      for (
        var column = math.max(c0, 0);
        column <= math.min(c1, _columns - 1);
        column++
      ) {
        final square = row * _columns + column;

        for (var i = _cellStart[square]; i < _cellStart[square + 1]; i++) {
          final hit = _hit(_cellTriangles[i] * 3, x, y, z, dirX, dirZ);

          if (hit != null &&
              hit <= reach &&
              (nearest == null || hit < nearest)) {
            nearest = hit;
          }
        }
      }
    }

    return nearest;
  }

  /// Where a level ray meets one triangle, from either side (Möller and
  /// Trumbore's test, with the ray's Y direction zero).
  double? _hit(int t, double ox, double oy, double oz, double dx, double dz) {
    final a = _indices[t] * 3;
    final b = _indices[t + 1] * 3;
    final c = _indices[t + 2] * 3;
    final e1x = _positions[b] - _positions[a];
    final e1y = _positions[b + 1] - _positions[a + 1];
    final e1z = _positions[b + 2] - _positions[a + 2];
    final e2x = _positions[c] - _positions[a];
    final e2y = _positions[c + 1] - _positions[a + 1];
    final e2z = _positions[c + 2] - _positions[a + 2];

    // p = direction × e2, with direction = (dx, 0, dz).
    final px = -dz * e2y;
    final py = dz * e2x - dx * e2z;
    final pz = dx * e2y;
    final det = e1x * px + e1y * py + e1z * pz;
    // Level surfaces are parallel to a level ray: floors do not block.
    if (det.abs() < 1e-9) return null;

    final inv = 1 / det;
    final sx = ox - _positions[a];
    final sy = oy - _positions[a + 1];
    final sz = oz - _positions[a + 2];
    final u = (sx * px + sy * py + sz * pz) * inv;
    if (u < 0 || u > 1) return null;

    final qx = sy * e1z - sz * e1y;
    final qy = sz * e1x - sx * e1z;
    final qz = sx * e1y - sy * e1x;
    final v = (dx * qx + dz * qz) * inv;
    if (v < 0 || u + v > 1) return null;

    final distance = (e2x * qx + e2y * qy + e2z * qz) * inv;

    return distance > 1e-6 ? distance : null;
  }
}
