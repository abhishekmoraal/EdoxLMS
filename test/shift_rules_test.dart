import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/utils/helpers/helper_function.dart';
import 'package:flutter_test/flutter_test.dart';

/// The 7 shifts with their default timings, all turned on.
List<ShiftModel> defaults() => [
  for (final (type, start, end) in [
    (ShiftType.complete, '00:00:00', '00:00:00'),
    (ShiftType.day, '07:00:00', '19:00:00'),
    (ShiftType.morning, '07:00:00', '14:00:00'),
    (ShiftType.evening, '14:00:00', '19:00:00'),
    (ShiftType.night, '19:00:00', '07:00:00'),
    (ShiftType.nightPhase1, '19:00:00', '01:00:00'),
    (ShiftType.nightPhase2, '01:00:00', '07:00:00'),
  ])
    ShiftModel(
      id: type.value,
      type: type,
      name: type.defaultName,
      startTime: start,
      endTime: end,
      defaultFee: 500,
      enabled: true,
    ),
];

ShiftModel of(List<ShiftModel> shifts, ShiftType type) => shifts.firstWhere((s) => s.type == type);

List<ShiftModel> edit(List<ShiftModel> shifts, ShiftType type, {String? start, String? end, bool? enabled}) => [
  for (final s in shifts) s.type == type ? s.copyWith(startTime: start, endTime: end, enabled: enabled) : s,
];

void main() {
  group('overlap on a 24-hour circle', () {
    test('day ranges; touching ends do not overlap', () {
      expect(XHelperFunctions.slotsOverlap('07:00:00', '14:00:00', '14:00:00', '19:00:00'), isFalse);
      expect(XHelperFunctions.slotsOverlap('07:00:00', '15:00:00', '14:00:00', '19:00:00'), isTrue);
    });

    test('ranges crossing midnight', () {
      expect(XHelperFunctions.slotsOverlap('19:00:00', '07:00:00', '01:00:00', '07:00:00'), isTrue);
      expect(XHelperFunctions.slotsOverlap('19:00:00', '01:00:00', '01:00:00', '07:00:00'), isFalse);
      expect(XHelperFunctions.slotsOverlap('19:00:00', '07:00:00', '07:00:00', '19:00:00'), isFalse);
      expect(XHelperFunctions.slotsOverlap('18:00:00', '06:00:00', '05:00:00', '09:00:00'), isTrue);
    });

    test('start = end means 24 hours (Complete) and overlaps everything', () {
      expect(XHelperFunctions.slotsOverlap('00:00:00', '00:00:00', '01:00:00', '02:00:00'), isTrue);
      expect(XHelperFunctions.slotsOverlap('19:00:00', '07:00:00', '00:00:00', '00:00:00'), isTrue);
    });

    test('lies inside, including across midnight', () {
      expect(XHelperFunctions.timeWithin('07:00:00', '14:00:00', '07:00:00', '19:00:00'), isTrue);
      expect(XHelperFunctions.timeWithin('06:00:00', '14:00:00', '07:00:00', '19:00:00'), isFalse);
      expect(XHelperFunctions.timeWithin('19:00:00', '01:00:00', '19:00:00', '07:00:00'), isTrue);
      expect(XHelperFunctions.timeWithin('01:00:00', '07:00:00', '19:00:00', '07:00:00'), isTrue);
      expect(XHelperFunctions.timeWithin('01:00:00', '08:00:00', '19:00:00', '07:00:00'), isFalse);
    });

    test('time labels', () {
      expect(XHelperFunctions.timeRangeLabel('07:00:00', '14:30:00'), '7 AM – 2:30 PM');
      expect(XHelperFunctions.timeRangeLabel('00:00:00', '00:00:00'), '24 hours');
    });
  });

  test('the seat table from the spec, computed from the default timings', () {
    final shifts = defaults();
    // Booked shift -> shifts still available on the same seat.
    const available = {
      ShiftType.complete: <ShiftType>{},
      ShiftType.day: {ShiftType.night, ShiftType.nightPhase1, ShiftType.nightPhase2},
      ShiftType.morning: {ShiftType.evening, ShiftType.night, ShiftType.nightPhase1, ShiftType.nightPhase2},
      ShiftType.evening: {ShiftType.morning, ShiftType.night, ShiftType.nightPhase1, ShiftType.nightPhase2},
      ShiftType.night: {ShiftType.day, ShiftType.morning, ShiftType.evening},
      ShiftType.nightPhase1: {ShiftType.day, ShiftType.morning, ShiftType.evening, ShiftType.nightPhase2},
      ShiftType.nightPhase2: {ShiftType.day, ShiftType.morning, ShiftType.evening, ShiftType.nightPhase1},
    };
    for (final booked in ShiftType.values) {
      final free = {
        for (final other in ShiftType.values)
          if (other != booked && !of(shifts, booked).overlaps(of(shifts, other))) other,
      };
      expect(free, available[booked], reason: 'booked ${booked.defaultName}');
    }
  });

  group('ShiftRules.timingError (same as the database)', () {
    test('default timings are valid', () {
      expect(ShiftRules.timingError(defaults()), isNull);
    });

    test('Morning overlapping Evening', () {
      final error = ShiftRules.timingError(edit(defaults(), ShiftType.morning, end: '15:00:00'));
      expect(error, 'Morning (7 AM – 3 PM) overlaps Evening (2 PM – 7 PM). Please fix the timings.');
    });

    test('Morning outside Day', () {
      final error = ShiftRules.timingError(edit(defaults(), ShiftType.morning, start: '06:00:00'));
      expect(error, contains('must lie inside Day'));
    });

    test('Day overlapping Night', () {
      final error = ShiftRules.timingError(edit(defaults(), ShiftType.night, start: '18:00:00'));
      expect(error, contains('Day (7 AM – 7 PM) overlaps Night (6 PM – 7 AM)'));
    });

    test('Night phases outside Night or overlapping each other', () {
      expect(
        ShiftRules.timingError(edit(defaults(), ShiftType.nightPhase2, end: '08:00:00')),
        contains('inside Night'),
      );
      expect(
        ShiftRules.timingError(edit(defaults(), ShiftType.nightPhase1, end: '02:00:00')),
        contains('Night Phase 1 (7 PM – 2 AM) overlaps Night Phase 2'),
      );
    });

    test('edited timings: Day 7 AM - 6 PM with Night 6 PM - 6 AM', () {
      var shifts = edit(defaults(), ShiftType.day, end: '18:00:00');
      shifts = edit(shifts, ShiftType.evening, end: '18:00:00');
      shifts = edit(shifts, ShiftType.night, start: '18:00:00', end: '06:00:00');
      shifts = edit(shifts, ShiftType.nightPhase1, start: '18:00:00');
      shifts = edit(shifts, ShiftType.nightPhase2, end: '06:00:00');
      expect(ShiftRules.timingError(shifts), isNull);
      // A Morning seat can now be shared with Night as before.
      expect(of(shifts, ShiftType.morning).overlaps(of(shifts, ShiftType.night)), isFalse);
    });

    test('shifts that are off are not checked', () {
      var shifts = edit(defaults(), ShiftType.morning, end: '15:00:00');
      shifts = edit(shifts, ShiftType.evening, enabled: false);
      expect(ShiftRules.timingError(shifts), isNull);
    });
  });

  group('freeSeatsFor', () {
    final shifts = defaults();
    const seats = [
      SeatModel(id: 'a1', series: 'A', number: 1, label: 'A1'),
      SeatModel(id: 'a2', series: 'A', number: 2, label: 'A2'),
      SeatModel(id: 'a3', series: 'A', number: 3, label: 'A3', underMaintenance: true),
    ];
    final today = DateTime(2026, 11, 21);
    final assignments = [
      SeatAssignment(
        id: 'x1',
        memberId: 'm1',
        memberName: 'Rahul',
        shiftId: 'morning',
        seatId: 'a1',
        startDate: today,
        endDate: DateTime(2026, 12, 20),
      ),
      // Expired: does not block the seat for new dates.
      SeatAssignment(
        id: 'x2',
        memberId: 'm2',
        memberName: 'Old',
        shiftId: 'night',
        seatId: 'a2',
        startDate: DateTime(2026, 9, 1),
        endDate: DateTime(2026, 10, 31),
      ),
    ];

    List<String> free(List<ShiftType> types, {Set<String> except = const {}}) => freeSeatsFor(
      forShifts: [for (final t in types) of(shifts, t)],
      from: today,
      to: DateTime(2026, 12, 20),
      seats: seats,
      allShifts: shifts,
      assignments: assignments,
      exceptAssignmentIds: except,
    ).map((s) => s.label).toList();

    test('morning holder leaves the seat free for evening and night, not for day or complete', () {
      expect(free([ShiftType.evening]), ['A1', 'A2']);
      expect(free([ShiftType.night]), ['A1', 'A2']);
      expect(free([ShiftType.day]), ['A2']);
      expect(free([ShiftType.complete]), ['A2']);
    });

    test('several shifts: the seat must be free in all of them', () {
      expect(free([ShiftType.evening, ShiftType.nightPhase1]), ['A1', 'A2']);
      expect(free([ShiftType.morning, ShiftType.night]), ['A2']);
    });

    test('the shift being changed does not block itself; maintenance never assignable', () {
      expect(free([ShiftType.morning], except: {'x1'}), ['A1', 'A2']);
      expect(free([ShiftType.morning], except: {'x1'}), isNot(contains('A3')));
    });
  });
}
