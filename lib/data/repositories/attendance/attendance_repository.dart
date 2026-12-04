import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/attendance/models/attendance_models.dart';
import '../../../utils/helpers/helper_function.dart';
import '../guest/guest_mode.dart';

final attendanceRepositoryProvider = Provider<AttendanceRepository>(
  (ref) => AttendanceRepository(ref.watch(dataClientProvider)),
);

/// -- Attendance records, manual marking, the library's QR and members' registered phones. Every write goes through
/// a security definer function that checks the permission ("Mark attendance", owner only for the QR).
class AttendanceRepository {
  AttendanceRepository(this._supabase);

  final SupabaseClient _supabase;

  static const _columns = 'id, member_id, day, check_in_at, check_out_at, source, distance_m';

  /// Every visit in the library on [day] (India date).
  Future<List<AttendanceRecord>> fetchDay(String libraryId, DateTime day) async {
    final rows = await _supabase
        .from('attendance')
        .select(_columns)
        .eq('library_id', libraryId)
        .eq('day', XHelperFunctions.toDbDate(day))
        .order('check_in_at', ascending: true);
    return rows.map(AttendanceRecord.fromJson).toList();
  }

  /// One member's visits from [from] to [to] (India dates, both included).
  Future<List<AttendanceRecord>> fetchMember(String memberId, DateTime from, DateTime to) async {
    final rows = await _supabase
        .from('attendance')
        .select(_columns)
        .eq('member_id', memberId)
        .gte('day', XHelperFunctions.toDbDate(from))
        .lte('day', XHelperFunctions.toDbDate(to))
        .order('check_in_at', ascending: true);
    return rows.map(AttendanceRecord.fromJson).toList();
  }

  /// Checks the member in, or out when they are inside. Returns 'check_in' or 'check_out'.
  Future<String> markManual(String memberId) async {
    final result = await _supabase.rpc('mark_attendance_manual', params: {'p_member': memberId}) as Map;
    return result['action'] as String;
  }

  /// The phone registered for QR attendance, or null.
  Future<AttendanceDevice?> fetchDevice(String memberId) async {
    final row = await _supabase
        .from('member_attendance_devices')
        .select('device_id, device_info, bound_at')
        .eq('member_id', memberId)
        .maybeSingle();
    return row == null ? null : AttendanceDevice.fromJson(row);
  }

  /// Lets the member register a new phone (logged in the member's history).
  Future<void> resetDevice(String memberId) async {
    await _supabase.rpc('reset_attendance_device', params: {'p_member': memberId});
  }

  /// Owner: the library's QR (made on first use).
  Future<AttendanceQr> fetchQr(String libraryId) async {
    final json = await _supabase.rpc('get_attendance_qr', params: {'p_library': libraryId});
    return AttendanceQr.fromJson((json as Map).cast<String, dynamic>());
  }

  /// Owner: a new QR. The old one stops working at once.
  Future<AttendanceQr> regenerateQr(String libraryId) async {
    final json = await _supabase.rpc('regenerate_attendance_qr', params: {'p_library': libraryId});
    return AttendanceQr.fromJson((json as Map).cast<String, dynamic>());
  }

  /// Owner: how near the library a QR scan must be (25, 50 or 100 metres).
  Future<void> setRadius(String libraryId, int metres) async {
    await _supabase.rpc('set_attendance_radius', params: {'p_library': libraryId, 'p_radius': metres});
  }
}
