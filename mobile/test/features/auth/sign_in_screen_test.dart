import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/features/auth/data/auth_repository_impl.dart';
import 'package:pnehomesar/features/auth/domain/auth_repository.dart';
import 'package:pnehomesar/features/auth/domain/user.dart';
import 'package:pnehomesar/features/auth/presentation/sign_in_screen.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

class _MockAuthRepository extends Mock implements AuthRepository;

void main() {
  late _MockAuthRepository repository;

  final email = find.byKey(const Key('sign-in-email'));
  final password = find.byKey(const Key('sign-in-password'));
  final submit = find.byKey(const Key('sign-in-submit'));

  setUp(() {
    repository = _MockAuthRepository();
    when(() => repository.restore()).thenAnswer((_) async => null);
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpScreen(
      const SignInScreen(),
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
    );
    await tester.pumpAndSettle();
  }

  void stubSignIn(Future<User> Function(Invocation) answer) => when(
    () => repository.signIn(
      email: any(named: 'email'),
      password: any(named: 'password'),
    ),
  ).thenAnswer(answer);

  testWidgets('shows the form', (tester) async {
    await pump(tester);

    expect(find.text('PNEHOMES AR'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
  });

  testWidgets('validates empty fields without calling the server', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    verifyNever(
      () => repository.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    );
  });

  testWidgets('rejects a malformed email', (tester) async {
    await pump(tester);

    await tester.enterText(email, 'not-an-email');
    await tester.enterText(password, 'secret');
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid email address.'), findsOneWidget);
  });

  testWidgets('submits the credentials and shows progress', (tester) async {
    final completer = Completer<User>();
    stubSignIn((_) => completer.future);
    await pump(tester);

    await tester.enterText(email, 'layla@example.com');
    await tester.enterText(password, 'secret');
    await tester.tap(submit);
    await tester.pump();

    // Busy: a spinner replaces the label and the button cannot be re-pressed.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);

    completer.complete(testUser);
    await tester.pumpAndSettle();

    verify(
      () => repository.signIn(email: 'layla@example.com', password: 'secret'),
    ).called(1);
  });

  testWidgets(
    'shows a clear message for wrong credentials and allows a retry',
    (tester) async {
      stubSignIn((_) async => throw const InvalidCredentialsFailure());
      await pump(tester);

      await tester.enterText(email, 'layla@example.com');
      await tester.enterText(password, 'wrong');
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(find.text('The email or password is incorrect.'), findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
      // What was typed is kept so the user can correct it.
      expect(find.text('layla@example.com'), findsOneWidget);
    },
  );

  testWidgets('shows offline, deactivated and rate-limit messages', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(email, 'layla@example.com');
    await tester.enterText(password, 'secret');

    for (final failure in <AppFailure>[
      const NetworkFailure(),
      const AccountInactiveFailure(),
      const RateLimitedFailure(),
    ]) {
      stubSignIn((_) async => throw failure);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(find.text(failure.message), findsOneWidget);
    }
  });

  testWidgets('shows server-side field errors under the field', (tester) async {
    stubSignIn(
      (_) async => throw const ValidationFailure(
        'The email field must be a valid email address.',
        fieldErrors: {
          'email': ['The email field must be a valid email address.'],
        },
      ),
    );
    await pump(tester);

    await tester.enterText(email, 'layla@example.com');
    await tester.enterText(password, 'secret');
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(
      find.text('The email field must be a valid email address.'),
      findsOneWidget,
    );
  });

  testWidgets('the password can be revealed', (tester) async {
    await pump(tester);

    EditableText field() => tester.widget<EditableText>(
      find.descendant(of: password, matching: find.byType(EditableText)),
    );

    expect(field().obscureText, isTrue);

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();

    expect(field().obscureText, isFalse);
    expect(find.byTooltip('Hide password'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text without overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await pump(tester);

    expect(tester.takeException(), isNull);
  });
}
