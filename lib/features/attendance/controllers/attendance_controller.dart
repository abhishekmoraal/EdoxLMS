import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/attendance/attendance_repository.dart';
import '../../../utils/helpers/helper_function.dart';
import '../../library/controllers/library_controller.dart';
import '../../members/controllers/member_controller.dart';
import '../models/attendance_models.dart';

/// -- Every visit in the open library today (India date).
final attendanceTodayProvider = FutureProvider<List<AttendanceRecord>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(attendanceRepositoryProvider).fetchDay(libraryId, XHelperFunctions.todayInIndia());
});

/// -- Members who checked in today (the "Present" filter). Empty while loading.
final presentTodayProvider = Provider<Set<String>>((ref) {
  final records = ref.watch(attendanceTodayProvider).value ?? const [];
  return {for (final r in records) r.memberId};
});

/// -- One member's visits in one month (the calendar on the member page). Key: (member id, first day of the month).
final memberAttendanceProvider = FutureProvider.family<Map<DateTime, AttendanceDay>, (String, DateTime)>((
  ref,
  key,
) async {
  final (memberId, month) = key;
  final from = DateTime(month.year, month.month);
  final to = DateTime(month.year, month.month + 1, 0);
  final records = await ref.watch(attendanceRepositoryProvider).fetchMember(memberId, from, to);
  return AttendanceDay.group(records);
});

/// -- The phone a member registered for QR attendance.
final attendanceDeviceProvider = FutureProvider.family<AttendanceDevice?, String>(
  (ref, memberId) => ref.watch(attendanceRepositoryProvider).fetchDevice(memberId),
);

/// -- The open library's attendance QR (owner only).
final attendanceQrProvider = FutureProvider<AttendanceQr?>((ref) async {
  final library = ref.watch(currentLibraryProvider);
  if (library == null || !library.isOwner || library.isReadOnly) return null;
  return ref.watch(attendanceRepositoryProvider).fetchQr(library.id);
});

final attendanceControllerProvider = Provider<AttendanceController>(AttendanceController.new);

class AttendanceController {
  AttendanceController(this._ref);

  final Ref _ref;

  AttendanceRepository get _repository => _ref.read(attendanceRepositoryProvider);

  /// -- Manual check-in, or check-out when the member is inside. Returns 'check_in' or 'check_out'.
  Future<String> mark(String memberId) async {
    final action = await _repository.markManual(memberId);
    _ref.invalidate(attendanceTodayProvider);
    _ref.invalidate(memberAttendanceProvider);
    _ref.invalidate(memberHistoryProvider(memberId));
    return action;
  }

  /// -- Lets the member register a new phone for QR attendance.
  Future<void> resetDevice(String memberId) async {
    await _repository.resetDevice(memberId);
    _ref.invalidate(attendanceDeviceProvider(memberId));
    _ref.invalidate(memberHistoryProvider(memberId));
  }

  /// -- A new QR; the old one stops working at once.
  Future<void> regenerateQr() async {
    final libraryId = _ref.read(currentLibraryIdProvider)!;
    await _repository.regenerateQr(libraryId);
    _ref.invalidate(attendanceQrProvider);
  }

  /// -- 25, 50 or 100 metres.
  Future<void> setRadius(int metres) async {
    final libraryId = _ref.read(currentLibraryIdProvider)!;
    await _repository.setRadius(libraryId, metres);
    _ref.invalidate(myLibrariesProvider);
  }
}
