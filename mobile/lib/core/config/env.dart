/// Build-time configuration, chosen with
/// `--dart-define-from-file=env/<dev|staging|prod>.json`.
abstract final class Env {
  static const String name = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'dev',
  );

  static const String apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static bool get isProduction => name == 'prod';

  /// What is wrong with this build's configuration, or null when it is
  /// usable. Checked once at startup.
  static String? problem() {
    if (apiBaseUrl.isEmpty) {
      return 'API_BASE_URL is not set. Run with '
          '--dart-define-from-file=env/dev.json (or staging/prod).';
    }

    if (name != 'dev' && Uri.parse(apiBaseUrl).scheme != 'https') {
      return 'The $name API base URL must use HTTPS: $apiBaseUrl';
    }

    return null;
  }
}
