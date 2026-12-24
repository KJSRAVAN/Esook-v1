import 'environment.dart';

/// Centralized application configuration.
///
/// Values can be injected at build/runtime via `--dart-define`:
///   `--dart-define=API_BASE_URL=https://api.esouq.com/api/v1`
///   `--dart-define=APP_ENV=prod`
class AppConfig {
  final String apiBaseUrl;
  final Environment environment;
  final String defaultCurrency;
  final Duration connectTimeout;
  final Duration receiveTimeout;

  const AppConfig({
    required this.apiBaseUrl,
    required this.environment,
    this.defaultCurrency = const String.fromEnvironment(
      'APP_CURRENCY',
      defaultValue: 'SAR',
    ),
    this.connectTimeout = const Duration(seconds: 45),
    this.receiveTimeout = const Duration(seconds: 45),
  });

  /// Factory creating configuration from environment definitions.
  factory AppConfig.fromEnvironment() {
    const defaultBaseUrl = 'https://api.esouqstore.com/';
    const baseUrl = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: defaultBaseUrl,
    );
    const envString = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
    const currency = String.fromEnvironment(
      'APP_CURRENCY',
      defaultValue: 'SAR',
    );

    return AppConfig(
      apiBaseUrl: baseUrl,
      environment: Environment.fromString(envString),
      defaultCurrency: currency,
    );
  }

  /// Base URL normalized without trailing slashes to prevent duplicate slashes in paths.
  String get normalizedApiBaseUrl => normalizeBaseUrl(apiBaseUrl);

  static String normalizeBaseUrl(String url) =>
      url.trim().replaceAll(RegExp(r'/+$'), '');

  bool get isProduction => environment == Environment.prod;
  bool get isStaging => environment == Environment.staging;
  bool get isDevelopment => environment == Environment.dev;
}
