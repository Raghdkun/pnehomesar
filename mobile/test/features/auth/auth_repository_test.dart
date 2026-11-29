import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/core/networking/api_client.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';
import 'package:pnehomesar/core/storage/session_storage.dart';
import 'package:pnehomesar/features/auth/data/auth_api.dart';
import 'package:pnehomesar/features/auth/data/auth_repository_impl.dart';

import '../../helpers/fakes.dart';

void main() {
  late FakeApiAdapter api;
  late InMemorySessionStorage storage;
  late SessionHolder session;
  late AuthRepositoryImpl repository;

  setUp(() {
    api = FakeApiAdapter();
    storage = InMemorySessionStorage();
    session = SessionHolder();

    final dio = buildDio(session, baseUrl: 'https://api.test/api/v1')
      ..httpClientAdapter = api;

    repository = AuthRepositoryImpl(
      api: AuthApi(dio),
      storage: storage,
      session: session,
      deviceName: () => 'Test Phone',
    );
  });

  tearDown(() => session.dispose());

  test('signIn stores the token and user, and sends the device name', () async {
    api.json('POST', '/api/v1/auth/login', {
      'token': '7|secret',
      'token_type': 'Bearer',
      'user': testUser.toJson(),
    });

    final user = await repository.signIn(
      email: '  layla@example.com ',
      password: 'pw',
    );

    expect(user, testUser);
    expect(session.token, '7|secret');
    expect(storage.session?.token, '7|secret');
    expect(storage.session?.user, testUser);
    expect(api.requests.single.data, {
      'email': 'layla@example.com',
      'password': 'pw',
      'device_name': 'Test Phone',
    });
    // The login call itself must not carry a stale token.
    expect(api.requests.single.headers.containsKey('Authorization'), isFalse);
  });

  test(
    'signIn turns a 401 into InvalidCredentialsFailure and stores nothing',
    () async {
      api.json('POST', '/api/v1/auth/login', {
        'message': 'These credentials do not match our records.',
        'code': 'invalid_credentials',
      }, status: 401);

      await expectLater(
        repository.signIn(email: 'a@b.co', password: 'x'),
        throwsA(isA<InvalidCredentialsFailure>()),
      );
      expect(session.token, isNull);
      expect(storage.session, isNull);
    },
  );

  test('signIn reports a deactivated account and being offline', () async {
    api.json('POST', '/api/v1/auth/login', {
      'message': 'This account has been deactivated.',
      'code': 'account_inactive',
    }, status: 403);

    await expectLater(
      repository.signIn(email: 'a@b.co', password: 'x'),
      throwsA(isA<AccountInactiveFailure>()),
    );

    api.offline = true;

    await expectLater(
      repository.signIn(email: 'a@b.co', password: 'x'),
      throwsA(isA<NetworkFailure>()),
    );
  });

  test(
    'restore loads the saved session without touching the network',
    () async {
      storage.session = const StoredSession(token: '1|saved', user: testUser);

      expect(await repository.restore(), testUser);
      expect(session.token, '1|saved');
      expect(api.requests, isEmpty);
    },
  );

  test('restore returns null when nothing is saved', () async {
    expect(await repository.restore(), isNull);
    expect(session.token, isNull);
  });

  test('authenticated calls carry the bearer token', () async {
    storage.session = const StoredSession(token: '1|saved', user: testUser);
    await repository.restore();
    api.json('GET', '/api/v1/me', {
      'data': testUser.copyWith(name: 'Renamed').toJson(),
    });

    final user = await repository.refresh();

    expect(user.name, 'Renamed');
    expect(storage.session?.user.name, 'Renamed');
    expect(api.requests.single.headers['Authorization'], 'Bearer 1|saved');
  });

  test('a rejected token is reported so the app can sign out', () async {
    storage.session = const StoredSession(token: '1|revoked', user: testUser);
    await repository.restore();
    api.json('GET', '/api/v1/me', {
      'message': 'Authentication is required.',
      'code': 'unauthenticated',
    }, status: 401);

    final rejections = <AppFailure>[];
    final subscription = session.rejections.listen(rejections.add);

    await expectLater(
      repository.refresh(),
      throwsA(isA<UnauthenticatedFailure>()),
    );
    await Future<void>.delayed(Duration.zero);

    expect(rejections.single, isA<UnauthenticatedFailure>());
    await subscription.cancel();
  });

  test('a deactivated account is reported the same way', () async {
    storage.session = const StoredSession(token: '1|x', user: testUser);
    await repository.restore();
    api.json('GET', '/api/v1/me', {
      'message': 'This account has been deactivated.',
      'code': 'account_inactive',
    }, status: 403);

    final rejections = <AppFailure>[];
    final subscription = session.rejections.listen(rejections.add);

    await expectLater(
      repository.refresh(),
      throwsA(isA<AccountInactiveFailure>()),
    );
    await Future<void>.delayed(Duration.zero);

    expect(rejections.single, isA<AccountInactiveFailure>());
    await subscription.cancel();
  });

  test(
    'a wrong password at sign-in is not treated as a rejected session',
    () async {
      session.token = '1|existing';
      api.json('POST', '/api/v1/auth/login', {
        'code': 'invalid_credentials',
      }, status: 401);

      final rejections = <AppFailure>[];
      final subscription = session.rejections.listen(rejections.add);

      await expectLater(
        repository.signIn(email: 'a@b.co', password: 'x'),
        throwsA(isA<InvalidCredentialsFailure>()),
      );
      await Future<void>.delayed(Duration.zero);

      expect(rejections, isEmpty);
      await subscription.cancel();
    },
  );

  test('signOut revokes on the server and clears local state', () async {
    storage.session = const StoredSession(token: '1|saved', user: testUser);
    await repository.restore();
    api.on('POST', '/api/v1/auth/logout', (_) => const FakeResponse(204, null));

    await repository.signOut();

    expect(api.requests.single.path, '/auth/logout');
    expect(session.token, isNull);
    expect(storage.session, isNull);
  });

  test('signOut still clears local state when offline', () async {
    storage.session = const StoredSession(token: '1|saved', user: testUser);
    await repository.restore();
    api.offline = true;

    await repository.signOut();

    expect(session.token, isNull);
    expect(storage.session, isNull);
  });

  test('the client is configured for JSON', () {
    final dio = buildDio(session, baseUrl: 'https://api.test/api/v1');

    expect(dio.options.headers['Accept'], 'application/json');
    expect(dio.options.contentType, Headers.jsonContentType);
  });
}
