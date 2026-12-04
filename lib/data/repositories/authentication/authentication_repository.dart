import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/authentication/models/user_roles.dart';
import '../../../utils/constants/api_constants.dart';
import '../supabase_client.dart';

final authenticationRepositoryProvider = Provider<AuthenticationRepository>(
  (ref) => AuthenticationRepository(ref.watch(supabaseClientProvider)),
);

/// -- Login with Google (Supabase Auth, Google provider) for owners, staff and Administration. New accounts add their
/// mobile number once (public.save_my_profile).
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
