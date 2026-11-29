import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/config/env.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/core/networking/failure_mapper.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';

/// Attaches the bearer token, and signs the user out when the server
/// rejects it (revoked token, deactivated account).
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._session);

  final SessionHolder _session;

  static const _loginPath = '/auth/login';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final token = _session.token;

    if (token != null && !options.path.endsWith(_loginPath)) {
      options.headers['Authorization'] = 'Bearer $token';
    }

    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    // A failed sign-in attempt is not a rejected session.
    if (!err.requestOptions.path.endsWith(_loginPath)) {
      final failure = mapDioException(err);

      if (failure is UnauthenticatedFailure ||
          failure is AccountInactiveFailure) {
        _session.reportRejected(failure);
      }
    }

    handler.next(err);
  }
}

Dio buildDio(SessionHolder session, {String? baseUrl}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl ?? Env.apiBaseUrl,
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Accept': 'application/json'},
      contentType: Headers.jsonContentType,
    ),
  );

  dio.interceptors.add(AuthInterceptor(session));

  return dio;
}

final dioProvider = Provider<Dio>((ref) {
  final dio = buildDio(ref.watch(sessionHolderProvider));
  ref.onDispose(dio.close);
  return dio;
});
