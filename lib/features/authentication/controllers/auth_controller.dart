import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/repositories/authentication/authentication_repository.dart';
import '../../../data/repositories/guest/demo_data.dart';
import '../../../data/repositories/guest/guest_mode.dart';
import '../../../utils/exceptions/exception_handler.dart';
import '../../../utils/local_storage/storage_utility.dart';
import '../../../utils/popups/loaders.dart';
import '../../app_control/controllers/app_config_controller.dart';
import '../../app_control/models/app_config.dart';
import '../../dashboard/controllers/push_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../models/user_roles.dart';
import 'auth_errors.dart';

/// -- The current Supabase session, updated on sign in / sign out / token refresh.
final authSessionProvider = NotifierProvider<AuthSessionController, Session?>(AuthSessionController.new);

class AuthSessionController extends Notifier<Session?> {
  @override
  Session? build() {
    final repository = ref.watch(authenticationRepositoryProvider);
    final subscription = repository.authStateChanges.listen(
      (data) {
        state = data.session;
        // A new login (Google, email, or a verify / reset link): label this device in the session list (the device
        // limit is applied by the database).
        if (data.event == AuthChangeEvent.signedIn || data.event == AuthChangeEvent.passwordRecovery) {
          repository.registerSession(XPlatform.current).catchError((_) {});
        }
      },
      // A cancelled Google sign-in, or a verify / reset link that could not be used (expired, or opened on another
      // device), comes back as an error on this stream. The user stays signed out and sees why.
      onError: (Object error) {
        if (error is AuthException && error.code != 'access_denied') {
          XLoaders.errorSnackBar(title: 'Sign-in link', message: XAuthErrors.message(error));
        }
      },
    );
    ref.onDispose(subscription.cancel);
    return repository.currentSession;
  }
}

/// -- True after a password reset link was opened: the app shows "Set new password" until it is saved.
final passwordRecoveryProvider = NotifierProvider<PasswordRecoveryController, bool>(PasswordRecoveryController.new);

class PasswordRecoveryController extends Notifier<bool> {
  @override
  bool build() {
    final subscription = ref.watch(authenticationRepositoryProvider).authStateChanges.listen((data) {
      if (data.event == AuthChangeEvent.passwordRecovery) state = true;
      if (data.event == AuthChangeEvent.signedOut) state = false;
    }, onError: (Object _) {});
    ref.onDispose(subscription.cancel);
    return false;
  }

  void start() => state = true;

  void done() => state = false;
}

/// -- Signed-in user id (changes only on sign in / sign out, not on token refresh).
final currentUserIdProvider = Provider<String?>((ref) => ref.watch(authSessionProvider.select((s) => s?.user.id)));

/// -- Everything this account can open: Administration, owned libraries, staff libraries (one login for everyone).
final myRolesProvider = FutureProvider<UserRoles>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  // Guest mode: the demo library only (nothing is read from Supabase).
  if (userId == null) return ref.watch(guestModeProvider) ? XDemoData.roles : UserRoles.none;
  return ref.watch(authenticationRepositoryProvider).fetchRoles();
});

/// -- The role chosen in the role picker (`administration` or `library:<id>`), remembered on this device so the
/// same role opens directly next time.
final activeRoleProvider = NotifierProvider<ActiveRoleController, String?>(ActiveRoleController.new);

class ActiveRoleController extends Notifier<String?> {
  static const _storageKey = 'active_role';

  @override
  String? build() => ref.watch(localStorageProvider).getString(_storageKey);

  Future<void> select(String key) async {
    state = key;
    await ref.read(localStorageProvider).setString(_storageKey, key);
  }

  Future<void> openLibrary(String libraryId) => select('library:$libraryId');

  Future<void> openAdministration() => select(AppRole.administrationKey);
}

/// -- The role that is open: the remembered one if this number still has it, the only role when there is just one,
/// otherwise null (the role picker is shown). Null while the roles load.
final resolvedRoleProvider = Provider<AppRole?>((ref) {
  final roles = ref.watch(myRolesProvider).value;
  if (roles == null) return null;
  final saved = roles.find(ref.watch(activeRoleProvider));
  if (saved != null) return saved;
  final all = roles.all;
  return all.length == 1 ? all.single : null;
});

/// -- True when the Administration app is open.
final inAdministrationProvider = Provider<bool>((ref) => ref.watch(resolvedRoleProvider)?.isAdministration ?? false);

/// -- True when the signed-in number is in platform_admins.
final isPlatformAdminProvider = FutureProvider<bool>((ref) async => (await ref.watch(myRolesProvider.future)).isAdmin);

/// -- True when OTPs can be sent (an OTP setting is on and MSG91 is set up): "Forgot password" then resets with an
/// OTP, otherwise it shows the support contact.
final otpResetAvailableProvider = FutureProvider.autoDispose<bool>((ref) async {
  final config = await ref.watch(appConfigProvider.future);
  if (!config.otpEnabled) return false;
  return ref.read(authControllerProvider).otpProviderReady();
});

final authControllerProvider = Provider<AuthController>(AuthController.new);

class AuthController {
  AuthController(this._ref);

  final Ref _ref;

  AuthenticationRepository get _repository => _ref.read(authenticationRepositoryProvider);

  static const couldNotOpenGoogle = 'Could not open Google sign-in. Please try again.';

  /// The name on the Google account (pre-fills "Your name").
  String? get googleName {
    final data = _repository.authUser?.userMetadata;
    final name = (data?['full_name'] ?? data?['name']) as String?;
    return name?.trim().isEmpty ?? true ? null : name!.trim();
  }

  /// -- Sign in (or sign up) with Google: one login for owners, staff and Administration. The app opens the right
  /// role when Google sends the user back.
  Future<void> signInWithGoogle() async {
    final bool opened;
    try {
      opened = await _repository.signInWithGoogle();
    } on AuthException {
      throw couldNotOpenGoogle;
    } catch (e) {
      final message = XExceptionHandler.message(e);
      throw message.startsWith('No connection') ? message : couldNotOpenGoogle;
    }
    if (!opened) throw couldNotOpenGoogle;
  }

  /// -- Sign in with mobile number + password (and the OTP while Administration asks for one on sign in).
  Future<void> signInWithMobile(String mobile, String password, {String? otp}) async {
    final config = _ref.read(appConfigProvider).value ?? AppConfig.fallback;
    if (config.otpOnSignIn) {
      await _repository.signInWithMobileOtp(mobile: mobile.trim(), password: password, otp: (otp ?? '').trim());
      return;
    }
    try {
      await _repository.signInWithMobile(mobile, password);
    } on AuthException catch (e) {
      // Administration turned "Require OTP on sign in" on meanwhile: show the OTP field.
      if (e.message.contains('OTP_REQUIRED')) {
        _ref.invalidate(appConfigProvider);
        throw XAuthErrors.otpNeeded;
      }
      if (e.code == 'invalid_credentials') {
        throw await _mobileStatus(mobile) == 'not_found' ? XAuthErrors.mobileNotFound : XAuthErrors.mobileWrongPassword;
      }
      throw XAuthErrors.message(e);
    }
  }

  Future<String> _mobileStatus(String mobile) async {
    try {
      return await _repository.phoneLoginStatus(mobile);
    } catch (_) {
      return 'password';
    }
  }

  /// -- Sends a 6-digit OTP (signup, signin, reset or migrate). Throws [PhoneAuthRefused] (e.g. WAIT).
  Future<void> sendOtp(String mobile, String purpose) => _repository.sendOtp(mobile.trim(), purpose);

  /// -- "Create your ID": name, mobile number and password (OTP while Administration asks for one). Signed in after.
  Future<void> signUpWithMobile({
    required String name,
    required String mobile,
    required String password,
    String? otp,
  }) async {
    final config = _ref.read(appConfigProvider).value ?? AppConfig.fallback;
    await _repository.signUpWithMobile(
      name: name.trim(),
      mobile: mobile.trim(),
      password: password,
      otp: config.otpOnSignUp ? otp?.trim() : null,
    );
  }

  /// -- "Forgot password" with an OTP: new password saved, then signed in.
  Future<void> resetPasswordWithOtp({required String mobile, required String otp, required String password}) =>
      _repository.resetPasswordWithOtp(mobile: mobile.trim(), otp: otp.trim(), password: password);

  /// -- True when OTPs can be sent (MSG91 is set up on the server).
  Future<bool> otpProviderReady() async {
    try {
      return await _repository.otpProviderReady();
    } catch (_) {
      return false;
    }
  }

  /// -- An old email / Google account moves to mobile login: mobile number + password (+ OTP while an OTP setting is
  /// on). All its libraries, roles and data stay.
  Future<void> moveToMobileLogin({required String mobile, required String password, String? otp}) async {
    final config = _ref.read(appConfigProvider).value ?? AppConfig.fallback;
    await _repository.moveToMobileLogin(
      mobile: mobile.trim(),
      password: password,
      otp: config.otpEnabled ? otp?.trim() : null,
    );
    _ref.invalidate(myRolesProvider);
    await _ref.read(myRolesProvider.future);
  }

  /// -- Email + password login (old accounts). A wrong login gets a clear reason (no account, not verified, Google only, wrong
  /// password). Throws [EmailNotVerifiedException] so the screen can open "Check your email".
  Future<void> signInWithEmail(String email, String password) async {
    try {
      await _repository.signInWithPassword(email, password);
    } on AuthException catch (e) {
      if (e.code == 'email_not_confirmed') throw EmailNotVerifiedException(email.trim().toLowerCase());
      if (e.code == 'invalid_credentials') {
        final status = await _loginStatus(email);
        if (status == 'not_verified') throw EmailNotVerifiedException(email.trim().toLowerCase());
        throw XAuthErrors.forStatus(status);
      }
      throw XAuthErrors.message(e);
    }
  }

  Future<String> _loginStatus(String email) async {
    try {
      return await _repository.emailLoginStatus(email);
    } catch (_) {
      return 'password';
    }
  }

  /// -- "Create your ID" with email: no email verification, the new account is signed in at once (Supabase >
  /// Email > "Confirm email" is off). Returns false only when Supabase still asks for email confirmation; the screen
  /// then shows "Check your email" so nobody is stuck.
  Future<bool> signUpWithEmail({required String email, required String password, required String mobile}) async {
    // Administration turned verification off: the server creates the account already verified, then sign in.
    final config = _ref.read(appConfigProvider).value ?? AppConfig.fallback;
    if (!config.requireEmailVerification) {
      try {
        await _repository.signUpWithoutVerification(email: email, password: password, mobile: mobile);
        await _repository.signInWithPassword(email, password);
        return true;
      } on SignUpRefused catch (e) {
        if (e.code == 'ALREADY_REGISTERED') throw await _alreadyRegistered(email);
        if (e.code != 'VERIFY_ON') throw e.message;
        // The setting was turned back on meanwhile: the normal sign-up below sends the verification email.
      } on AuthException catch (e) {
        throw XAuthErrors.message(e);
      }
    }
    final EmailSignUpResult result;
    try {
      result = await _repository.signUpWithEmail(email: email, password: password, mobile: mobile);
    } on AuthException catch (e) {
      if (e.code == 'user_already_exists' || e.code == 'email_exists') throw await _alreadyRegistered(email);
      throw XAuthErrors.message(e);
    }
    if (result.alreadyRegistered) throw await _alreadyRegistered(email);
    if (result.signedIn) return true;
    // Supabase did not return a session: sign in with the new password.
    try {
      await _repository.signInWithPassword(email, password);
      return true;
    } on AuthException catch (e) {
      if (e.code == 'email_not_confirmed') return false;
      throw XAuthErrors.message(e);
    }
  }

  Future<String> _alreadyRegistered(String email) async =>
      await _loginStatus(email) == 'no_password' ? XAuthErrors.googleOnly : XAuthErrors.alreadyRegistered;

  /// -- Sends the verification email again.
  Future<void> resendVerification(String email) async {
    try {
      await _repository.resendVerification(email);
    } on AuthException catch (e) {
      throw XAuthErrors.message(e);
    }
  }

  /// -- "Forgot password?": emails a reset link. The same message is shown whether or not the email has an account.
  Future<void> sendPasswordReset(String email) async {
    try {
      await _repository.sendPasswordReset(email);
    } on AuthException catch (e) {
      throw XAuthErrors.message(e);
    }
  }

  /// -- Saves a new password: after a reset link, or from Settings > Change password.
  Future<void> updatePassword(String password) async {
    try {
      await _repository.updatePassword(password);
    } on AuthException catch (e) {
      throw XAuthErrors.message(e);
    }
    _ref.read(passwordRecoveryProvider.notifier).done();
  }

  /// True when the signed-in account already has a password (Google-only accounts can add one).
  bool get hasPassword => _repository.hasPassword;

  /// -- "Create your ID": the mobile number (10-digit Indian, required) and name of a new account.
  Future<void> saveProfile({required String mobile, String? name}) async {
    await _repository.saveProfile(mobile: mobile.trim(), name: name?.trim().isEmpty ?? true ? null : name!.trim());
    _ref.invalidate(myRolesProvider);
    await _ref.read(myRolesProvider.future);
  }

  /// -- Opens a role from the role picker or the Switch button (no logout).
  Future<void> openRole(AppRole role) async {
    _ref.read(supportLibraryProvider.notifier).close();
    await _ref.read(activeRoleProvider.notifier).select(role.key);
  }

  /// -- Logout
  Future<void> logout() async {
    _ref.read(supportLibraryProvider.notifier).close();
    // While still signed in: this device stops getting this account's push notifications.
    await _ref.read(pushControllerProvider).stop();
    await _repository.logout();
  }
}
