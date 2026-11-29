/// Everything that can go wrong talking to the server, in terms the UI can
/// act on. Screens never see a DioException.
sealed class AppFailure implements Exception {
  const AppFailure(this.message);

  /// Safe to show to the user.
  final String message;

  @override
  String toString() => message;
}

/// No connection, DNS failure or timeout.
final class NetworkFailure extends AppFailure {
  const NetworkFailure([
    super.message = 'No connection. Check your network and try again.',
  ]);
}

/// Wrong email or password at sign-in.
final class InvalidCredentialsFailure extends AppFailure {
  const InvalidCredentialsFailure([
    super.message = 'The email or password is incorrect.',
  ]);
}

/// The token is missing, revoked or unknown: the user must sign in again.
final class UnauthenticatedFailure extends AppFailure {
  const UnauthenticatedFailure([
    super.message = 'Your session has ended. Please sign in again.',
  ]);
}

/// An admin deactivated the account.
final class AccountInactiveFailure extends AppFailure {
  const AccountInactiveFailure([
    super.message =
        'This account has been deactivated. Contact your administrator.',
  ]);
}

/// The model is gone, unpublished or no longer assigned to this user.
final class NotFoundFailure extends AppFailure {
  const NotFoundFailure([super.message = 'This is no longer available.']);
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message, {this.fieldErrors = const {}});

  final Map<String, List<String>> fieldErrors;

  String? firstFor(String field) => fieldErrors[field]?.firstOrNull;
}

final class RateLimitedFailure extends AppFailure {
  const RateLimitedFailure({this.retryAfter})
    : super('Too many attempts. Please wait a moment and try again.');

  final Duration? retryAfter;
}

/// A signed download link expired or was rejected: request a new one.
final class LinkExpiredFailure extends AppFailure {
  const LinkExpiredFailure([
    super.message = 'The download link expired. Please try again.',
  ]);
}

final class ServerFailure extends AppFailure {
  const ServerFailure([
    super.message = 'The server had a problem. Please try again shortly.',
  ]);
}

final class UnexpectedFailure extends AppFailure {
  const UnexpectedFailure([
    super.message = 'Something went wrong. Please try again.',
  ]);
}
