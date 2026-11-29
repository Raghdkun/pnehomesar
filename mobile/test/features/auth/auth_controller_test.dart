import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';
import 'package:pnehomesar/features/auth/data/auth_repository_impl.dart';
import 'package:pnehomesar/features/auth/domain/auth_repository.dart';
import 'package:pnehomesar/features/auth/presentation/auth_controller.dart';

import '../../helpers/fakes.dart';

class _MockAuthRepository extends Mock implements AuthRepository;

void main() {
  late _MockAuthRepository repository;
  late SessionHolder session;
  late ProviderContainer container;

  setUp(() {
    repository = _MockAuthRepository();
    session = SessionHolder()..token = '1|token';

    when(() => repository.restore()).thenAnswer((_) async => null);
    when(() => repository.forget()).thenAnswer((_) async {});
    when(() => repository.signOut()).thenAnswer((_) async {});

    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        authRepositoryProvider.overrideWithValue(repository),
        sessionHolderProvider.overrideWithValue(session),
      ],
    );
  });

  test('starts signed out when nothing is saved', () async {
    expect(await container.read(authControllerProvider.future), isNull);
    verifyNever(() => repository.refresh());
  });

  test('starts signed in from the saved session, then confirms it', () async {
    when(() => repository.restore()).thenAnswer((_) async => testUser);
    when(() => repository.refresh())
        .thenAnswer((_) async => testUser.copyWith(name: 'Fresh Name'));

    expect(await container.read(authControllerProvider.future), testUser);

    await Future<void>.delayed(Duration.zero);

    expect(container.read(authControllerProvider).value?.name, 'Fresh Name');
  });

  test(
    'stays signed in when the confirmation fails for being offline',
    () async {
      when(() => repository.restore()).thenAnswer((_) async => testUser);
      when(() => repository.refresh()).thenThrow(const NetworkFailure());

      await container.read(authControllerProvider.future);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(authControllerProvider).value, testUser);
      verifyNever(() => repository.forget());
    },
  );

  test('signIn sets the user', () async {
    when(
      () => repository.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => testUser);

    await container.read(authControllerProvider.future);
    await container
        .read(authControllerProvider.notifier)
        .signIn(email: 'layla@example.com', password: 'pw');

    expect(container.read(authControllerProvider).value, testUser);
  });

  test('signIn rethrows the failure and stays signed out', () async {
    when(
      () => repository.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenThrow(const InvalidCredentialsFailure());

    await container.read(authControllerProvider.future);

    await expectLater(
      container
          .read(authControllerProvider.notifier)
          .signIn(email: 'a@b.co', password: 'x'),
      throwsA(isA<InvalidCredentialsFailure>()),
    );
    expect(container.read(authControllerProvider).value, isNull);
  });

  test('signOut clears the user', () async {
    when(() => repository.restore()).thenAnswer((_) async => testUser);
    when(() => repository.refresh()).thenAnswer((_) async => testUser);

    await container.read(authControllerProvider.future);
    await container.read(authControllerProvider.notifier).signOut();

    expect(container.read(authControllerProvider).value, isNull);
    verify(() => repository.signOut()).called(1);
  });

  test(
    'signs out and remembers why when the server rejects the session',
    () async {
      when(() => repository.restore()).thenAnswer((_) async => testUser);
      when(() => repository.refresh()).thenAnswer((_) async => testUser);

      await container.read(authControllerProvider.future);

      session.reportRejected(const AccountInactiveFailure());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(authControllerProvider).value, isNull);
      expect(
        container.read(authControllerProvider.notifier).endedBecause,
        isA<AccountInactiveFailure>(),
      );
      verify(() => repository.forget()).called(1);
      // The token is already dead: no logout call is attempted.
      verifyNever(() => repository.signOut());
    },
  );
}
