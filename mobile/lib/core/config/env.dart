/// Build-time configuration, chosen with
/// `--dart-define-from-file=env/<dev|staging|prod>.json`.
abstract final class Env {
  static const String name = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'dev',
  );

  static const String apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static bool get isProduction => name == 'prod';

  /// Fails fast at startup instead of producing confusing network errors.
  static void validate() {
    if (apiBaseUrl.isEmpty) {
      throw StateError(
        'API_BASE_URL is not set. Run with '
        '--dart-define-from-file=env/dev.json (or staging/prod).',
      );
    }

    final uri = Uri.parse(apiBaseUrl);

    if (name != 'dev' && uri.scheme != 'https') {
      throw StateError('The $name API base URL must use HTTPS: $apiBaseUrl');
    }
  }
}
