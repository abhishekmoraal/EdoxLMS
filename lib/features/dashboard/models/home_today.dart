import '../../members/models/member_model.dart';
import '../../seats/controllers/seat_controller.dart';
import '../../seats/models/seat_models.dart';

/// -- One member shift that needs something done today.
class HomeTodoItem {
  const HomeTodoItem({required this.member, required this.shift});

  final MemberModel member;
  final MemberShiftModel shift;
}

/// -- "Today" on Home: plans ending today, ending in the next 3 days, members without a seat, and fees due
/// (plans that have ended and were not renewed). Built from the members list.
class HomeTodo {
  const HomeTodo({
    this.endingToday = const [],
    this.endingSoon = const [],
    this.unassigned = const [],
    this.feesDue = const [],
  });

  final List<HomeTodoItem> endingToday, endingSoon, unassigned, feesDue;

  int get total => endingToday.length + endingSoon.length + unassigned.length + feesDue.length;
  bool get isEmpty => total == 0;

  /// Fees due: what the expired plans would cost to renew for a month.
  double get feesDueAmount => feesDue.fold(0, (sum, i) => sum + i.shift.shift.defaultFee);

  factory HomeTodo.from(List<MemberModel> members) {
    final today = <HomeTodoItem>[], soon = <HomeTodoItem>[], noSeat = <HomeTodoItem>[], due = <HomeTodoItem>[];
    for (final m in members) {
      for (final s in m.shifts) {
        final item = HomeTodoItem(member: m, shift: s);
        if (s.daysLeft == 0) {
          today.add(item);
        } else if (s.daysLeft > 0 && s.daysLeft <= 3) {
          soon.add(item);
        } else if (s.daysLeft < 0) {
          due.add(item);
        }
        if (s.isActive && !s.hasSeat) noSeat.add(item);
      }
    }
    soon.sort((a, b) => a.shift.daysLeft.compareTo(b.shift.daysLeft));
    due.sort((a, b) => b.shift.endDate.compareTo(a.shift.endDate)); // most recently ended first
    return HomeTodo(endingToday: today, endingSoon: soon, unassigned: noSeat, feesDue: due);
  }
}

/// -- Seats right now in one shift: booked (that shift), not valid (overlaps a booked shift), free.
class HomeShiftSeats {
  const HomeShiftSeats({required this.shift, required this.booked, required this.notValid, required this.free});

  final ShiftModel shift;
  final int booked, notValid, free;

  int get total => booked + notValid + free;
  double get bookedShare => total == 0 ? 0 : booked / total;

  /// One row per turned-on shift (in the fixed shift order), over the seats that are not under maintenance.
  static List<HomeShiftSeats> from({
    required List<SeatModel> seats,
    required List<ShiftModel> shifts,
    required List<ShiftModel> allShifts,
    required List<SeatAssignment> assignments,
    required DateTime today,
  }) {
    final usable = seats.where((s) => !s.underMaintenance && s.deletedAt == null).toList();
    final ordered = [...shifts]..sort((a, b) => a.type.index.compareTo(b.type.index));
    final counts = {
      for (final s in ordered) s.id: [0, 0, 0],
    };
    for (final seat in usable) {
      final statuses = seatShiftStatuses(
        seatId: seat.id,
        shifts: ordered,
        allShifts: allShifts,
        assignments: assignments,
        from: today,
        to: today,
      );
      statuses.forEach((shiftId, status) => counts[shiftId]![status.state.index]++);
    }
    return [
      for (final s in ordered)
        HomeShiftSeats(
          shift: s,
          booked: counts[s.id]![SeatShiftState.booked.index],
          notValid: counts[s.id]![SeatShiftState.notValid.index],
          free: counts[s.id]![SeatShiftState.free.index],
        ),
    ];
  }
}
