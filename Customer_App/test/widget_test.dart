import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/screens/login_screen.dart';
import 'package:restora_customer/services/auth_service.dart';

void main() {
  testWidgets('Login screen renders', (WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthService(),
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    expect(find.text('Restora'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });
}
