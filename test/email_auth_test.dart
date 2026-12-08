import 'package:edoxlms/app.dart';
import 'package:edoxlms/features/app_control/controllers/app_config_controller.dart';
import 'package:edoxlms/features/app_control/models/app_config.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/authentication/controllers/auth_errors.dart';
import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/authentication/screens/check_email/check_email.dart';
import 'package:edoxlms/features/authentication/screens/password/password_screens.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/routes/app_router.dart';
import 'package:edoxlms/routes/routes.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:edoxlms/utils/validators/validation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/test_app.dart';

const invalid = AuthApiException('Invalid login credentials', statusCode: '400', code: 'invalid_credentials');

/// [config]: the Administration settings the app reads (default: could not be loaded = safe defaults).
Future<FakeAuthenticationRepository> pumpApp(
  WidgetTester tester, {
  FakeAuthenticationRepository? auth,
  AppConfig? config,
}) async {
  tester.view
    ..physicalSize = const Size(420, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repository = auth ?? FakeAuthenticationRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await baseOverrides(auth: repository),
        if (config != null) appConfigProvider.overrideWith((ref) async => config),
      ],
      child: const App(),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

/// Old accounts: Sign in > "Old account? Login with email".
Future<void> openSignIn(WidgetTester tester) async {
  await openGuestSignIn(tester);
  await tester.ensureVisible(find.text('Login with email'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Login with email'));
  await tester.pumpAndSettle();
}

Future<void> signIn(WidgetTester tester, String email, String password) async {
  await tester.enterText(find.byKey(const ValueKey('auth_email')), email);
  await tester.enterText(find.byKey(const ValueKey('auth_password')), password);
  await tester.tap(find.byKey(const ValueKey('email_sign_in')));
  await tester.pumpAndSettle();
}

void main() {
  group('Rules and messages', () {
    test('password strength: 8+ characters, upper and lower case letters and a number', () {
      expect(XValidator.validatePassword(''), 'Password is required.');
      expect(XValidator.validatePassword('abc'), contains('at least 8 characters'));
      expect(XValidator.validatePassword('abcdefgh'), 'Password needs an upper case letter, a number.');
      expect(XValidator.validatePassword('Library2026'), isNull);
      expect(XValidator.passwordStrength(''), 0);
      expect(XValidator.passwordStrength('abc'), 1);
      expect(XValidator.passwordStrength('Abcdefgh'), 2);
      expect(XValidator.passwordStrength('Abcdefg1'), 3);
      expect(XValidator.passwordStrength('Abcdefg1!'), 4);
      expect(XValidator.validateConfirmPassword('Library2026', 'Library2027'), 'Passwords do not match.');
      expect(XValidator.validateConfirmPassword('Library2026', 'Library2026'), isNull);
    });

    test('clear reasons for a failed email login', () {
      expect(XAuthErrors.forStatus('not_found'), XAuthErrors.notFound);
      expect(XAuthErrors.forStatus('not_verified'), XAuthErrors.notVerified);
      expect(XAuthErrors.forStatus('no_password'), XAuthErrors.googleOnly);
      expect(XAuthErrors.forStatus('password'), XAuthErrors.wrongPassword);
      const exists = AuthApiException('User already registered', statusCode: '422', code: 'user_already_exists');
      expect(XAuthErrors.message(exists), XAuthErrors.alreadyRegistered);
      const rate = AuthApiException('rate', statusCode: '429', code: 'over_email_send_rate_limit');
      expect(XAuthErrors.message(rate), XAuthErrors.tooManyEmails);
      expect(
        XAuthErrors.message(AuthException('Code verifier could not be found in local storage.')),
        XAuthErrors.linkProblem,
      );
    });
  });

  group('Old account: Login with email', () {
    for (final (status, message) in [
      ('password', 'Wrong password. Try again, or use "Forgot password?".'),
      ('not_found', 'No account with this email. Tap "Create your ID" to sign up.'),
      ('no_password', XAuthErrors.googleOnly),
    ]) {
      testWidgets('a failed login says why: $status', (tester) async {
        final auth = FakeAuthenticationRepository()
          ..loginError = invalid
          ..loginStatus = status;
        await pumpApp(tester, auth: auth);
        await openSignIn(tester);
        await signIn(tester, 'Priya@Gmail.com', 'Secret123');
        expect(auth.calls, ['login Priya@Gmail.com']);
        expect(find.text(message), findsOneWidget);
      });
    }

    testWidgets('an unverified email opens "Check your email" with Resend', (tester) async {
      final auth = FakeAuthenticationRepository()
        ..loginError = const AuthApiException('Email not confirmed', statusCode: '400', code: 'email_not_confirmed');
      await pumpApp(tester, auth: auth);
      await openSignIn(tester);
      await signIn(tester, 'priya@gmail.com', 'Secret123');
      expect(find.text('Check your email'), findsOneWidget);
      expect(find.textContaining('We sent a link to priya@gmail.com. Open it to verify your email.'), findsOneWidget);
      // After the first 60-second wait, resend; then the wait starts again.
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('resend_email')));
      await tester.pump();
      await tester.pump();
      expect(auth.calls.last, 'resend priya@gmail.com');
      expect(find.text('Resend in 60 s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Resend in 59 s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
    });

    testWidgets('empty fields are refused before calling the server', (tester) async {
      final auth = await pumpApp(tester);
      await openSignIn(tester);
      await tester.tap(find.byKey(const ValueKey('email_sign_in')));
      await tester.pumpAndSettle();
      expect(find.text('Email is required.'), findsOneWidget);
      expect(find.text('Password is required.'), findsOneWidget);
      expect(auth.calls, isEmpty);
    });

    testWidgets('Forgot password sends the reset link and opens "Check your email"', (tester) async {
      final auth = await pumpApp(tester);
      await openSignIn(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('auth_email')), 'Priya@gmail.com ');
      await tester.tap(find.byKey(const ValueKey('send_reset')));
      await tester.pumpAndSettle();
      expect(auth.calls, ['reset priya@gmail.com']);
      expect(find.textContaining('Open it to set a new password.'), findsOneWidget);
    });
  });

  group('Administration: "Require email verification on sign up"', () {
    test('settings from the server; safe defaults when missing', () {
      expect(AppConfig.fromJson(const {}).requireEmailVerification, isTrue);
      expect(AppConfig.fromJson(const {}).showGoogleSignIn, isFalse);
      expect(AppConfig.fallback.showGoogleSignIn, isFalse);
      final c = AppConfig.fromJson(const {'auth_require_email_verification': false, 'auth_show_google': true});
      expect(c.requireEmailVerification, isFalse);
      expect(c.showGoogleSignIn, isTrue);
    });
  });

  group('Password links and Settings', () {
    final refProbe = Provider<Ref>((ref) => ref);

    test('a reset link opens "Set a new password" before anything else', () async {
      final c = ProviderContainer(
        overrides: [
          ...await baseOverrides(),
          currentUserIdProvider.overrideWithValue('u1'),
          myRolesProvider.overrideWith(
            (ref) async => const UserRoles(
              owned: [RoleLibrary(id: 'a', name: 'A')],
            ),
          ),
          myLibrariesProvider.overrideWith((ref) async => const []),
          appConfigProvider.overrideWith((ref) async => const AppConfig()),
          updateRequiredProvider.overrideWithValue(false),
        ],
      );
      addTearDown(c.dispose);
      await c.read(myRolesProvider.future);
      c.read(passwordRecoveryProvider.notifier).start();
      expect(appRedirect(c.read(refProbe), XRoutes.home), XRoutes.resetPassword);
      expect(appRedirect(c.read(refProbe), XRoutes.resetPassword), isNull);
      c.read(passwordRecoveryProvider.notifier).done();
      expect(appRedirect(c.read(refProbe), XRoutes.resetPassword), isNot(XRoutes.resetPassword));
      // Change password opens in any role.
      expect(appRedirect(c.read(refProbe), XRoutes.changePassword), isNull);
    });

    testWidgets('Set a new password checks strength and saves', (tester) async {
      final auth = FakeAuthenticationRepository();
      await pumpScreen(tester, const ResetPasswordScreen(), [...await baseOverrides(auth: auth)]);
      await tester.enterText(find.byKey(const ValueKey('new_password')), 'short');
      await tester.enterText(find.byKey(const ValueKey('confirm_new_password')), 'short');
      await tester.tap(find.byKey(const ValueKey('save_password')));
      await tester.pumpAndSettle();
      expect(auth.calls, isEmpty);
      await tester.enterText(find.byKey(const ValueKey('new_password')), 'Library2026');
      await tester.enterText(find.byKey(const ValueKey('confirm_new_password')), 'Library2026');
      await tester.tap(find.byKey(const ValueKey('save_password')));
      await tester.pumpAndSettle();
      expect(auth.calls, ['password Library2026']);
    });

    testWidgets('a Google-only account can set a password from Settings', (tester) async {
      final auth = FakeAuthenticationRepository()..fakeHasPassword = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await baseOverrides(auth: auth),
            myRolesProvider.overrideWith((ref) async => UserRoles.none),
          ],
          child: MaterialApp(scaffoldMessengerKey: XLoaders.messengerKey, home: const ChangePasswordScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Set a password'), findsWidgets);
      expect(find.textContaining('You sign in with Google'), findsOneWidget);
    });

    testWidgets('check email page opened without an email asks for it before resending', (tester) async {
      final auth = FakeAuthenticationRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [...await baseOverrides(auth: auth)],
          child: MaterialApp(
            scaffoldMessengerKey: XLoaders.messengerKey,
            home: const CheckEmailScreen(args: CheckEmailArgs(reset: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('resend_email')));
      await tester.pumpAndSettle();
      expect(find.text('Email is required.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('auth_email')), 'priya@gmail.com');
      await tester.tap(find.byKey(const ValueKey('resend_email')));
      await tester.pumpAndSettle();
      expect(auth.calls, ['reset priya@gmail.com']);
      await tester.pump(const Duration(seconds: 61));
    });
  });
}
