import 'package:flutter_app/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('default API base URL points to the production Worker', () {
    expect(AppConfig.apiBaseUrl, AppConfig.productionApiBaseUrl);
    expect(AppConfig.apiBaseUrl, startsWith('https://'));
  });
}
