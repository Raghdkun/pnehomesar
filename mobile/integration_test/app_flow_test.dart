import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pnehomesar/features/models/presentation/model_card.dart';

import '../test/helpers/fakes.dart';
import '../test/helpers/pump_app.dart';

/// Sign in, see the list, open a model, sign out: the whole app on a real
/// device or simulator, with only the HTTP layer and storage replaced.
///
///   flutter test integration_test -d DEVICE_ID
/// On a device the clock is real, so wait for a screen rather than assume
/// one frame is enough.
Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }

  expect(finder, findsWidgets);
  await tester.pumpAndSettle();
}

/// The keyboard or an error banner can push the button out of view.
Future<void> submit(WidgetTester tester) async {
  final button = find.byKey(const Key('sign-in-submit'));

  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sign in, list, detail, sign out', (tester) async {
    final directory = Directory.systemTemp.createTempSync('app_flow_test');
    addTearDown(() => directory.deleteSync(recursive: true));

    final storage = InMemorySessionStorage();
    final api = FakeApiAdapter()
      ..on('POST', '/api/v1/auth/login', (request) {
        final body = request.data as Map<String, dynamic>;

        return body['password'] == 'correct-password'
            ? FakeResponse(200, {
                'token': '9|integration',
                'token_type': 'Bearer',
                'user': testUser.toJson(),
              })
            : const FakeResponse(401, {
                'message': 'These credentials do not match our records.',
                'code': 'invalid_credentials',
              });
      })
      ..json('GET', '/api/v1/me', {'data': testUser.toJson()})
      ..json('GET', '/api/v1/models', {
        'data': [
          modelJson(1, name: 'Cedar Villa'),
          modelJson(2, name: 'Harbour Townhouse'),
        ],
        'meta': {'current_page': 1, 'last_page': 1, 'total': 2},
      })
      ..json('GET', '/api/v1/models/1', {
        'data': modelJson(1, name: 'Cedar Villa'),
      })
      ..on('POST', '/api/v1/auth/logout', (_) => const FakeResponse(204, null));

    await tester.pumpApp(
      appOverrides(api: api, storage: storage, cacheDirectory: directory),
    );
    await tester.pumpAndSettle();

    // Signed out: the guard lands on the sign-in screen.
    expect(find.byKey(const Key('sign-in-submit')), findsOneWidget);

    // A wrong password is explained and nothing is stored.
    await tester.enterText(
      find.byKey(const Key('sign-in-email')),
      'layla@example.com',
    );
    await tester.enterText(find.byKey(const Key('sign-in-password')), 'nope');
    await submit(tester);

    await waitFor(tester, find.text('The email or password is incorrect.'));
    expect(storage.session, isNull);

    // The right one signs in and shows the list.
    await tester.enterText(
      find.byKey(const Key('sign-in-password')),
      'correct-password',
    );
    await submit(tester);

    await waitFor(tester, find.text('My models'));
    await waitFor(tester, find.byType(ModelCard));
    expect(find.byType(ModelCard), findsNWidgets(2));
    expect(storage.session?.token, '9|integration');

    // Every call after login carried the token.
    final listRequest = api.requests.lastWhere((r) => r.path == '/models');
    expect(listRequest.headers['Authorization'], 'Bearer 9|integration');

    // Open a model.
    await tester.tap(find.text('Cedar Villa'));
    await waitFor(tester, find.text('3 bedrooms'));

    expect(find.text('3 bedrooms'), findsOneWidget);
    expect(find.text('185 m²'), findsOneWidget);
    expect(find.text('40.0 MB'), findsOneWidget);
    expect(find.text('Description of model 1'), findsOneWidget);

    // Back, then sign out from settings.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('layla@example.com'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-sign-out')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
    await waitFor(tester, find.byKey(const Key('sign-in-submit')));

    expect(find.byKey(const Key('sign-in-submit')), findsOneWidget);
    expect(storage.session, isNull);
    expect(api.requests.last.path, '/auth/logout');
  });
}
