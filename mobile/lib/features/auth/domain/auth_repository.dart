import 'package:pnehomesar/features/auth/domain/user.dart';

abstract interface class AuthRepository {
  /// The session saved on this device, if any. Does not touch the network.
  Future<User?> restore();

  /// Throws an AppFailure on wrong credentials, a deactivated account,
  /// rate limiting or network trouble.
  Future<User> signIn({required String email, required String password});

  /// Confirms the saved session with the server and returns the fresh user.
  Future<User> refresh();

  /// Revokes the token on the server (best effort) and forgets it locally.
  Future<void> signOut();

  /// Forgets the session locally only: the server already rejected it.
  Future<void> forget();
}
