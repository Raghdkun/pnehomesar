import 'package:dio/dio.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';

/// Turns transport errors and the API's error body
/// (`{message, code, errors}`, see docs/API.md) into an [AppFailure].
AppFailure mapDioException(DioException exception) {
  final type = exception.type;

  if (_offlineTypes.contains(type)) return const NetworkFailure();

  if (type == DioExceptionType.cancel) {
    return const UnexpectedFailure('The request was cancelled.');
  }

  if (type == DioExceptionType.badCertificate) {
    return const NetworkFailure(
      'A secure connection could not be established.',
    );
  }

  // Dio reports socket failures as "unknown" when no response arrived.
  if (exception.response == null) return const NetworkFailure();

  final response = exception.response;
  final body = response?.data;
  final json = body is Map<String, dynamic> ? body : const <String, dynamic>{};
  final code = json['code'];
  final message = json['message'];
  final text = message is String && message.isNotEmpty ? message : null;

  switch (code) {
    case 'invalid_credentials':
      return const InvalidCredentialsFailure();
    case 'unauthenticated':
      return const UnauthenticatedFailure();
    case 'account_inactive':
      return AccountInactiveFailure(
        text ?? const AccountInactiveFailure().message,
      );
    case 'invalid_signature':
      return const LinkExpiredFailure();
    case 'not_found':
      return const NotFoundFailure();
    case 'validation_failed':
      return ValidationFailure(
        text ?? 'Please check the highlighted fields.',
        fieldErrors: _fieldErrors(json['errors']),
      );
    case 'too_many_requests':
      return RateLimitedFailure(retryAfter: _retryAfter(response));
  }

  // No recognised code: fall back to the status.
  return switch (response?.statusCode) {
    401 => const UnauthenticatedFailure(),
    404 => const NotFoundFailure(),
    429 => RateLimitedFailure(retryAfter: _retryAfter(response)),
    final int status when status >= 500 => const ServerFailure(),
    _ => const UnexpectedFailure(),
  };
}

const Set<DioExceptionType> _offlineTypes = {
  DioExceptionType.connectionTimeout,
  DioExceptionType.sendTimeout,
  DioExceptionType.receiveTimeout,
  DioExceptionType.connectionError,
};

/// Any error thrown by a repository call, as an [AppFailure].
AppFailure toFailure(Object error) => switch (error) {
  final AppFailure failure => failure,
  final DioException exception => mapDioException(exception),
  _ => const UnexpectedFailure(),
};

Map<String, List<String>> _fieldErrors(Object? raw) {
  if (raw is! Map) return const {};

  return {
    for (final entry in raw.entries)
      if (entry.value is List)
        entry.key.toString(): [
          for (final item in entry.value as List) item.toString(),
        ],
  };
}

Duration? _retryAfter(Response<dynamic>? response) {
  final seconds = int.tryParse(response?.headers.value('retry-after') ?? '');

  return seconds == null ? null : Duration(seconds: seconds);
}
