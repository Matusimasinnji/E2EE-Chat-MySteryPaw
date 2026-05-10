class AppConfig {
  const AppConfig._();

  static const productionApiBaseUrl =
      'https://e2ee-chat-worker-production.mingshifurry.workers.dev';

  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: productionApiBaseUrl,
  );
}
