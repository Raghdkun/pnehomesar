import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/networking/api_client.dart';
import 'package:pnehomesar/core/networking/failure_mapper.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';
import 'package:pnehomesar/core/storage/session_storage.dart';
import 'package:pnehomesar/features/auth/data/auth_api.dart';
import 'package:pnehomesar/features/auth/domain/auth_repository.dart';
import 'package:pnehomesar/features/auth/domain/user.dart';

class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl({
    required this._api,
    required this._storage,
    required this._session,
    String Function()? deviceName,
  }) : _deviceName = deviceName ?? _defaultDeviceName;

  final AuthApi _api;
  final SessionStorage _storage;
  final SessionHolder _session;
  final String Function() _deviceName;

  /// Labels the token in the dashboard, so an admin can tell devices apart.
  static String _defaultDeviceName() {
    final name =
        '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';

    return name.length > 100 ? name.substring(0, 100) : name;
  }

  @override
  Future<User?> restore() async {
    final stored = await _storage.read();
    _session.token = stored?.token;

    return stored?.user;
  }

  @override
  Future<User> signIn({required String email, required String password}) async {
    try {
      final result = await _api.login(
        email: email.trim(),
        password: password,
        deviceName: _deviceName(),
      );

      _session.token = result.token;
      await _storage.write(
        StoredSession(token: result.token, user: result.user),
      );

      return result.user;
    } on Object catch (error) {
      throw toFailure(error);
    }
  }

  @override
  Future<User> refresh() async {
    try {
      final user = await _api.me();
      final token = _session.token;

      if (token != null) {
        await _storage.write(StoredSession(token: token, user: user));
      }

      return user;
    } on Object catch (error) {
      throw toFailure(error);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _api.logout();
    } on Object {
      // Offline or already revoked: signing out locally still has to work.
    }

    await forget();
  }

  @override
  Future<void> forget() async {
    _session.token = null;
    await _storage.clear();
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepositoryImpl(
    api: AuthApi(ref.watch(dioProvider)),
    storage: ref.watch(sessionStorageProvider),
    session: ref.watch(sessionHolderProvider),
  ),
);
