import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pnehomesar/features/auth/domain/user.dart';

/// What survives an app restart: the API token and the last known user.
class StoredSession {
  const StoredSession({required this.token, required this.user});

  final String token;
  final User user;
}

abstract interface class SessionStorage {
  Future<StoredSession?> read();
  Future<void> write(StoredSession session);
  Future<void> clear();
}

/// Keychain on iOS, Keystore-backed encrypted storage on Android.
class SecureSessionStorage implements SessionStorage {
  const SecureSessionStorage(this._storage);

  final FlutterSecureStorage _storage;

  static const _tokenKey = 'session.token';
  static const _userKey = 'session.user';

  @override
  Future<StoredSession?> read() async {
    try {
      final token = await _storage.read(key: _tokenKey);
      final user = await _storage.read(key: _userKey);

      if (token == null || user == null) return null;

      return StoredSession(
        token: token,
        user: User.fromJson(jsonDecode(user) as Map<String, dynamic>),
      );
    } on Object {
      // Corrupt or unreadable entry (for example after a device restore):
      // treat it as signed out rather than crashing at launch.
      await clear();
      return null;
    }
  }

  @override
  Future<void> write(StoredSession session) async {
    await _storage.write(key: _tokenKey, value: session.token);
    await _storage.write(key: _userKey, value: jsonEncode(session.user));
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
  }
}

final sessionStorageProvider = Provider<SessionStorage>(
  (ref) => const SecureSessionStorage(
    FlutterSecureStorage(
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    ),
  ),
);
