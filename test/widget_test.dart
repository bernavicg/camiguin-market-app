import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:camiguin_market/screens/login_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Login screen signs in or creates an account', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.pumpAndSettle();

    // Sign-in mode: heading + submit button.
    expect(find.text('Sign in'), findsNWidgets(2));
    expect(find.text('New here? Create account'), findsOneWidget);

    // Switch to create-account mode.
    await tester.tap(find.text('New here? Create account'));
    await tester.pumpAndSettle();

    expect(find.text('Create account'), findsNWidgets(2));
    expect(find.text('Already have an account? Sign in'), findsOneWidget);
  });
}
