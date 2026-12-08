import 'package:edoxlms/app.dart';
import 'package:edoxlms/features/app_control/controllers/app_config_controller.dart';
import 'package:edoxlms/features/app_control/models/app_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

/// [showGoogle]: Administration > Settings > "Show Google Sign-In" (null = settings could not be loaded).
Future<FakeAuthenticationRepository> pumpApp(
  WidgetTester tester, {
  FakeAuthenticationRepository? auth,
  bool? showGoogle,
}) async {
  final repository = auth ?? FakeAuthenticationRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await baseOverrides(auth: repository),
        if (showGoogle != null) appConfigProvider.overrideWith((ref) async => AppConfig(showGoogleSignIn: showGoogle)),
      ],
      child: const App(),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  testWidgets('first open: Guest mode on Home with the demo library, no login wall', (tester) async {
    await pumpApp(tester);

    expect(find.text('Welcome to EDOX Library'), findsNothing); // no start screen first
    expect(find.byKey(const ValueKey('guest_banner')), findsOneWidget);
    expect(find.text('You are in Guest mode. Create your account to start using your library.'), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);
    expect(find.text('Login with mobile number'), findsNothing);
    expect(find.text('Administration? Click here'), findsNothing);
  });

  for (final setting in [true, false, null]) {
    testWidgets('Sign in and Create your ID have no email or Google (Google setting: $setting)', (tester) async {
      await pumpApp(tester, showGoogle: setting);
      await openGuestSignIn(tester);
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.byKey(const ValueKey('auth_email')), findsNothing);
      expect(find.byKey(const ValueKey('auth_mobile')), findsOneWidget);
      expect(find.byKey(const ValueKey('mobile_sign_in')), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(TextButton, 'Create your ID'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Create your ID'));
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.byKey(const ValueKey('auth_email')), findsNothing);
      expect(find.byKey(const ValueKey('mobile_sign_up')), findsOneWidget);
    });
  }

  testWidgets('Sign in: mobile number + password, links to Create your ID and to Login with email', (tester) async {
    await pumpApp(tester);

    await openGuestSignIn(tester);
    expect(find.textContaining('Use your mobile number and password'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Mobile number'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Password'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'OTP'), findsNothing); // OTP is off by default
    expect(find.byKey(const ValueKey('edox_logo')), findsOneWidget);
    expect(find.text('Old account?'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(TextButton, 'Create your ID'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Create your ID'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sign up with your name, mobile number and a password'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Your name'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Mobile number'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Confirm password'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(TextButton, 'Sign in'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.textContaining('One login for library owners'), findsOneWidget);
  });

  testWidgets('Login with email (old accounts) offers Google only when Administration shows it', (tester) async {
    final auth = await pumpApp(tester, showGoogle: true);

    await openGuestSignIn(tester);
    await tester.ensureVisible(find.text('Login with email'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login with email'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth_email')), findsOneWidget);
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(auth.googleSignIns, 1);
  });

  testWidgets('a clear message when Google sign-in cannot be opened', (tester) async {
    final auth = FakeAuthenticationRepository()..googleOpens = false;
    await pumpApp(tester, auth: auth, showGoogle: true);

    await openGuestSignIn(tester);
    await tester.ensureVisible(find.text('Login with email'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login with email'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(find.text('Could not open Google sign-in. Please try again.'), findsOneWidget);
  });

  testWidgets('signed out: library pages open in Guest mode; Administration and setup go Home', (tester) async {
    await pumpApp(tester);
    final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig! as dynamic;
    router.go('/manage/members');
    await tester.pumpAndSettle();
    expect(find.text('Aarav Sharma'), findsWidgets); // demo members
    for (final page in ['/administration', '/onboarding', '/start']) {
      router.go(page);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('guest_banner')), findsOneWidget, reason: page);
      expect(find.text('Welcome to EDOX Library'), findsNothing, reason: page);
    }
  });
}
