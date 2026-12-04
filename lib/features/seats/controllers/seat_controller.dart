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

/// -- The shift chosen on the Seats screens (null = all shifts). Shared, so a group opens with the same shift.
final seatShiftFilterProvider = NotifierProvider<SeatShiftFilter, String?>(SeatShiftFilter.new);

class SeatShiftFilter extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(currentLibraryIdProvider);
    return null;
  }

  void select(String? shiftId) => state = shiftId;
}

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

final lockerHoldersProvider = FutureProvider<Map<String, LockerHolder>>((ref) async {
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

/// -- What one shift row of a seat shows.
enum SeatShiftState {
  /// A member booked exactly this shift.
  booked,

  /// Nobody booked this shift, but it overlaps a shift booked on this seat.
  notValid,

  /// Nobody booked it and it overlaps no booked shift.
  free,
}

class SeatShiftStatus {
  const SeatShiftStatus(this.state, [this.booking]);

  final SeatShiftState state;

  /// The booking of this exact shift (only when [state] is booked).
  final SeatAssignment? booking;

  bool get isFree => state == SeatShiftState.free;
}

/// -- Display state of each of [shifts] on [seatId] between [from] and [to] (both today for the seat grid):
/// Booked (the exact shift is booked), Not valid (it overlaps a booked shift) or Free. Display only — the booking
/// rules are freeSeatsFor and the database.
Map<String, SeatShiftStatus> seatShiftStatuses({
  required String seatId,
  required List<ShiftModel> shifts,
  required List<ShiftModel> allShifts,
  required List<SeatAssignment> assignments,
  required DateTime from,
  required DateTime to,
  Set<String> exceptAssignmentIds = const {},
}) {
  final shiftById = {for (final s in allShifts) s.id: s};
  final bookings = [
    for (final a in assignments)
      if (a.seatId == seatId && !exceptAssignmentIds.contains(a.id) && a.overlapsDates(from, to)) a,
  ];
  return {
    for (final shift in shifts)
      shift.id: () {
        final exact = bookings.where((a) => a.shiftId == shift.id).firstOrNull;
        if (exact != null) return SeatShiftStatus(SeatShiftState.booked, exact);
        if (bookings.any((a) => shiftById[a.shiftId]?.overlaps(shift) ?? false)) {
          return const SeatShiftStatus(SeatShiftState.notValid);
        }
        return const SeatShiftStatus(SeatShiftState.free);
      }(),
  };
}

/// -- One state for a seat when several shifts are chosen together: Booked if any of them is booked, else Not valid
/// if any overlaps a booking, else Free.
SeatShiftStatus seatStatusForShifts(Map<String, SeatShiftStatus> statuses) {
  final booked = statuses.values.where((s) => s.state == SeatShiftState.booked).firstOrNull;
  if (booked != null) return booked;
  if (statuses.values.any((s) => s.state == SeatShiftState.notValid)) {
    return const SeatShiftStatus(SeatShiftState.notValid);
  }
  return const SeatShiftStatus(SeatShiftState.free);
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

  Future<int> renameSeatGroup(String oldName, String newName) async {
    final renamed = await _repository.renameSeatGroup(_libraryId, oldName, newName);
    _refreshSeats();
    return renamed;
  }

  Future<({int seats, int unassigned})> deleteSeatGroup(String name) async {
    final result = await _repository.deleteSeatGroup(_libraryId, name);
    _refreshSeats();
    return result;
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
