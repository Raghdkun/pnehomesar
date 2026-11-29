import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/core/storage/session_storage.dart';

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
    expect(find.textContaining('Drag to orbit'), findsOneWidget);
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
}
