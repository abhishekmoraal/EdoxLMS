import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/seats/seat_repository.dart';
import '../../../utils/helpers/helper_function.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../../members/controllers/member_controller.dart';
import '../models/seat_models.dart';

/// -- All 7 shift types of the open library (on and off), in type order.
final allShiftsProvider = FutureProvider<List<ShiftModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(seatRepositoryProvider).fetchShifts(libraryId);
});

/// -- Shifts that are turned on. Turned-off shifts are hidden everywhere else.
final shiftsProvider = FutureProvider<List<ShiftModel>>((ref) async {
  final all = await ref.watch(allShiftsProvider.future);
  return all.where((s) => s.enabled).toList();
});

final seatsProvider = FutureProvider<List<SeatModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(seatRepositoryProvider).fetchSeats(libraryId);
});

final deletedSeatsProvider = FutureProvider<List<SeatModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(seatRepositoryProvider).fetchDeletedSeats(libraryId);
});

/// -- Every member shift (with or without a seat) of members not in the bin.
final assignmentsProvider = FutureProvider<List<SeatAssignment>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(seatRepositoryProvider).fetchAssignments(libraryId);
});

final lockersProvider = FutureProvider<List<LockerModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(seatRepositoryProvider).fetchLockers(libraryId);
});

final lockerHoldersProvider = FutureProvider<Map<String, String>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const {};
  return ref.watch(seatRepositoryProvider).fetchLockerHolders(libraryId);
});

/// -- Seats free for every one of [forShifts] between [from] and [to]: not under maintenance, and not held
/// by anyone in an overlapping shift during overlapping dates. Same rule as the database trigger.
/// [exceptAssignmentIds] are ignored (the member shift being changed).
List<SeatModel> freeSeatsFor({
  required List<ShiftModel> forShifts,
  required DateTime from,
  required DateTime to,
  required List<SeatModel> seats,
  required List<ShiftModel> allShifts,
  required List<SeatAssignment> assignments,
  Set<String> exceptAssignmentIds = const {},
}) {
  final shiftById = {for (final s in allShifts) s.id: s};
  final taken = <String>{
    for (final a in assignments)
      if (a.seatId != null &&
          !exceptAssignmentIds.contains(a.id) &&
          a.overlapsDates(from, to) &&
          forShifts.any((wanted) => shiftById[a.shiftId]?.overlaps(wanted) ?? false))
        a.seatId!,
  };
  return seats.where((seat) => !seat.underMaintenance && !taken.contains(seat.id)).toList();
}

/// -- Who holds [seat] in [shift] today (an overlapping shift counts), or null when free.
SeatAssignment? seatHolderToday({
  required String seatId,
  required ShiftModel shift,
  required List<ShiftModel> allShifts,
  required List<SeatAssignment> assignments,
}) {
  final today = XHelperFunctions.todayInIndia();
  final shiftById = {for (final s in allShifts) s.id: s};
  for (final a in assignments) {
    if (a.seatId == seatId && a.isActiveOn(today) && (shiftById[a.shiftId]?.overlaps(shift) ?? false)) return a;
  }
  return null;
}

final seatControllerProvider = Provider<SeatController>(SeatController.new);

class SeatController {
  SeatController(this._ref);

  final Ref _ref;

  SeatRepository get _repository => _ref.read(seatRepositoryProvider);
  String get _libraryId => _ref.read(currentLibraryIdProvider)!;

  void _refreshSeats() {
    _ref.invalidate(seatsProvider);
    _ref.invalidate(deletedSeatsProvider);
    _ref.invalidate(assignmentsProvider);
    _ref.invalidate(membersProvider);
    _ref.invalidate(dashboardProvider);
  }

  /// Saves a group of shifts (e.g. Day, Morning, Evening) together.
  Future<void> saveShifts(List<ShiftModel> shifts) async {
    await _repository.saveShifts(_libraryId, shifts);
    _ref.invalidate(allShiftsProvider);
    _ref.invalidate(membersProvider);
  }

  /// Returns how many seats were released (when turning off).
  Future<int> setShiftEnabled(String shiftId, bool enabled) async {
    final released = await _repository.setShiftEnabled(shiftId, enabled);
    _ref.invalidate(allShiftsProvider);
    _refreshSeats();
    return released;
  }

  Future<int> addSeats(String series, int from, int to) async {
    final added = await _repository.addSeats(_libraryId, series, from, to);
    _refreshSeats();
    return added;
  }

  Future<void> setMaintenance(String seatId, bool value) async {
    await _repository.setMaintenance(seatId, value);
    _refreshSeats();
  }

  Future<int> deleteSeat(String seatId) async {
    final unassigned = await _repository.deleteSeat(seatId);
    _refreshSeats();
    return unassigned;
  }

  Future<void> restoreSeat(String seatId) async {
    await _repository.restoreSeat(seatId);
    _refreshSeats();
  }

  Future<void> addLocker(String label) async {
    await _repository.addLocker(_libraryId, label);
    _ref.invalidate(lockersProvider);
  }

  Future<void> deleteLocker(String id) async {
    await _repository.deleteLocker(id);
    _ref.invalidate(lockersProvider);
    _ref.invalidate(lockerHoldersProvider);
    _ref.invalidate(membersProvider);
  }
}
