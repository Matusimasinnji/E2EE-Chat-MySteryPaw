class UpdateConfig {
  const UpdateConfig._();

  static const manifestUrl = String.fromEnvironment(
    'APP_UPDATE_MANIFEST_URL',
    defaultValue: '',
  );

  static const apkDownloadUrl = String.fromEnvironment(
    'APP_UPDATE_APK_URL',
    defaultValue: 'https://example.com/nikua-latest.apk',
  );
}
