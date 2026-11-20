import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../supabase_client.dart';

final authenticationRepositoryProvider = Provider<AuthenticationRepository>(
  (ref) => AuthenticationRepository(ref.watch(supabaseClientProvider)),
);

/// -- Login with mobile number + OTP. The OTP is sent on WhatsApp by the send-whatsapp-otp hook.
class AuthenticationRepository {
  AuthenticationRepository(this._supabase);

  final SupabaseClient _supabase;

  Session? get currentSession => _supabase.auth.currentSession;
  User? get authUser => _supabase.auth.currentUser;
  Stream<AuthState> get authStateChanges => _supabase.auth.onAuthStateChange;

  /// [mobile] is the 10-digit Indian number.
  Future<void> sendOtp(String mobile) async {
    await _supabase.auth.signInWithOtp(phone: '+91$mobile');
  }

  Future<void> verifyOtp(String mobile, String code) async {
    await _supabase.auth.verifyOTP(phone: '+91$mobile', token: code.trim(), type: OtpType.sms);
  }

  /// Max 3 logged-in devices: logs out the oldest sessions. Returns how many were logged out.
  Future<int> enforceDeviceLimit() async {
    return (await _supabase.rpc('enforce_device_limit') as num?)?.toInt() ?? 0;
  }

  /// False when a newer login on a 4th device has logged this one out.
  Future<bool> sessionIsActive() async {
    return await _supabase.rpc('session_is_active') as bool? ?? true;
  }

  Future<bool> isPlatformAdmin() async {
    return await _supabase.rpc('is_platform_admin') as bool? ?? false;
  }

  Future<void> logout() async {
    await _supabase.auth.signOut(scope: SignOutScope.local);
  }
}
