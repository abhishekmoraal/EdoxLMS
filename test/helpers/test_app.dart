import 'dart:async';

import 'package:edoxlms/data/repositories/authentication/authentication_repository.dart';
import 'package:edoxlms/data/repositories/supabase_client.dart';
import 'package:edoxlms/features/dashboard/models/notification_prompt.dart';
import 'package:edoxlms/utils/device/notification_permission.dart';
import 'package:edoxlms/utils/local_storage/storage_utility.dart';
import 'package:edoxlms/utils/notifications/push_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A Supabase client that never connects (no session, no auto refresh).
SupabaseClient testSupabaseClient() => SupabaseClient(
  'http://localhost:54321',
  'test-publishable-key',
  authOptions: const AuthClientOptions(autoRefreshToken: false),
);

/// Login without a server: counts the Google sign-ins that were started and records saved mobile numbers.
class FakeAuthenticationRepository extends AuthenticationRepository {
  FakeAuthenticationRepository() : super(testSupabaseClient());

  int googleSignIns = 0;
  bool googleOpens = true;
  final savedMobiles = <String>[];

  @override
  Future<bool> signInWithGoogle() async {
    googleSignIns++;
    return googleOpens;
  }

  @override
  Future<void> saveProfile({required String mobile, String? name}) async => savedMobiles.add(mobile);

  @override
  Future<void> registerSession(String platform) async {}

  /// Email + password: every call is recorded; set [loginError] / [loginStatus] / [signUpResult] per test.
  final calls = <String>[];
  AuthException? loginError;
  String loginStatus = 'password';
  EmailSignUpResult signUpResult = const EmailSignUpResult();
  AuthException? emailError;

  @override
  Future<void> signInWithPassword(String email, String password) async {
    calls.add('login $email');
    if (loginError != null) throw loginError!;
  }

  @override
  Future<String> emailLoginStatus(String email) async => loginStatus;

  @override
  Future<EmailSignUpResult> signUpWithEmail({
    required String email,
    required String password,
    required String mobile,
  }) async {
    calls.add('signup $email $mobile');
    if (emailError != null) throw emailError!;
    return signUpResult;
  }

  /// The signup_email Edge Function's answer: null = created, otherwise its code (VERIFY_ON, ALREADY_REGISTERED ...).
  String? noVerifyRefusal;

  @override
  Future<void> signUpWithoutVerification({
    required String email,
    required String password,
    required String mobile,
  }) async {
    calls.add('signup-no-verify $email $mobile');
    if (noVerifyRefusal != null) throw SignUpRefused(noVerifyRefusal!, 'Refused: $noVerifyRefusal');
  }

  @override
  Future<void> resendVerification(String email) async {
    calls.add('resend $email');
    if (emailError != null) throw emailError!;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    calls.add('reset $email');
    if (emailError != null) throw emailError!;
  }

  @override
  Future<void> updatePassword(String password) async => calls.add('password $password');

  bool fakeHasPassword = true;

  @override
  bool get hasPassword => fakeHasPassword;

  /// Mobile login: recorded in [calls] too. [mobileLoginError] / [mobileStatus] for sign in, [phoneRefusal] for the
  /// phone_auth Edge Function (its code), [otpReady] for "MSG91 is set up".
  AuthException? mobileLoginError;
  String mobileStatus = 'password';
  String? phoneRefusal;
  bool otpReady = true;

  void _refuse() {
    if (phoneRefusal != null) throw PhoneAuthRefused(phoneRefusal!, 'Refused: $phoneRefusal');
  }

  @override
  Future<void> signInWithMobile(String mobile, String password) async {
    calls.add('mobile-login $mobile');
    if (mobileLoginError != null) throw mobileLoginError!;
  }

  @override
  Future<String> phoneLoginStatus(String mobile) async => mobileStatus;

  @override
  Future<bool> otpProviderReady() async => otpReady;

  @override
  Future<void> sendOtp(String mobile, String purpose) async {
    calls.add('otp $mobile $purpose');
    _refuse();
  }

  @override
  Future<void> signUpWithMobile({
    required String name,
    required String mobile,
    required String password,
    String? otp,
  }) async {
    calls.add('mobile-signup $name $mobile${otp == null ? '' : ' otp $otp'}');
    _refuse();
  }

  @override
  Future<void> signInWithMobileOtp({required String mobile, required String password, required String otp}) async {
    calls.add('mobile-login-otp $mobile $otp');
    _refuse();
  }

  @override
  Future<void> resetPasswordWithOtp({required String mobile, required String otp, required String password}) async {
    calls.add('reset-otp $mobile $otp');
    _refuse();
  }

  @override
  Future<void> moveToMobileLogin({required String mobile, required String password, String? otp}) async {
    calls.add('move $mobile${otp == null ? '' : ' otp $otp'}');
    _refuse();
  }
}

/// Overrides every app needs in tests: device storage and Supabase.
Future<List<Override>> baseOverrides({
  AuthenticationRepository? auth,
  XNotificationPermission? notificationPermission,
  XPushMessaging? pushMessaging,
  SupabaseClient? supabase,
}) async {
  SharedPreferences.setMockInitialValues({});
  final localStorage = await SharedPreferences.getInstance();
  return [
    localStorageProvider.overrideWithValue(localStorage),
    supabaseClientProvider.overrideWithValue(supabase ?? testSupabaseClient()),
    authenticationRepositoryProvider.overrideWithValue(auth ?? FakeAuthenticationRepository()),
    // No notification plugins in tests: "not supported" unless a test says otherwise.
    notificationPermissionProvider.overrideWithValue(
      notificationPermission ?? FakeNotificationPermission(XNotificationStatus.unsupported),
    ),
    pushMessagingProvider.overrideWithValue(pushMessaging ?? FakePushMessaging()),
  ];
}

/// The system notification permission without a phone: [current] is the status; [request] answers [answer].
class FakeNotificationPermission implements XNotificationPermission {
  FakeNotificationPermission(this.current, {this.answer = XNotificationStatus.granted});

  XNotificationStatus current;
  XNotificationStatus answer;
  int requests = 0;
  int settingsOpened = 0;

  @override
  Future<XNotificationStatus> status() async => current;

  @override
  Future<XNotificationStatus> request() async {
    requests++;
    return current = answer;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

/// Firebase messaging without Firebase: [configured] false = push off.
class FakePushMessaging implements XPushMessaging {
  FakePushMessaging({this.configured = true, this.deviceToken = 'fcm-token-0123456789abcdef'});

  bool configured;
  String? deviceToken;
  XPushMessage? initial;
  int deleted = 0;
  final shown = <XPushMessage>[];
  final refresh = StreamController<String>.broadcast();
  final foreground = StreamController<XPushMessage>.broadcast();
  final opened = StreamController<XPushMessage>.broadcast();

  @override
  Future<bool> init() async => configured;

  @override
  Future<String?> token() async => deviceToken;

  @override
  Stream<String> get onTokenRefresh => refresh.stream;

  @override
  Stream<XPushMessage> get onForeground => foreground.stream;

  @override
  Stream<XPushMessage> get onOpened => opened.stream;

  @override
  Future<XPushMessage?> initialMessage() async => initial;

  @override
  Future<bool> showForeground(XPushMessage message) async {
    shown.add(message);
    return true;
  }

  @override
  Future<void> deleteToken() async => deleted++;
}

/// Pumps a single screen inside a MaterialApp with the given overrides.
Future<void> pumpScreen(WidgetTester tester, Widget screen, List<Override> overrides) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

/// Guest mode (the app opens without an account): the Settings card's "Sign in".
Future<void> openGuestSignIn(WidgetTester tester) async {
  await tester.tap(find.text('Settings').last);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const ValueKey('guest_settings_sign_in')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('guest_settings_sign_in')));
  await tester.pumpAndSettle();
}

/// Guest mode: the banner's "Get started" (Create your ID).
Future<void> openGuestSignUp(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('guest_get_started')));
  await tester.pumpAndSettle();
}
