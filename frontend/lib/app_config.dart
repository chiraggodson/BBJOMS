class AppConfig {
  static const apiBaseUrl = String.fromEnvironment(
    'BBJOMS_API_BASE_URL',
    defaultValue: 'http://192.168.4.3:4000/api',
  );
}