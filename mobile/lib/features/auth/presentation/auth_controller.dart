import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';
import 'package:pnehomesar/core/networking/session_holder.dart';
import 'package:pnehomesar/features/auth/data/auth_repository_impl.dart';
import 'package:pnehomesar/features/auth/domain/user.dart';

/// Who is signed in. `null` data means signed out.
///
/// The router watches this: any change between a user and `null` moves the
/// app between the sign-in screen and the rest.
class AuthController extends AsyncNotifier<User?> {
  /// Why the last session ended, shown once on the sign-in screen.
  AppFailure? endedBecause;

  @override
  Future<User?> build() async {
    final repository = ref.watch(authRepositoryProvider);

    // The server rejected the token mid-session (revoked or deactivated).
    final subscription = ref
        .watch(sessionHolderProvider)
        .rejections
        .listen(_expire);
    ref.onDispose(subscription.cancel);

    final user = await repository.restore();

    if (user != null) {
      // Start with the saved user so the app opens offline, then confirm
      // with the server in the background.
      unawaited(_confirm());
    }

    return user;
  }

  Future<void> _confirm() async {
    try {
      final fresh = await ref.read(authRepositoryProvider).refresh();
      if (state.value != null) state = AsyncData(fresh);
    } on AppFailure {
      // Rejections arrive through the session holder; anything else
      // (offline, server down) leaves the saved session in place.
    }
  }

  /// Throws an [AppFailure] so the form can show it next to the fields.
  Future<void> signIn({required String email, required String password}) async {
    final user = await ref
        .read(authRepositoryProvider)
        .signIn(email: email, password: password);

    endedBecause = null;
    state = AsyncData(user);
  }

  Future<void> signOut() async {
    await ref.read(authRepositoryProvider).signOut();
    endedBecause = null;
    state = const AsyncData(null);
  }

  Future<void> _expire(AppFailure failure) async {
    if (state.value == null) return;

    await ref.read(authRepositoryProvider).forget();
    endedBecause = failure;
    state = const AsyncData(null);
  }
}

final authControllerProvider = AsyncNotifierProvider<AuthController, User?>(
  AuthController.new,
);
