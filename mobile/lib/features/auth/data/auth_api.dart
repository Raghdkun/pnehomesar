import 'package:dio/dio.dart';
import 'package:pnehomesar/features/auth/domain/user.dart';

/// Raw calls to the auth endpoints in docs/API.md.
class AuthApi {
  const AuthApi(this._dio);

  final Dio _dio;

  Future<({String token, User user})> login({
    required String email,
    required String password,
    required String deviceName,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/login',
      data: {'email': email, 'password': password, 'device_name': deviceName},
    );
    final body = response.data!;

    return (
      token: body['token'] as String,
      user: User.fromJson(body['user'] as Map<String, dynamic>),
    );
  }

  Future<User> me() async {
    final response = await _dio.get<Map<String, dynamic>>('/me');

    return User.fromJson(response.data!['data'] as Map<String, dynamic>);
  }

  Future<void> logout() => _dio.post<void>('/auth/logout');
}
