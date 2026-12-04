import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/biometric/models/biometric_device_model.dart';
import '../guest/guest_mode.dart';

final biometricRepositoryProvider = Provider<BiometricRepository>(
  (ref) => BiometricRepository(ref.watch(dataClientProvider)),
);

/// -- The library's eSSL / ZKTeco machine. The machine itself talks to the biometric_adms Edge Function; the app only
/// sets it up, links members and shows the status.
class BiometricRepository {
  BiometricRepository(this._supabase);

  final SupabaseClient _supabase;

  static const allowedSettingKey = 'biometric_setup_allowed';
  static const serverAddressKey = 'biometric_server_address';
  static const serverPortKey = 'biometric_server_port';

  /// Administration's switch "Allow biometric setup for libraries".
  Future<bool> fetchSetupAllowed() async => await _supabase.rpc('biometric_setup_allowed') as bool? ?? false;

  /// The library's machine, or null before the first save. Owner and Administration only.
  Future<BiometricDeviceModel?> fetchDevice(String libraryId) async {
    final data = await _supabase.rpc('get_biometric_device', params: {'p_library': libraryId});
    return data == null ? null : BiometricDeviceModel.fromJson((data as Map).cast<String, dynamic>());
  }

  Future<BiometricDeviceModel> saveDevice(String libraryId, BiometricInput input) async {
    final data = await _supabase.rpc('save_biometric_device', params: input.toParams(libraryId));
    return BiometricDeviceModel.fromJson((data as Map).cast<String, dynamic>());
  }

  /// Gives every member without a machine ID the next free numbers. Returns how many.
  Future<int> assignIds(String libraryId) async =>
      (await _supabase.rpc('assign_biometric_ids', params: {'p_library': libraryId}) as num).toInt();

  /// Sends every linked member to the machine again. Returns how many.
  Future<int> resync(String libraryId) async =>
      (await _supabase.rpc('resync_biometric', params: {'p_library': libraryId}) as num).toInt();

  Future<MemberBiometric> fetchMember(String memberId) async {
    final data = await _supabase.rpc('member_biometric', params: {'p_member': memberId});
    return MemberBiometric.fromJson((data as Map).cast<String, dynamic>());
  }

  /// Links the member to their ID on the machine (null unlinks).
  Future<MemberBiometric> setMemberId(String memberId, String? id) async {
    final data = await _supabase.rpc('set_member_biometric_id', params: {'p_member': memberId, 'p_id': id});
    return MemberBiometric.fromJson((data as Map).cast<String, dynamic>());
  }

  /// Administration: every library with its machine.
  Future<List<AdminBiometricRow>> fetchAll() async {
    final rows = await _supabase.rpc('admin_biometric_devices') as List;
    return rows.cast<Map<String, dynamic>>().map(AdminBiometricRow.fromJson).toList();
  }
}
