import 'package:flutter_app/app/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('App renders login page', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: E2EEChatApp()));
    await tester.pumpAndSettle();

    expect(find.text('E2EE Chat'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
  });
}
