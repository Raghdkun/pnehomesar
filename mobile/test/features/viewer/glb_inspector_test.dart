import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/features/viewer/data/glb_inspector.dart';
import 'package:pnehomesar/features/viewer/domain/model_limits.dart';

/// A GLB with the given scene description and an empty binary chunk: the
/// inspector reads only the JSON.
File writeGlb(Directory directory, Map<String, dynamic> json) {
  final encoded = utf8.encode(jsonEncode(json));
  final text = <int>[
    ...encoded,
    ...List.filled((4 - encoded.length % 4) % 4, 0x20),
  ];

  final header = ByteData(20)
    ..setUint32(0, 0x46546C67, Endian.little)
    ..setUint32(4, 2, Endian.little)
    ..setUint32(8, 20 + text.length, Endian.little)
    ..setUint32(12, text.length, Endian.little)
    ..setUint32(16, 0x4E4F534A, Endian.little);

  return File('${directory.path}/model.glb')
    ..writeAsBytesSync([...header.buffer.asUint8List(), ...text]);
}

Map<String, dynamic> scene({
  required List<Map<String, dynamic>> nodes,
  List<int> roots = const [0],
  int indexCount = 36,
}) => {
  'scene': 0,
  'scenes': [
    {'nodes': roots},
  ],
  'nodes': nodes,
  'meshes': [
    {
      'primitives': [
        {
          'attributes': {'POSITION': 0},
          'indices': 1,
        },
      ],
    },
  ],
  'accessors': [
    // A box 10 m wide, 3 m tall, 8 m deep, sitting on the ground.
    {
      'count': 24,
      'min': [-5.0, 0.0, -4.0],
      'max': [5.0, 3.0, 4.0],
    },
    {'count': indexCount},
  ],
  'textures': [<String, dynamic>{}, <String, dynamic>{}],
};

void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('glb_inspector'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('reads size, centre, triangle and texture counts', () {
    final info = readGlbInfo(
      writeGlb(
        directory,
        scene(
          nodes: [
            {'mesh': 0},
          ],
        ),
      ),
    );

    expect(info.size.x, 10);
    expect(info.size.y, 3);
    expect(info.size.z, 8);
    expect(info.footprint, 10);
    expect(info.center.x, 0);
    expect(info.min.y, 0);
    expect(info.triangles, 12);
    expect(info.textures, 2);
    expect(info.meshes, 1);
    expect(info.hasBounds, isTrue);
  });

  test('applies node translation and scale, including parents', () {
    final info = readGlbInfo(
      writeGlb(
        directory,
        scene(
          nodes: [
            {
              'translation': [100.0, 0.0, 0.0],
              'children': [1],
            },
            {
              'mesh': 0,
              'scale': [2.0, 2.0, 2.0],
            },
          ],
        ),
      ),
    );

    // Unreal exports often sit far from the origin: the centre must follow.
    expect(info.center.x, closeTo(100, 1e-9));
    expect(info.size.x, closeTo(20, 1e-9));
    expect(info.size.y, closeTo(6, 1e-9));
  });

  test('handles negative scale and rotation', () {
    final mirrored = readGlbInfo(
      writeGlb(
        directory,
        scene(
          nodes: [
            {
              'mesh': 0,
              'scale': [-1.0, -1.0, -1.0],
            },
          ],
        ),
      ),
    );

    expect(mirrored.size.x, closeTo(10, 1e-9));
    expect(mirrored.min.y, closeTo(-3, 1e-9));

    // A quarter turn about the vertical axis swaps width and depth.
    const half = 0.7071067811865476;
    final turned = readGlbInfo(
      writeGlb(
        directory,
        scene(
          nodes: [
            {
              'mesh': 0,
              'rotation': [0.0, half, 0.0, half],
            },
          ],
        ),
      ),
    );

    expect(turned.size.x, closeTo(8, 1e-6));
    expect(turned.size.z, closeTo(10, 1e-6));
  });

  test('counts every instance of a shared mesh', () {
    final info = readGlbInfo(
      writeGlb(
        directory,
        scene(
          roots: [0, 1],
          nodes: [
            {'mesh': 0},
            {
              'mesh': 0,
              'translation': [20.0, 0.0, 0.0],
            },
          ],
        ),
      ),
    );

    expect(info.triangles, 24);
    expect(info.size.x, closeTo(30, 1e-9));
  });

  test('reports no bounds for a scene without geometry', () {
    final info = readGlbInfo(
      writeGlb(directory, {
        'scenes': [
          {'nodes': <int>[]},
        ],
      }),
    );

    expect(info.hasBounds, isFalse);
    expect(info.triangles, 0);
  });

  test('survives a cyclic node graph', () {
    final info = readGlbInfo(
      writeGlb(
        directory,
        scene(
          nodes: [
            {
              'mesh': 0,
              'children': [0],
            },
          ],
        ),
      ),
    );

    expect(info.hasBounds, isTrue);
  });

  test('rejects a file that is not a GLB', () {
    final file = File('${directory.path}/fake.glb')
      ..writeAsBytesSync(List.filled(64, 0x50));

    expect(() => readGlbInfo(file), throwsFormatException);
  });

  test('inspects on a background isolate', () async {
    final file = writeGlb(
      directory,
      scene(
        nodes: [
          {'mesh': 0},
        ],
      ),
    );

    expect((await inspectGlb(file.path)).triangles, 12);
  });

  group('ModelLimits', () {
    const mb = 1024 * 1024;

    test('3D view: warn above 300 MB, refuse above 600 MB', () {
      expect(ModelLimits.warnsViewer(299 * mb), isFalse);
      expect(ModelLimits.warnsViewer(301 * mb), isTrue);
      expect(ModelLimits.blocksViewer(599 * mb), isFalse);
      expect(ModelLimits.blocksViewer(601 * mb), isTrue);
      expect(ModelLimits.blocksViewer(null), isFalse);
    });

    test('AR: refuse by size or by triangle count', () {
      expect(
        ModelLimits.blocksAr(fileSize: 150 * mb, triangles: 1000000),
        isFalse,
      );
      expect(ModelLimits.blocksAr(fileSize: 201 * mb, triangles: 1000), isTrue);
      expect(
        ModelLimits.blocksAr(fileSize: 10 * mb, triangles: 2000001),
        isTrue,
      );
      expect(ModelLimits.blocksAr(fileSize: 10 * mb), isFalse);
    });

    test(
      'the real 1.08 GB, 10.9 million triangle export is refused by both',
      () {
        expect(ModelLimits.blocksViewer(1081842796), isTrue);
        expect(
          ModelLimits.blocksAr(fileSize: 1081842796, triangles: 10893976),
          isTrue,
        );
      },
    );
  });
}
