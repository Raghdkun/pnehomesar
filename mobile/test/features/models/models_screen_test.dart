import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/core/storage/session_storage.dart';
import 'package:pnehomesar/features/models/presentation/model_card.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  late FakeApiAdapter api;
  late InMemorySessionStorage storage;
  late Directory directory;

  setUp(() {
    api = FakeApiAdapter()
      ..json('GET', '/api/v1/me', {'data': testUser.toJson()});
    storage = InMemorySessionStorage(
      const StoredSession(token: '1|token', user: testUser),
    );
    directory = Directory.systemTemp.createTempSync('models_screen_test');
  });

  tearDown(() => directory.deleteSync(recursive: true));

  Future<void> open(WidgetTester tester) async {
    await tester.pumpApp(
      appOverrides(api: api, storage: storage, cacheDirectory: directory),
    );
    await tester.settleIo();
  }

  testWidgets('shows the assigned models in a grid', (tester) async {
    api.json('GET', '/api/v1/models', pageJson([1, 2, 3]));

    await open(tester);

    expect(find.text('My models'), findsOneWidget);
    expect(find.byType(ModelCard), findsNWidgets(3));
    expect(find.text('Model 1'), findsOneWidget);
    expect(find.text('40.0 MB'), findsNWidgets(3));
  });

  testWidgets('shows an empty state when nothing is assigned', (tester) async {
    api.json('GET', '/api/v1/models', pageJson([]));

    await open(tester);

    expect(find.text('No models yet'), findsOneWidget);
    expect(find.byType(ModelCard), findsNothing);
  });

  testWidgets('shows an error with a retry that recovers', (tester) async {
    api.json('GET', '/api/v1/models', {
      'message': 'Server Error',
      'code': 'server_error',
    }, status: 500);

    await open(tester);

    expect(find.text('Could not load'), findsOneWidget);
    expect(find.textContaining('SQL'), findsNothing);

    api.json('GET', '/api/v1/models', pageJson([1]));
    await tester.tap(find.text('Try again'));
    await tester.settleIo();

    expect(find.byType(ModelCard), findsOneWidget);
  });

  testWidgets('offline with nothing saved shows the offline state', (
    tester,
  ) async {
    api.offline = true;

    await open(tester);

    expect(find.text('You are offline'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('offline after a previous visit shows the saved list', (
    tester,
  ) async {
    api.json('GET', '/api/v1/models', pageJson([1, 2]));
    await open(tester);
    expect(find.byType(ModelCard), findsNWidgets(2));

    // Restart the app with no connection.
    await tester.pumpWidget(const SizedBox());
    api.offline = true;
    await open(tester);

    expect(find.byType(ModelCard), findsNWidgets(2));
    expect(find.textContaining('You are offline'), findsOneWidget);
  });

  testWidgets('pull to refresh reloads the list', (tester) async {
    api.json('GET', '/api/v1/models', pageJson([1]));
    await open(tester);

    api.json('GET', '/api/v1/models', pageJson([1, 2]));
    await tester.fling(find.byType(ModelCard), const Offset(0, 400), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.settleIo();

    expect(find.byType(ModelCard), findsNWidgets(2));
  });

  testWidgets('loads the next page when scrolled near the end', (tester) async {
    api.on(
      'GET',
      '/api/v1/models',
      (request) => FakeResponse(
        200,
        request.queryParameters['page'] == 1
            ? pageJson(
                [for (var i = 1; i <= 20; i++) i],
                lastPage: 2,
                total: 22,
              )
            : pageJson([21, 22], page: 2, lastPage: 2, total: 22),
      ),
    );
    await open(tester);

    expect(find.text('Model 22'), findsNothing);

    // Scroll to the end; nearing it triggers the next page.
    await tester.drag(find.byType(ModelCard).first, const Offset(0, -6000));
    await tester.settleIo();

    await tester.scrollUntilVisible(
      find.text('Model 22'),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Model 22'), findsOneWidget);
    expect(api.requests.where((r) => r.path == '/models'), hasLength(2));
  });

  testWidgets('uses more columns on a tablet', (tester) async {
    api.json('GET', '/api/v1/models', pageJson([1, 2, 3, 4, 5, 6]));

    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await open(tester);

    final firstRowTop = tester.getTopLeft(find.byType(ModelCard).first).dy;
    final inFirstRow = find
        .byType(ModelCard)
        .evaluate()
        .where(
          (e) => tester.getTopLeft(find.byWidget(e.widget)).dy == firstRowTop,
        );

    expect(inFirstRow.length, greaterThanOrEqualTo(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('signs out when the server rejects the token', (tester) async {
    api
      ..json('GET', '/api/v1/me', {
        'message': 'Authentication is required.',
        'code': 'unauthenticated',
      }, status: 401)
      ..json('GET', '/api/v1/models', {
        'message': 'Authentication is required.',
        'code': 'unauthenticated',
      }, status: 401);

    await open(tester);

    expect(find.text('Sign in'), findsOneWidget);
    expect(
      find.text('Your session has ended. Please sign in again.'),
      findsOneWidget,
    );
    expect(storage.session, isNull);
  });
}
