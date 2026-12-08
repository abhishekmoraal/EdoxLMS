import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/authentication/models/user_roles.dart';
import '../../../utils/constants/api_constants.dart';
import '../../../utils/exceptions/exception_handler.dart';
import '../supabase_client.dart';

final authenticationRepositoryProvider = Provider<AuthenticationRepository>(
  (ref) => AuthenticationRepository(ref.watch(supabaseClientProvider)),
);

/// -- Login with mobile number + password for owners, staff and Administration. Accounts are Supabase email +
/// password accounts with a made-up email (91XXXXXXXXXX@phone.edoxlms.app), created already confirmed by the
/// phone_auth Edge Function, which also sends and checks OTPs. Old email / Google accounts still sign in with email
/// (the "Old account?" link) and then move to mobile login.
class AuthenticationRepository {
  AuthenticationRepository(this._supabase);

  final SupabaseClient _supabase;

  Session? get currentSession => _supabase.auth.currentSession;
  User? get authUser => _supabase.auth.currentUser;
  Stream<AuthState> get authStateChanges => _supabase.auth.onAuthStateChange;

  /// Where Google sends the user back: this website on web, the app's link on Android / iOS.
  static String get redirectUrl => kIsWeb ? '${Uri.base.origin}${Uri.base.path}' : XApiConstants.authRedirectMobile;

  /// Opens Google's account picker. The session arrives through [authStateChanges] when Google returns (on web the
  /// page reloads). Returns false when the sign-in page could not be opened.
  Future<bool> signInWithGoogle() {
    return _supabase.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirectUrl,
      authScreenLaunchMode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
      queryParams: const {'prompt': 'select_account'},
    );
  }

  /// The made-up email a mobile number signs in with.
  static String phoneLoginEmail(String mobile) => '91${mobile.trim()}@phone.edoxlms.app';

  /// Mobile number + password login (while Administration does not ask for an OTP on sign in). Throws
  /// [AuthException] (`invalid_credentials`).
  Future<void> signInWithMobile(String mobile, String password) async {
    await _supabase.auth.signInWithPassword(email: phoneLoginEmail(mobile), password: password);
  }

  /// "not_found" or "password": whether a mobile number has an ID (public.phone_login_status).
  Future<String> phoneLoginStatus(String mobile) async {
    return await _supabase.rpc('phone_login_status', params: {'p_mobile': mobile.trim()}) as String;
  }

  /// Calls the phone_auth Edge Function. Throws [PhoneAuthRefused] with the server's code and message.
  Future<Map<String, dynamic>> _phoneAuth(String action, Map<String, dynamic> body) async {
    try {
      final response = await _supabase.functions.invoke('phone_auth', body: {'action': action, ...body});
      return (response.data as Map?)?.cast<String, dynamic>() ?? const {};
    } on FunctionException catch (e) {
      final details = e.details is Map ? (e.details as Map) : const {};
      throw PhoneAuthRefused(
        details['code'] as String? ?? 'ERROR',
        details['error'] as String? ?? 'Something went wrong. Please try again.',
        waitSeconds: (details['wait_seconds'] as num?)?.toInt(),
      );
    }
  }

  /// Signs in with the session phone_auth returns (after sign up, OTP sign in or an OTP password reset).
  Future<void> _openSession(Map<String, dynamic> answer) async {
    final session = (answer['session'] as Map?)?.cast<String, dynamic>();
    final refresh = session?['refresh_token'] as String?;
    if (refresh == null) throw const PhoneAuthRefused('SESSION', 'Please sign in with your mobile number.');
    await _supabase.auth.setSession(refresh, accessToken: session?['access_token'] as String?);
  }

  /// True when the server can send OTPs (the MSG91 secrets are set in Supabase).
  Future<bool> otpProviderReady() async => (await _phoneAuth('config', const {}))['otp_ready'] == true;

  /// Sends a 6-digit OTP to the mobile number. [purpose]: signup, signin, reset or migrate.
  Future<void> sendOtp(String mobile, String purpose) => _phoneAuth('send_otp', {'mobile': mobile, 'purpose': purpose});

  /// New ID with name, mobile number and password ([otp] while "Require OTP on sign up" is on); signed in after.
  Future<void> signUpWithMobile({
    required String name,
    required String mobile,
    required String password,
    String? otp,
  }) async {
    await _openSession(
      await _phoneAuth('sign_up', {'name': name, 'mobile': mobile, 'password': password, 'otp': ?otp}),
    );
  }

  /// Sign in with mobile number, password and OTP (while "Require OTP on sign in" is on).
  Future<void> signInWithMobileOtp({required String mobile, required String password, required String otp}) async {
    await _openSession(await _phoneAuth('sign_in', {'mobile': mobile, 'password': password, 'otp': otp}));
  }

  /// "Forgot password" with an OTP: saves the new password and signs in.
  Future<void> resetPasswordWithOtp({required String mobile, required String otp, required String password}) async {
    await _openSession(await _phoneAuth('reset_password', {'mobile': mobile, 'otp': otp, 'password': password}));
  }

  /// Moves the signed-in old email / Google account to mobile login (all its data stays), then refreshes the session
  /// so the app sees the new login.
  Future<void> moveToMobileLogin({required String mobile, required String password, String? otp}) async {
    await _phoneAuth('migrate', {'mobile': mobile, 'password': password, 'otp': ?otp});
    await _supabase.auth.refreshSession();
  }

  /// Email + password login. Throws [AuthException] (e.g. `invalid_credentials`, `email_not_confirmed`).
  Future<void> signInWithPassword(String email, String password) async {
    await _supabase.auth.signInWithPassword(email: email.trim().toLowerCase(), password: password);
  }

  /// New account with email + password. The mobile number goes in the user metadata (the database saves it on the
  /// profile). Supabase emails a verification link that returns to [redirectUrl].
  Future<EmailSignUpResult> signUpWithEmail({
    required String email,
    required String password,
    required String mobile,
  }) async {
    final response = await _supabase.auth.signUp(
      email: email.trim().toLowerCase(),
      password: password,
      emailRedirectTo: redirectUrl,
      data: {'mobile': mobile.trim()},
    );
    // Supabase hides whether an email exists: an existing, verified email comes back as a user with no identities.
    final identities = response.user?.identities;
    return EmailSignUpResult(
      alreadyRegistered: response.user != null && identities != null && identities.isEmpty,
      signedIn: response.session != null,
    );
  }

  /// Sign-up while Administration turned email verification off: the signup_email Edge Function creates the
  /// account already verified (no email). Returns null when done, or the server's code: VERIFY_ON (use [signUpWithEmail]),
  /// ALREADY_REGISTERED, TOO_MANY, WEAK_PASSWORD, BAD_EMAIL, BAD_MOBILE or ERROR (with the message in
  /// [SignUpRefused.message]).
  Future<void> signUpWithoutVerification({
    required String email,
    required String password,
    required String mobile,
  }) async {
    try {
      await _supabase.functions.invoke(
        'signup_email',
        body: {'email': email.trim().toLowerCase(), 'password': password, 'mobile': mobile.trim()},
      );
    } on FunctionException catch (e) {
      final details = e.details is Map ? (e.details as Map) : const {};
      throw SignUpRefused(
        details['code'] as String? ?? 'ERROR',
        details['error'] as String? ?? 'Could not create your ID. Please try again.',
      );
    }
  }

  /// Sends the verification email again.
  Future<void> resendVerification(String email) async {
    await _supabase.auth.resend(type: OtpType.signup, email: email.trim().toLowerCase(), emailRedirectTo: redirectUrl);
  }

  /// Emails a link that opens the "Set new password" screen (on the same phone or browser).
  Future<void> sendPasswordReset(String email) async {
    await _supabase.auth.resetPasswordForEmail(email.trim().toLowerCase(), redirectTo: redirectUrl);
  }

  /// New password for the signed-in account (also after a reset link).
  Future<void> updatePassword(String password) async {
    await _supabase.auth.updateUser(UserAttributes(password: password));
  }

  /// Why an email login failed: not_found, not_verified, no_password (Google only) or password (wrong password).
  Future<String> emailLoginStatus(String email) async {
    return await _supabase.rpc('email_login_status', params: {'p_email': email.trim().toLowerCase()}) as String;
  }

  /// True when the account can sign in with a password (false for Google-only accounts).
  bool get hasPassword =>
      authUser?.identities?.any((i) => i.provider == 'email') ?? authUser?.appMetadata['provider'] == 'email';

  /// Saves the 10-digit mobile number (and the name) of the signed-in account.
  Future<void> saveProfile({required String mobile, String? name}) async {
    await _supabase.rpc('save_my_profile', params: {'p_mobile': mobile, 'p_name': name});
  }

  /// Tells the server which platform this session is (the device limit counts every app together).
  Future<void> registerSession(String platform) async {
    await _supabase.rpc('register_session', params: {'p_platform': platform});
  }

  /// Kept for older servers: the device limit is applied by the database when a session starts.
  Future<int> enforceDeviceLimit() async {
    return (await _supabase.rpc('enforce_device_limit') as num?)?.toInt() ?? 0;
  }

  /// False when a newer login on another device has logged this one out.
  Future<bool> sessionIsActive() async {
    return await _supabase.rpc('session_is_active') as bool? ?? true;
  }

  /// Administration, owned libraries and staff libraries of this account.
  Future<UserRoles> fetchRoles() async {
    final json = await _supabase.rpc('get_my_roles');
    return UserRoles.fromJson((json as Map).cast<String, dynamic>());
  }

  Future<bool> isPlatformAdmin() async {
    return await _supabase.rpc('is_platform_admin') as bool? ?? false;
  }

  Future<void> logout() async {
    await _supabase.auth.signOut(scope: SignOutScope.local);
  }
}

/// -- The phone_auth Edge Function refused (code: BAD_MOBILE, ALREADY_REGISTERED, NOT_FOUND, OTP_WRONG, OTP_EXPIRED,
/// OTP_BLOCKED, OTP_INVALID, WAIT, TOO_MANY, OTP_OFF, OTP_NOT_CONFIGURED, WRONG_PASSWORD, WEAK_PASSWORD, TAKEN ...).
class PhoneAuthRefused implements XAppException {
  const PhoneAuthRefused(this.code, this.message, {this.waitSeconds});

  final String code;

  @override
  final String message;

  /// For WAIT: seconds until a new OTP may be sent.
  final int? waitSeconds;

  @override
  String toString() => message;
}

/// -- The signup_email Edge Function refused a sign-up.
class SignUpRefused implements Exception {
  const SignUpRefused(this.code, this.message);

  final String code, message;
}

/// -- What happened after "Create your ID" with email.
class EmailSignUpResult {
  const EmailSignUpResult({this.alreadyRegistered = false, this.signedIn = false});

  /// The email already has an account (Google or email).
  final bool alreadyRegistered;

  /// Email confirmation is turned off in Supabase, so the account is signed in at once.
  final bool signedIn;
}
