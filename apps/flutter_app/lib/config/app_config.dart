class AppConfig {
  const AppConfig._();

  static const productionApiBaseUrl = 'https://api.mysterypawapi.dpdns.org';

  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: productionApiBaseUrl,
  );
}
