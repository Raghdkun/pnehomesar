import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/core/storage/session_storage.dart';
import 'package:pnehomesar/features/models/presentation/hd_copy_controller.dart';
import 'package:pnehomesar/features/viewer/data/glb_inspector.dart';
import 'package:pnehomesar/features/viewer/domain/ar_viewer_service.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

import '../../../helpers/ar_fakes.dart';
import '../../../helpers/download_fakes.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/pump_app.dart';

/// The download and 3D-view flow through the real screens, router and
/// controllers, with the transfer, storage facts and renderer faked.
void main() {
  final bytes = utf8.encode('glTF payload for the widget test');
  final checksum = sha256.convert(bytes).toString();

  late FakeApiAdapter api;
  late InMemorySessionStorage storage;
  late Directory directory;
  late FakeTransferEngine engine;
  late FakeDeviceConditions device;
  late FakeArViewerService ar;
  GlbInspector? inspector;

  Map<String, dynamic> model({String? sum, int? size, bool large = false}) => {
    ...modelJson(1, name: 'Cedar Villa'),
    'file_size': size ?? bytes.length,
    'checksum_sha256': sum ?? checksum,
    'is_large_for_ar': large,
  };

  void serve(Map<String, dynamic> json) {
    api
      ..json('GET', '/api/v1/models', {
        'data': [json],
        'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
      })
      ..json('GET', '/api/v1/models/1', {'data': json})
      ..json('GET', '/api/v1/models/1/download', {
        'data': {
          'url': 'https://api.test/api/v1/models/1/file?signature=s',
          'size': json['file_size'],
          'checksum_sha256': json['checksum_sha256'],
          'filename': 'cedar.glb',
        },
      });
  }

  setUp(() {
    directory = Directory.systemTemp.createTempSync('download_flow_test');
    engine = FakeTransferEngine(directory);
    device = FakeDeviceConditions();
    ar = FakeArViewerService();
    inspector = null;
    storage = InMemorySessionStorage(
      const StoredSession(token: '1|token', user: testUser),
    );
    api = FakeApiAdapter()
      ..json('GET', '/api/v1/me', {'data': testUser.toJson()});
    serve(model());
  });

  tearDown(() => directory.deleteSync(recursive: true));

  Future<void> openDetail(WidgetTester tester) async {
    await tester.pumpApp(
      appOverrides(
        api: api,
        storage: storage,
        cacheDirectory: directory,
        engine: engine,
        device: device,
        ar: ar,
        inspector: inspector,
      ),
    );
    await tester.settleIo();
    await tester.tap(find.text('Cedar Villa'));
    await tester.settleIo();
  }

  Future<void> finishDownload(WidgetTester tester) async {
    await tester.runAsync(() => engine.complete(1, bytes));
    await tester.settleIo();
  }

  testWidgets('download, see progress, then open the 3D view', (tester) async {
    await openDetail(tester);

    expect(engine.initialized, isTrue);
    expect(find.textContaining('Download ('), findsOneWidget);
    expect(find.byKey(const Key('open-3d')), findsNothing);

    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();

    engine.progress(1, 0.42);
    await tester.pump();

    expect(find.textContaining('Downloading 42%'), findsOneWidget);
    expect(find.textContaining('2.0 MB/s'), findsOneWidget);
    expect(find.textContaining('1 min left'), findsOneWidget);
    expect(find.byKey(const Key('download-pause')), findsOneWidget);
    expect(find.byKey(const Key('download-cancel')), findsOneWidget);

    await finishDownload(tester);

    expect(find.text('Downloaded to this device'), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-3d')));
    await tester.settleIo();

    // The viewer was handed the local file, not a URL.
    final viewer = tester.widget<Text>(
      find.byKey(const Key('fake-orbit-viewer')),
    );
    expect(viewer.data, startsWith('3D:${directory.path}'));
    expect(viewer.data, endsWith('.glb'));
    expect(find.byKey(const Key('viewer-mode')), findsOneWidget);
  });

  testWidgets('offers the HD version, fetches it, and the 3D view uses it', (
    tester,
  ) async {
    final hdBytes = utf8.encode('the sharper copy');
    final hdSum = sha256.convert(hdBytes).toString();

    serve({
      ...model(),
      'hd': {'size': hdBytes.length, 'checksum_sha256': hdSum},
    });
    // One endpoint, two answers: the standard link, or the HD one.
    api.on(
      'GET',
      '/api/v1/models/1/download',
      (options) => FakeResponse(200, {
        'data': options.uri.queryParameters['variant'] == 'hd'
            ? {
                'url': 'https://api.test/api/v1/models/1/file?variant=hd&signature=s',
                'size': hdBytes.length,
                'checksum_sha256': hdSum,
              }
            : {
                'url': 'https://api.test/api/v1/models/1/file?signature=s',
                'size': bytes.length,
                'checksum_sha256': checksum,
                'filename': 'cedar.glb',
              },
      }),
    );

    await tester.pumpApp([
      ...appOverrides(
        api: api,
        storage: storage,
        cacheDirectory: directory,
        engine: engine,
        device: device,
        ar: ar,
        inspector: inspector,
      ),
      hdFetcherProvider.overrideWithValue((
        url,
        savePath, {
        required onProgress,
        required cancel,
      }) async {
        expect(url, contains('variant=hd'));
        File(savePath).writeAsBytesSync(hdBytes);
      }),
    ]);
    await tester.settleIo();
    await tester.tap(find.text('Cedar Villa'));
    await tester.settleIo();

    // Nothing about HD until the model itself is on the device.
    expect(find.byKey(const Key('hd-get')), findsNothing);

    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await finishDownload(tester);

    await tester.settleIo();

    expect(find.textContaining('Get HD version'), findsOneWidget);
    expect(find.textContaining('AR keeps using the standard'), findsOneWidget);

    await tester.tap(find.byKey(const Key('hd-get')));
    await tester.settleIo();

    expect(find.byKey(const Key('hd-ready')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-3d')));
    await tester.settleIo();

    final viewer = tester.widget<Text>(
      find.byKey(const Key('fake-orbit-viewer')),
    );
    expect(viewer.data, contains('1_hd_${hdSum.substring(0, 16)}.glb'));
  });

  testWidgets('does not offer HD on a phone with little memory', (
    tester,
  ) async {
    serve({
      ...model(),
      'hd': {'size': 10, 'checksum_sha256': 'x' * 64},
    });

    await tester.pumpApp([
      // Everything as usual, but a phone with 3 GB of memory.
      for (final override in appOverrides(
        api: api,
        storage: storage,
        cacheDirectory: directory,
        engine: engine,
        device: device,
        ar: ar,
        inspector: inspector,
      ))
        if (!identical(override, deviceMemoryOverride)) override,
      deviceMemoryProvider.overrideWith((ref) async => 3 * 1024 * 1024 * 1024),
    ]);
    await tester.settleIo();
    await tester.tap(find.text('Cedar Villa'));
    await tester.settleIo();
    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await finishDownload(tester);
    await tester.settleIo();

    expect(find.byKey(const Key('open-3d')), findsOneWidget);
    expect(find.byKey(const Key('hd-get')), findsNothing);
  });

  testWidgets('pause, resume and cancel', (tester) async {
    await openDetail(tester);
    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    engine.progress(1, 0.25);
    await tester.pump();

    await tester.tap(find.byKey(const Key('download-pause')));
    await tester.settleIo();
    expect(find.text('Paused at 25%'), findsOneWidget);

    await tester.tap(find.byKey(const Key('download-resume')));
    await tester.settleIo();
    expect(find.textContaining('Downloading 25%'), findsOneWidget);

    await tester.tap(find.byKey(const Key('download-cancel')));
    await tester.settleIo();
    expect(find.byKey(const Key('download-start')), findsOneWidget);
  });

  testWidgets('warns before downloading on mobile data', (tester) async {
    device.mobile = true;
    await openDetail(tester);

    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();

    expect(find.text('Download on mobile data?'), findsOneWidget);

    await tester.tap(find.text('Wait for Wi-Fi'));
    await tester.settleIo();
    expect(engine.started, isEmpty);

    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await tester.tap(find.widgetWithText(TextButton, 'Download'));
    await tester.settleIo();
    expect(engine.started, hasLength(1));
  });

  testWidgets('refuses when there is not enough storage, and says how much', (
    tester,
  ) async {
    device.free = 1024;
    await openDetail(tester);

    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();

    expect(find.text('Not enough storage'), findsOneWidget);
    expect(find.textContaining('1.0 KB free'), findsOneWidget);
    expect(engine.started, isEmpty);
  });

  testWidgets('shows a failed download with a way to retry', (tester) async {
    await openDetail(tester);
    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();

    engine.fail(1);
    await tester.settleIo();

    expect(find.textContaining('did not finish'), findsOneWidget);

    await tester.tap(find.byKey(const Key('download-retry')));
    await tester.settleIo();
    expect(engine.started, hasLength(2));
  });

  testWidgets('offers an update when the server has a newer file', (
    tester,
  ) async {
    await openDetail(tester);
    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await finishDownload(tester);

    // The admin replaces the file.
    serve(model(sum: 'f' * 64));
    await tester.pageBack();
    await tester.settleIo();
    await tester.fling(find.text('Cedar Villa'), const Offset(0, 400), 1000);
    await tester.settleIo();

    expect(find.text('Update available'), findsOneWidget);

    await tester.tap(find.text('Cedar Villa'));
    await tester.settleIo();

    expect(find.byKey(const Key('download-update')), findsOneWidget);
    // The copy on the device still opens.
    expect(find.byKey(const Key('open-3d')), findsOneWidget);
  });

  testWidgets('asks before opening a very large model in 3D', (tester) async {
    serve(model(size: 400 * 1024 * 1024, large: true));
    await openDetail(tester);
    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await finishDownload(tester);

    expect(find.textContaining('large model'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('open-3d')));
    await tester.tap(find.byKey(const Key('open-3d')));
    await tester.settleIo();

    expect(find.text('Large model'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.settleIo();
    expect(find.byKey(const Key('fake-orbit-viewer')), findsNothing);
  });

  testWidgets('remove and clear free the storage', (tester) async {
    await openDetail(tester);
    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await finishDownload(tester);

    await tester.ensureVisible(find.byKey(const Key('download-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('download-delete')));
    await tester.settleIo();

    expect(find.text('Remove download?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('confirm-remove-download')));
    await tester.settleIo();
    await tester.waitFor(find.byKey(const Key('download-start')));

    expect(find.byKey(const Key('download-start')), findsOneWidget);
    expect(
      Directory('${directory.path}/models')
          .listSync()
          .where((entity) => entity.path.endsWith('.glb')),
      isEmpty,
    );
  });

  testWidgets('signing out deletes downloaded models from the device', (
    tester,
  ) async {
    api.on('POST', '/api/v1/auth/logout', (_) => const FakeResponse(204, null));
    await openDetail(tester);
    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await finishDownload(tester);

    await tester.pageBack();
    await tester.settleIo();
    await tester.tap(find.byTooltip('Settings'));
    await tester.settleIo();

    expect(find.textContaining('on this device'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-sign-out')));
    await tester.settleIo();
    await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
    await tester.settleIo();

    expect(find.byKey(const Key('sign-in-submit')), findsOneWidget);
    expect(engine.cancelAllCalls, 1);

    final models = Directory('${directory.path}/models');
    expect(
      models.existsSync()
          ? models.listSync().where((e) => e.path.endsWith('.glb'))
          : const <FileSystemEntity>[],
      isEmpty,
    );
  });

  testWidgets('deletes the download of a model that was unassigned', (
    tester,
  ) async {
    await openDetail(tester);
    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await finishDownload(tester);

    // The admin unassigns it; the next refresh no longer lists it.
    api.json('GET', '/api/v1/models', {
      'data': <Object>[],
      'meta': {'current_page': 1, 'last_page': 1, 'total': 0},
    });
    await tester.pageBack();
    await tester.settleIo();
    await tester.fling(find.text('Cedar Villa'), const Offset(0, 400), 1000);
    await tester.settleIo();

    expect(find.text('No models yet'), findsOneWidget);
    expect(
      Directory('${directory.path}/models')
          .listSync()
          .where((entity) => entity.path.endsWith('.glb')),
      isEmpty,
    );
  });

  group('AR modes', () {
    Future<void> download(WidgetTester tester) async {
      await openDetail(tester);
      await tester.tap(find.byKey(const Key('download-start')));
      await tester.settleIo();
      await finishDownload(tester);
    }

    testWidgets('are offered on a device that supports AR', (tester) async {
      await download(tester);

      expect(find.byKey(const Key('open-3d')), findsOneWidget);
      expect(find.byKey(const Key('open-ar-tabletop')), findsOneWidget);
      expect(find.byKey(const Key('open-ar-life-size')), findsOneWidget);

      await tester.tap(find.byKey(const Key('open-ar-tabletop')));
      await tester.settleIo();

      expect(find.byKey(const Key('fake-ar-view')), findsOneWidget);
      expect(find.byKey(const Key('ar-hint')), findsOneWidget);
    });

    testWidgets('are hidden on a device without AR; the 3D view stays', (
      tester,
    ) async {
      ar.support = ArAvailability.unsupported;

      await download(tester);

      expect(find.byKey(const Key('open-3d')), findsOneWidget);
      expect(find.byKey(const Key('open-ar-tabletop')), findsNothing);
      expect(find.byKey(const Key('open-ar-life-size')), findsNothing);
    });

    testWidgets('life-size opens the life-size mode', (tester) async {
      await download(tester);

      await tester.tap(find.byKey(const Key('open-ar-life-size')));
      await tester.settleIo();
      ar.session.tapSurface();
      await tester.settleIo();

      expect(ar.session.placement!.scale, 1);
      expect(find.text('Life size 1:1'), findsOneWidget);
    });

    testWidgets('refuse a model this phone cannot hold in memory for AR', (
      tester,
    ) async {
      // A phone whose app heap leaves room for almost nothing.
      ar.deviceMaxBytes = 1;

      await download(tester);
      await tester.tap(find.byKey(const Key('open-ar-tabletop')));
      await tester.settleIo();

      expect(find.text('Too large for AR on this phone'), findsOneWidget);
      expect(find.byKey(const Key('fake-ar-view')), findsNothing);

      // The 3D view is not affected by the AR limit.
      await tester.tap(find.text('OK'));
      await tester.settleIo();
      expect(find.byKey(const Key('open-3d')), findsOneWidget);
    });

    testWidgets('refuse a model too detailed for AR instead of crashing', (
      tester,
    ) async {
      inspector = (_) async => GlbInfo(
        min: Vector3(-5, 0, -4),
        max: Vector3(5, 3, 4),
        triangles: 10893976,
        textures: 950,
        meshes: 3219,
      );

      await download(tester);
      await tester.tap(find.byKey(const Key('open-ar-tabletop')));
      await tester.settleIo();

      expect(find.text('Too detailed for AR'), findsOneWidget);
      expect(find.textContaining('10.9 million triangles'), findsOneWidget);
      expect(find.byKey(const Key('fake-ar-view')), findsNothing);
    });
  });

  testWidgets('refuses to open a model too large for the 3D view', (
    tester,
  ) async {
    serve(model(size: 1081842796, large: true));
    await openDetail(tester);

    // Said before the user spends a gigabyte of data on it.
    expect(
      find.textContaining('cannot display a model this size'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('download-start')));
    await tester.settleIo();
    await finishDownload(tester);

    await tester.ensureVisible(find.byKey(const Key('open-3d')));
    await tester.tap(find.byKey(const Key('open-3d')));
    await tester.settleIo();

    expect(find.text('Too large to display'), findsOneWidget);
    expect(find.byKey(const Key('fake-orbit-viewer')), findsNothing);
  });
}
