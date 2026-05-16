import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_factory.dart';
import 'version_check_service.dart';

final versionCheckServiceProvider = Provider<VersionCheckService>((ref) {
  final dio = ref.watch(dioProvider);
  return VersionCheckService(dio);
});
