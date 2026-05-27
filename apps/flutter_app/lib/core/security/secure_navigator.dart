import 'package:flutter/material.dart';
import 'screen_security_service.dart';
class SecureNavigator { const SecureNavigator._();
static Future<T?> pushSecure<T>(BuildContext context, Widget page, {RouteSettings? settings}) async { await ScreenSecurityService.enableSecureMode(); try { return await Navigator.of(context).push<T>(MaterialPageRoute(settings: settings, builder: (_) => page)); } finally { await ScreenSecurityService.disableSecureMode(); } }}
