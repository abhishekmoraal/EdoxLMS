import 'package:edoxlms/app.dart';
import 'package:edoxlms/data/repositories/authentication/authentication_repository.dart';
import 'package:edoxlms/features/app_control/controllers/app_config_controller.dart';
import 'package:edoxlms/features/app_control/models/app_config.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/authentication/controllers/auth_errors.dart';
import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/authentication/screens/password/password_screens.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/routes/app_router.dart';
import 'package:edoxlms/routes/routes.dart';
import 'package:edoxlms/utils/constants/text_strings.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/test_app.dart';

const invalid = AuthApiException('Invalid login credentials', statusCode: '400', code: 'invalid_credentials');

Future<FakeAuthenticationRepository> pumpApp(
  WidgetTester tester, {
  FakeAuthenticationRepository? auth,
  AppConfig config = const AppConfig(),
}) async {
  tester.view
    ..physicalSize = const Size(420, 1800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repository = auth ?? FakeAuthenticationRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await baseOverrides(auth: repository),
        appConfigProvider.overrideWith((ref) async => config),
      ],
      child: const App(),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

/// Lets the OTP "Resend in 30s" countdown finish (no timer left at the end of a test).
Future<void> endCountdown(WidgetTester tester) => tester.pump(const Duration(seconds: 31));

void main() {
  group('Rules', () {
    test('the login email is made up from the mobile number', () {
      expect(AuthenticationRepository.phoneLoginEmail('9876543210'), '919876543210@phone.edoxlms.app');
    });

    test('Administration > Settings > Login: both OTP switches are off by default', () {
      expect(AppConfig.fromJson(const {}).otpOnSignUp, isFalse);
      expect(AppConfig.fromJson(const {}).otpOnSignIn, isFalse);
      expect(AppConfig.fallback.otpEnabled, isFalse);
      final c = AppConfig.fromJson(const {'auth_otp_signup': true, 'auth_otp_signin': false});
      expect(c.otpOnSignUp, isTrue);
      expect(c.otpOnSignIn, isFalse);
      expect(c.otpEnabled, isTrue);
    });

    test('roles: an old email account must move to mobile login; phone accounts have their mobile', () {
      final old = UserRoles.fromJson(const {'needs_phone_login': true, 'email': 'priya@gmail.com', 'mobile': null});
      expect(old.needsPhoneLogin, isTrue);
      final phone = UserRoles.fromJson(const {'needs_phone_login': false, 'mobile': '9876543210'});
      expect(phone.needsPhoneLogin, isFalse);
      expect(phone.mobile, '9876543210');
    });
  });

  group('Sign in with mobile number', () {
    testWidgets('mobile + password signs in; empty fields are refused first', (tester) async {
      final auth = await pumpApp(tester);
      await openGuestSignIn(tester);
      await tapKey(tester, 'mobile_sign_in');
      expect(find.text('Mobile number is required.'), findsOneWidget);
      expect(find.text('Password is required.'), findsOneWidget);
      expect(auth.calls, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('auth_mobile')), '9876543210');
      await tester.enterText(find.byKey(const ValueKey('auth_password')), 'Library2026');
      await tapKey(tester, 'mobile_sign_in');
      expect(auth.calls, ['mobile-login 9876543210']);
    });

    for (final (status, message) in [
      ('not_found', XAuthErrors.mobileNotFound),
      ('password', XAuthErrors.mobileWrongPassword),
    ]) {
      testWidgets('a failed sign in says why: $status', (tester) async {
        final auth = FakeAuthenticationRepository()
          ..mobileLoginError = invalid
          ..mobileStatus = status;
        await pumpApp(tester, auth: auth);
        await openGuestSignIn(tester);
        await tester.enterText(find.byKey(const ValueKey('auth_mobile')), '9876543210');
        await tester.enterText(find.byKey(const ValueKey('auth_password')), 'Library2026');
        await tapKey(tester, 'mobile_sign_in');
        expect(find.text(message), findsOneWidget);
      });
    }

    testWidgets('"Require OTP on sign in": the OTP field, Send OTP with a 30 s wait, then sign in with the OTP', (
      tester,
    ) async {
      final auth = await pumpApp(tester, config: const AppConfig(otpOnSignIn: true));
      await openGuestSignIn(tester);
      expect(find.byKey(const ValueKey('auth_otp')), findsOneWidget);

      // No valid mobile number yet: nothing is sent.
      await tapKey(tester, 'send_otp');
      expect(auth.calls, isEmpty);
      expect(find.text('Mobile number is required.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('auth_mobile')), '9876543210');
      await tapKey(tester, 'send_otp');
      expect(auth.calls, ['otp 9876543210 signin']);
      expect(find.text('Resend in 30s'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('auth_otp')), '123456');
      await tester.enterText(find.byKey(const ValueKey('auth_password')), 'Library2026');
      await tapKey(tester, 'mobile_sign_in');
      expect(auth.calls.last, 'mobile-login-otp 9876543210 123456');
      await endCountdown(tester);
    });

    testWidgets('OTP off: no OTP field', (tester) async {
      await pumpApp(tester);
      await openGuestSignIn(tester);
      expect(find.byKey(const ValueKey('auth_otp')), findsNothing);
    });
  });

  group('Create your ID', () {
    Future<void> fill(WidgetTester tester, {String? otp, bool open = true}) async {
      if (open) await openGuestSignUp(tester);
      await tester.enterText(find.byKey(const ValueKey('signup_name')), 'Priya');
      await tester.enterText(find.byKey(const ValueKey('signup_mobile')), '9876543210');
      if (otp != null) await tester.enterText(find.byKey(const ValueKey('auth_otp')), otp);
      await tester.enterText(find.byKey(const ValueKey('signup_password')), 'Library2026');
      await tester.enterText(find.byKey(const ValueKey('signup_confirm')), 'Library2026');
      await tester.pumpAndSettle();
      await tapKey(tester, 'mobile_sign_up');
    }

    testWidgets('name, mobile number, password and confirm; no OTP while it is off', (tester) async {
      final auth = await pumpApp(tester);
      await openGuestSignUp(tester);
      expect(find.byKey(const ValueKey('auth_otp')), findsNothing);
      await tapKey(tester, 'mobile_sign_up');
      expect(find.text('Your name is required.'), findsOneWidget);
      expect(find.text('Mobile number is required.'), findsOneWidget);
      expect(auth.calls, isEmpty);
      await tester.enterText(find.byKey(const ValueKey('signup_mobile')), '12345');
      await tapKey(tester, 'mobile_sign_up');
      expect(find.text('Enter a valid 10-digit mobile number.'), findsOneWidget);

      await fill(tester, open: false);
      expect(auth.calls, ['mobile-signup Priya 9876543210']);
    });

    testWidgets('weak password and mismatched confirm are refused', (tester) async {
      final auth = await pumpApp(tester);
      await openGuestSignUp(tester);
      await tester.enterText(find.byKey(const ValueKey('signup_password')), 'abcdefgh');
      await tester.enterText(find.byKey(const ValueKey('signup_confirm')), 'abcdefgx');
      await tester.pumpAndSettle();
      await tapKey(tester, 'mobile_sign_up');
      expect(find.text('Password needs an upper case letter, a number.'), findsOneWidget);
      expect(find.text('Passwords do not match.'), findsOneWidget);
      expect(auth.calls, isEmpty);
    });

    testWidgets('"Require OTP on sign up": the OTP is sent and checked with the new ID', (tester) async {
      final auth = await pumpApp(tester, config: const AppConfig(otpOnSignUp: true));
      await openGuestSignUp(tester);
      await tester.enterText(find.byKey(const ValueKey('signup_mobile')), '9876543210');
      await tapKey(tester, 'send_otp');
      expect(auth.calls, ['otp 9876543210 signup']);
      await fill(tester, otp: '654321', open: false);
      expect(auth.calls.last, 'mobile-signup Priya 9876543210 otp 654321');
      await endCountdown(tester);
    });

    testWidgets('a number that is already registered gets the server message', (tester) async {
      final auth = FakeAuthenticationRepository()..phoneRefusal = 'ALREADY_REGISTERED';
      await pumpApp(tester, auth: auth);
      await fill(tester);
      expect(find.text('Refused: ALREADY_REGISTERED'), findsOneWidget);
    });
  });

  group('Forgot password', () {
    Future<void> openForgot(WidgetTester tester) async {
      await openGuestSignIn(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
    }

    for (final (label, config, ready) in [
      ('OTP is off', const AppConfig(), true),
      ('OTP is on but MSG91 is not set up', const AppConfig(otpOnSignIn: true), false),
    ]) {
      testWidgets('$label: contact support', (tester) async {
        final auth = FakeAuthenticationRepository()..otpReady = ready;
        await pumpApp(tester, auth: auth, config: config);
        await openForgot(tester);
        expect(find.byKey(const ValueKey('reset_contact_support')), findsOneWidget);
        expect(find.text(XTexts.forgotPasswordSupport), findsOneWidget);
        expect(find.byKey(const ValueKey('reset_with_otp')), findsNothing);
      });
    }

    testWidgets('OTP on: mobile, OTP and the new password', (tester) async {
      final auth = await pumpApp(tester, config: const AppConfig(otpOnSignUp: true));
      await openForgot(tester);
      expect(find.byKey(const ValueKey('reset_contact_support')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('auth_mobile')), '9876543210');
      await tapKey(tester, 'send_otp');
      expect(auth.calls, ['otp 9876543210 reset']);
      await tester.enterText(find.byKey(const ValueKey('auth_otp')), '111222');
      await tester.enterText(find.byKey(const ValueKey('new_password')), 'Library2027');
      await tester.enterText(find.byKey(const ValueKey('confirm_new_password')), 'Library2027');
      await tester.pumpAndSettle();
      await tapKey(tester, 'reset_with_otp');
      expect(auth.calls.last, 'reset-otp 9876543210 111222');
      await endCountdown(tester);
    });
  });

  group('Old email accounts move to mobile login', () {
    final refProbe = Provider<Ref>((ref) => ref);

    Future<ProviderContainer> container(UserRoles roles) async {
      final c = ProviderContainer(
        overrides: [
          ...await baseOverrides(),
          currentUserIdProvider.overrideWithValue('u1'),
          myRolesProvider.overrideWith((ref) async => roles),
          myLibrariesProvider.overrideWith((ref) async => const []),
          appConfigProvider.overrideWith((ref) async => const AppConfig()),
          updateRequiredProvider.overrideWithValue(false),
        ],
      );
      addTearDown(c.dispose);
      await c.read(myRolesProvider.future);
      await c.read(myLibrariesProvider.future);
      await c.read(appConfigProvider.future);
      return c;
    }

    test('after "Login with email" the app opens "Move to mobile login" first (even for Administration)', () async {
      final c = await container(
        const UserRoles(isAdmin: true, needsPhoneLogin: true, needsMobile: true, email: 'priya@gmail.com'),
      );
      String? go(String location) => appRedirect(c.read(refProbe), location);
      expect(go(XRoutes.administration), XRoutes.moveToMobile);
      expect(go(XRoutes.home), XRoutes.moveToMobile);
      expect(go(XRoutes.moveToMobile), isNull);
    });

    test('moved accounts never see the screen again', () async {
      final c = await container(const UserRoles(isAdmin: true, mobile: '9876543210'));
      expect(appRedirect(c.read(refProbe), XRoutes.moveToMobile), XRoutes.start);
    });

    test('"Login with email" is open to signed-out users', () {
      expect(XRoutes.publicRoutes, containsAll([XRoutes.emailLogin, XRoutes.emailForgotPassword]));
    });

    for (final otp in [false, true]) {
      testWidgets('the screen saves mobile number and password${otp ? ' with the OTP' : ''}', (tester) async {
        tester.view
          ..physicalSize = const Size(420, 1800)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final auth = FakeAuthenticationRepository();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...await baseOverrides(auth: auth),
              myRolesProvider.overrideWith(
                (ref) async => const UserRoles(needsPhoneLogin: true, email: 'priya@gmail.com', mobile: '9876543210'),
              ),
              appConfigProvider.overrideWith((ref) async => AppConfig(otpOnSignIn: otp)),
            ],
            child: MaterialApp(scaffoldMessengerKey: XLoaders.messengerKey, home: const MoveToMobileScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('priya@gmail.com'), findsOneWidget);
        // The profile's mobile number is filled in.
        expect(tester.widget<TextFormField>(find.byKey(const ValueKey('move_mobile'))).controller!.text, '9876543210');
        expect(find.byKey(const ValueKey('auth_otp')), otp ? findsOneWidget : findsNothing);
        if (otp) {
          await tapKey(tester, 'send_otp');
          expect(auth.calls, ['otp 9876543210 migrate']);
          await tester.enterText(find.byKey(const ValueKey('auth_otp')), '777888');
        }
        await tester.enterText(find.byKey(const ValueKey('new_password')), 'Library2026');
        await tester.enterText(find.byKey(const ValueKey('confirm_new_password')), 'Library2026');
        await tester.pumpAndSettle();
        await tapKey(tester, 'move_to_mobile');
        expect(auth.calls.last, otp ? 'move 9876543210 otp 777888' : 'move 9876543210');
        await endCountdown(tester);
      });
    }
  });
}
