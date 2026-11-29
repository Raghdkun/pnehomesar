import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/core/networking/failure_mapper.dart';

DioException _response(int status, Map<String, dynamic> body, {String? retry}) {
  final request = RequestOptions(path: '/x');

  return DioException.badResponse(
    statusCode: status,
    requestOptions: request,
    response: Response<dynamic>(
      requestOptions: request,
      statusCode: status,
      data: body,
      headers: Headers.fromMap({
        'retry-after': ?(retry == null ? null : [retry]),
      }),
    ),
  );
}

void main() {
  group('mapDioException', () {
    test('maps each API error code to its failure', () {
      final cases = <String, Type>{
        'invalid_credentials': InvalidCredentialsFailure,
        'unauthenticated': UnauthenticatedFailure,
        'account_inactive': AccountInactiveFailure,
        'invalid_signature': LinkExpiredFailure,
        'not_found': NotFoundFailure,
        'too_many_requests': RateLimitedFailure,
      };

      for (final entry in cases.entries) {
        final failure = mapDioException(
          _response(400, {'message': 'm', 'code': entry.key}),
        );

        expect(failure.runtimeType, entry.value, reason: entry.key);
      }
    });

    test('keeps validation messages per field', () {
      final failure = mapDioException(
        _response(422, {
          'message': 'The email field is required.',
          'code': 'validation_failed',
          'errors': {
            'email': ['The email field is required.'],
          },
        }),
      );

      expect(failure, isA<ValidationFailure>());
      expect(
        (failure as ValidationFailure).firstFor('email'),
        'The email field is required.',
      );
      expect(failure.firstFor('password'), isNull);
    });

    test('reads Retry-After on rate limiting', () {
      final failure = mapDioException(
        _response(429, {'code': 'too_many_requests'}, retry: '42'),
      );

      expect(
        (failure as RateLimitedFailure).retryAfter,
        const Duration(seconds: 42),
      );
    });

    test('treats connection problems and timeouts as offline', () {
      final request = RequestOptions(path: '/x');

      for (final exception in [
        DioException.connectionError(requestOptions: request, reason: 'down'),
        DioException.connectionTimeout(
          timeout: const Duration(seconds: 1),
          requestOptions: request,
        ),
        DioException.receiveTimeout(
          timeout: const Duration(seconds: 1),
          requestOptions: request,
        ),
        DioException(requestOptions: request),
      ]) {
        expect(mapDioException(exception), isA<NetworkFailure>());
      }
    });

    test('falls back to the status when the body has no code', () {
      expect(mapDioException(_response(500, {})), isA<ServerFailure>());
      expect(mapDioException(_response(503, {})), isA<ServerFailure>());
      expect(
        mapDioException(_response(401, {})),
        isA<UnauthenticatedFailure>(),
      );
      expect(mapDioException(_response(404, {})), isA<NotFoundFailure>());
      expect(mapDioException(_response(418, {})), isA<UnexpectedFailure>());
    });

    test('never shows a raw server message for unknown errors', () {
      final failure = mapDioException(
        _response(500, {'message': 'SQLSTATE[42P01]: relation missing'}),
      );

      expect(failure.message, isNot(contains('SQLSTATE')));
    });
  });

  test('toFailure passes failures through and wraps everything else', () {
    const original = NotFoundFailure();

    expect(toFailure(original), same(original));
    expect(
      toFailure(const FormatException('bad json')),
      isA<UnexpectedFailure>(),
    );
  });
}
