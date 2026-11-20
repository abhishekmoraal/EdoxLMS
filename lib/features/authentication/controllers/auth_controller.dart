import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/repositories/authentication/authentication_repository.dart';
import '../../../utils/constants/enums.dart';
import '../../../utils/local_storage/storage_utility.dart';
import '../../library/controllers/library_controller.dart';

/// -- The current Supabase session, updated on sign in / sign out / token refresh.
final authSessionProvider = NotifierProvider<AuthSessionController, Session?>(AuthSessionController.new);

class AuthSessionController extends Notifier<Session?> {
  @override
  Session? build() {
    final repository = ref.watch(authenticationRepositoryProvider);
    final subscription = repository.authStateChanges.listen((data) => state = data.session);
    ref.onDispose(subscription.cancel);
    return repository.currentSession;
  }
}

/// -- Signed-in user id (changes only on sign in / sign out, not on token refresh).
final currentUserIdProvider = Provider<String?>((ref) => ref.watch(authSessionProvider.select((s) => s?.user.id)));

/// -- Library Admin app or Administration app, chosen on the start screen and remembered.
final appModeProvider = NotifierProvider<AppModeController, LoginRole>(AppModeController.new);

class AppModeController extends Notifier<LoginRole> {
  static const _storageKey = 'app_mode';

  @override
  LoginRole build() => LoginRole.fromValue(ref.watch(localStorageProvider).getString(_storageKey));

  Future<void> setMode(LoginRole mode) async {
    state = mode;
    await ref.read(localStorageProvider).setString(_storageKey, mode.value);
  }
}

/// -- True when the signed-in number is in platform_admins (only checked in Administration mode).
final isPlatformAdminProvider = FutureProvider<bool>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null || ref.watch(appModeProvider) != LoginRole.administration) return false;
  return ref.watch(authenticationRepositoryProvider).isPlatformAdmin();
});

final authControllerProvider = Provider<AuthController>(AuthController.new);

class AuthController {
  AuthController(this._ref);

  final Ref _ref;

  AuthenticationRepository get _repository => _ref.read(authenticationRepositoryProvider);

  /// -- Send the OTP on WhatsApp
  Future<void> sendOtp(String mobile) => _repository.sendOtp(mobile);

  /// -- Verify the OTP. Logs out the oldest device beyond 3, and refuses numbers that are not
  /// Administration numbers when signing in as Administration.
  Future<void> verifyOtp(String mobile, String code, LoginRole role) async {
    await _ref.read(appModeProvider.notifier).setMode(role);
    await _repository.verifyOtp(mobile, code);
    await _repository.enforceDeviceLimit();
    if (role == LoginRole.administration && !await _repository.isPlatformAdmin()) {
      await _repository.logout();
      throw 'Access denied. This number is not allowed in Administration.';
    }
  }

  /// -- Logout
  Future<void> logout() async {
    _ref.read(supportLibraryProvider.notifier).close();
    await _repository.logout();
  }
}
