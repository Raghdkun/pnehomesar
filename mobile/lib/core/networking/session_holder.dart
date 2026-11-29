import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pnehomesar/core/errors/app_failure.dart';

/// The in-memory token, shared by the HTTP client and the auth controller.
///
/// It sits between them so neither depends on the other: the client reads
/// the token and reports rejections here; the auth controller writes the
/// token and listens for those rejections.
class SessionHolder {
  String? token;

  final _rejections = StreamController<AppFailure>.broadcast();

  /// Emits when the server says this session is no longer valid.
  Stream<AppFailure> get rejections => _rejections.stream;

  void reportRejected(AppFailure failure) {
    if (token != null) _rejections.add(failure);
  }

  void dispose() => unawaited(_rejections.close());
}

final sessionHolderProvider = Provider<SessionHolder>((ref) {
  final holder = SessionHolder();
  ref.onDispose(holder.dispose);
  return holder;
});
