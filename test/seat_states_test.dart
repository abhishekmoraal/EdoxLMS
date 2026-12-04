import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/features/seats/screens/seat_details/seat_details.dart';
import 'package:edoxlms/features/seats/screens/seat_group/seat_group.dart';
import 'package:edoxlms/features/seats/screens/seats/widgets/seat_card.dart';
import 'package:edoxlms/features/seats/screens/widgets/shift_seat_picker.dart';
import 'package:edoxlms/utils/helpers/helper_function.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

ShiftModel shift(String id, ShiftType type, String start, String end, {bool enabled = true}) => ShiftModel(
  id: id,
  type: type,
  name: type.defaultName,
  startTime: start,
  endTime: end,
  defaultFee: 500,
  enabled: enabled,
);

/// The library's real shift times; Night Phase 2 is turned off.
final shifts = [
  shift('complete', ShiftType.complete, '00:00:00', '00:00:00'),
  shift('night2', ShiftType.nightPhase2, '01:00:00', '07:00:00', enabled: false),
  shift('morning', ShiftType.morning, '07:00:00', '14:00:00'),
  shift('day', ShiftType.day, '07:00:00', '19:00:00'),
  shift('evening', ShiftType.evening, '14:00:00', '19:00:00'),
  shift('night', ShiftType.night, '19:00:00', '07:00:00'),
  shift('night1', ShiftType.nightPhase1, '19:00:00', '01:00:00'),
];
final enabled = shifts.where((s) => s.enabled).toList();
final today = XHelperFunctions.todayInIndia();

SeatAssignment booking(String shiftId, {String member = 'aditya', String seat = 'a6'}) => SeatAssignment(
  id: '$member-$shiftId',
  memberId: 'member-$member',
  memberName: member,
  shiftId: shiftId,
  seatId: seat,
  startDate: today.subtract(const Duration(days: 1)),
  endDate: today.add(const Duration(days: 29)),
);

/// Shift name -> "Free" / "Not valid" / member name.
Map<String, String> rows(List<SeatAssignment> assignments) {
  final statuses = seatShiftStatuses(
    seatId: 'a6',
    shifts: enabled,
    allShifts: shifts,
    assignments: assignments,
    from: today,
    to: today,
  );
  return {
    for (final s in enabled)
      s.name: switch (statuses[s.id]!.state) {
        SeatShiftState.booked => statuses[s.id]!.booking!.memberName,
        SeatShiftState.notValid => 'Not valid',
        SeatShiftState.free => 'Free',
      },
  };
}

LibraryModel owner() => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Priyas Library',
  'address': 'Main Road',
  'is_trial': true,
  'access_until': DateTime.now().add(const Duration(days: 10)).toUtc().toIso8601String(),
  'role': 'owner',
});

void main() {
  group('Seat row states', () {
    test('A6 with only Evening booked', () {
      expect(rows([booking('evening')]), {
        'Complete': 'Not valid',
        'Morning': 'Free',
        'Day': 'Not valid',
        'Evening': 'aditya',
        'Night': 'Free',
        'Night Phase 1': 'Free',
      });
    });

    test('only Complete booked: every other shift is Not valid', () {
      final result = rows([booking('complete')]);
      expect(result['Complete'], 'aditya');
      expect(result.entries.where((e) => e.key != 'Complete').every((e) => e.value == 'Not valid'), isTrue);
    });

    test('only Day booked: Complete, Morning, Evening Not valid; night shifts Free', () {
      expect(rows([booking('day')]), {
        'Complete': 'Not valid',
        'Morning': 'Not valid',
        'Day': 'aditya',
        'Evening': 'Not valid',
        'Night': 'Free',
        'Night Phase 1': 'Free',
      });
    });

    test('Evening + Night by the same member: name on both, Complete and Day Not valid, Morning Free', () {
      final result = rows([booking('evening'), booking('night')]);
      expect(result['Evening'], 'aditya');
      expect(result['Night'], 'aditya');
      expect(result['Complete'], 'Not valid');
      expect(result['Day'], 'Not valid');
      expect(result['Morning'], 'Free');
      expect(result['Night Phase 1'], 'Not valid'); // overlaps Night
    });

    test('a booking on another seat or outside the dates does not count', () {
      final other = booking('complete', seat: 'a5');
      final ended = SeatAssignment(
        id: 'old',
        memberId: 'm',
        memberName: 'Old',
        shiftId: 'complete',
        seatId: 'a6',
        startDate: today.subtract(const Duration(days: 60)),
        endDate: today.subtract(const Duration(days: 30)),
      );
      expect(rows([other, ended]).values.every((v) => v == 'Free'), isTrue);
    });
  });

  group('Seat card', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('A6: rows in order, name only on the booked row, badge counts Free rows (${mode.name})', (
        tester,
      ) async {
        tester.view
          ..physicalSize = const Size(400, 600)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        String? opened;
        await tester.pumpWidget(
          MaterialApp(
            theme: XAppTheme.lightTheme,
            darkTheme: XAppTheme.darkTheme,
            themeMode: mode,
            home: Scaffold(
              body: XSeatCard(
                index: 0,
                width: 300,
                seat: const SeatModel(id: 'a6', series: 'A', number: 6, label: 'A6'),
                shifts: enabled,
                statuses: seatShiftStatuses(
                  seatId: 'a6',
                  shifts: enabled,
                  allShifts: shifts,
                  assignments: [booking('evening')],
                  from: today,
                  to: today,
                ),
                onMemberTap: (id) => opened = id,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final order = tester.widgetList<XSeatShiftRow>(find.byType(XSeatShiftRow)).map((r) => r.shift.name).toList();
        expect(order, ['Complete', 'Day', 'Morning', 'Evening', 'Night', 'Night Phase 1']);
        expect(find.text('aditya'), findsOneWidget);
        expect(find.textContaining('(Evening)'), findsNothing);
        expect(find.text('Not valid'), findsNWidgets(2));
        expect(find.text('Free'), findsNWidgets(3));
        expect(find.text('3 of 6 free'), findsOneWidget);
        expect(find.byType(Tooltip), findsOneWidget); // full name on long-press

        await tester.tap(find.text('aditya'));
        expect(opened, 'member-aditya');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('A seat group hides turned-off shifts and shows the states', (tester) async {
      tester.view
        ..physicalSize = const Size(900, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final lib = owner();
      await pumpScreen(tester, const SeatGroupScreen(name: 'A'), [
        ...await baseOverrides(),
        currentLibraryProvider.overrideWithValue(lib),
        currentLibraryIdProvider.overrideWithValue(lib.id),
        seatsProvider.overrideWith((ref) async => const [SeatModel(id: 'a6', series: 'A', number: 6, label: 'A6')]),
        allShiftsProvider.overrideWith((ref) async => shifts),
        assignmentsProvider.overrideWith((ref) async => [booking('evening')]),
      ]);
      expect(find.text('Night Phase 2'), findsNothing);
      expect(find.text('aditya'), findsOneWidget);
      expect(find.text('3 of 6 free'), findsOneWidget);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final width in [320.0, 360.0, 412.0]) {
        testWidgets('phones show two seat cards in a row (${width.round()} px, ${mode.name})', (tester) async {
          tester.view
            ..physicalSize = Size(width, 1400)
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final lib = owner();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ...await baseOverrides(),
                currentLibraryProvider.overrideWithValue(lib),
                currentLibraryIdProvider.overrideWithValue(lib.id),
                seatsProvider.overrideWith(
                  (ref) async => [
                    for (var i = 1; i <= 4; i++) SeatModel(id: 'a$i', series: 'A', number: i, label: 'A$i'),
                  ],
                ),
                allShiftsProvider.overrideWith((ref) async => shifts),
                assignmentsProvider.overrideWith(
                  (ref) async => [booking('evening', member: 'Priyanka Sharmaa Kumari', seat: 'a1')], // a long name
                ),
              ],
              child: MaterialApp(
                theme: XAppTheme.lightTheme,
                darkTheme: XAppTheme.darkTheme,
                themeMode: mode,
                home: const SeatGroupScreen(name: 'A'),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final a1 = tester.getTopLeft(find.text('A1'));
          final a2 = tester.getTopLeft(find.text('A2'));
          expect(a2.dy, a1.dy); // same row
          expect(a2.dx, greaterThan(a1.dx));
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('Seat picker: same 3 states, only Free seats can be chosen', (tester) async {
    tester.view
      ..physicalSize = const Size(500, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final morning = shifts.firstWhere((s) => s.id == 'morning');
    await pumpScreen(
      tester,
      Scaffold(
        body: XShiftSeatPicker(
          shifts: [morning],
          from: today,
          to: today.add(const Duration(days: 29)),
          seatByShift: const {},
          onChanged: (_) {},
        ),
      ),
      [
        ...await baseOverrides(),
        seatsProvider.overrideWith(
          (ref) async => const [
            SeatModel(id: 'a5', series: 'A', number: 5, label: 'A5'),
            SeatModel(id: 'a6', series: 'A', number: 6, label: 'A6'),
            SeatModel(id: 'a7', series: 'A', number: 7, label: 'A7'),
          ],
        ),
        allShiftsProvider.overrideWith((ref) async => shifts),
        assignmentsProvider.overrideWith(
          (ref) async => [booking('day', member: 'Priyas Moral', seat: 'a5'), booking('morning', seat: 'a6')],
        ),
      ],
    );
    await tester.tap(find.text('No seat for now (Unassigned)'));
    await tester.pumpAndSettle();

    DropdownMenuItem<String?> item(String seatId) => tester
        .widgetList<DropdownMenuItem<String?>>(find.byType(DropdownMenuItem<String?>))
        .firstWhere((i) => i.value == seatId);
    expect(item('a5').enabled, isFalse); // Day booked -> Morning not valid
    expect(item('a6').enabled, isFalse); // Morning booked
    expect(item('a7').enabled, isTrue);
    expect(find.text('Not valid'), findsWidgets);
    expect(find.text('aditya'), findsWidgets);
    expect(find.text('Priyas Moral'), findsNothing); // never a name on a Not valid seat
  });

  testWidgets('Seat details A6: name only on Evening; Complete and Day Not valid', (tester) async {
    tester.view
      ..physicalSize = const Size(500, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = owner();
    await pumpScreen(tester, const SeatDetailsScreen(seatId: 'a6'), [
      ...await baseOverrides(),
      currentLibraryProvider.overrideWithValue(lib),
      currentLibraryIdProvider.overrideWithValue(lib.id),
      seatsProvider.overrideWith((ref) async => const [SeatModel(id: 'a6', series: 'A', number: 6, label: 'A6')]),
      allShiftsProvider.overrideWith((ref) async => shifts),
      assignmentsProvider.overrideWith((ref) async => [booking('evening')]),
    ]);
    expect(find.textContaining('(Evening)'), findsNothing);
    expect(find.text('Not valid'), findsNWidgets(2));
    expect(find.text('Free'), findsNWidgets(3));
    expect(find.text('Free in 3 of 6 shifts'), findsOneWidget);
    // "aditya" once in Today (Evening) and once in "All bookings on this seat".
    expect(find.text('aditya'), findsNWidgets(2));
    final today = find.ancestor(of: find.text('Evening · 2 PM – 7 PM'), matching: find.byType(Row)).first;
    expect(find.descendant(of: today, matching: find.text('aditya')), findsOneWidget);
  });
}
