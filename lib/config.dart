class AppConfig {
  static const String apiUrl = String.fromEnvironment('API_URL');
  static const String userPoolId = String.fromEnvironment('USER_POOL_ID');
  static const String clientId = String.fromEnvironment('CLIENT_ID');
  static const String region = String.fromEnvironment('REGION', defaultValue: 'us-east-1');
}

/// Versión visible en el login y el splash. Debe coincidir con `version` de
/// pubspec.yaml (lo verifica test/config_test.dart).
const appVersion = '1.2.1';
