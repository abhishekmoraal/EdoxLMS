import 'package:edoxlms/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

Future<FakeAuthenticationRepository> pumpApp(WidgetTester tester) async {
  final auth = FakeAuthenticationRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: await baseOverrides(auth: auth),
      child: const App(),
    ),
  );
  await tester.pumpAndSettle();
  return auth;
}

void main() {
  testWidgets('start screen shows Admin and a small Administration link', (tester) async {
    await pumpApp(tester);

    expect(find.text('Welcome to EDOX Library'), findsOneWidget);
    expect(find.text('You are Admin'), findsOneWidget);
    expect(find.text('Administration? Click here'), findsOneWidget);
  });

  testWidgets('admin login validates the mobile number', (tester) async {
    final auth = await pumpApp(tester);

    await tester.tap(find.text('You are Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Admin login'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '12345');
    await tester.tap(find.text('Send OTP on WhatsApp'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid 10-digit mobile number.'), findsOneWidget);
    expect(auth.sentTo, isEmpty);
  });

  testWidgets('a valid number sends the OTP and opens the OTP screen', (tester) async {
    final auth = await pumpApp(tester);

    await tester.tap(find.text('You are Admin'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '9876543210');
    await tester.tap(find.text('Send OTP on WhatsApp'));
    await tester.pumpAndSettle();

    expect(auth.sentTo, ['9876543210']);
    expect(find.text('Enter the OTP'), findsOneWidget);
    expect(find.textContaining('+91 98765 43210'), findsOneWidget);

    // Let the resend countdown finish so no timer is left running.
    await tester.pump(const Duration(seconds: 31));
    expect(find.text('Resend OTP'), findsOneWidget);
  });

  testWidgets('Administration link opens the Administration login', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Administration? Click here'));
    await tester.pumpAndSettle();
    expect(find.text('Administration login'), findsOneWidget);
    expect(find.text('Only approved Administration numbers can sign in.'), findsOneWidget);
  });

  testWidgets('signed-out users are sent to the start screen from any page', (tester) async {
    await pumpApp(tester);
    final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig! as dynamic;
    router.go('/home');
    await tester.pumpAndSettle();
    expect(find.text('Welcome to EDOX Library'), findsOneWidget);
  });
}
