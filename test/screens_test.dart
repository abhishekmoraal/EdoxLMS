import 'package:edoxlms/data/repositories/guest/guest_mode.dart';
import 'package:edoxlms/features/dashboard/controllers/dashboard_controller.dart';
import 'package:edoxlms/features/dashboard/models/dashboard_models.dart';
import 'package:edoxlms/features/dashboard/screens/home/home.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/members/controllers/member_controller.dart';
import 'package:edoxlms/features/members/models/member_model.dart';
import 'package:edoxlms/features/members/screens/members/members.dart';
import 'package:edoxlms/features/personalization/controllers/theme_controller.dart';
import 'package:edoxlms/features/personalization/screens/settings/settings.dart';
import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/features/seats/screens/seat_details/seat_details.dart';
import 'package:edoxlms/features/seats/screens/seat_group/seat_group.dart';
import 'package:edoxlms/features/seats/screens/seats/seats.dart';
import 'package:edoxlms/utils/helpers/helper_function.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

LibraryModel library({String role = 'owner', Map<String, bool> permissions = const {}, bool trial = true}) {
  return LibraryModel.fromJson({
    'id': 'lib1',
    'name': 'Shiv Library',
    'address': 'Main Road, Patna',
    'is_trial': trial,
    'access_until': DateTime.now().add(const Duration(days: 12)).toUtc().toIso8601String(),
    'role': role,
    'permissions': permissions,
  });
}

MemberModel member(String id, String name, int daysLeft, {String? seat}) => MemberModel.fromJson({
  'id': id,
  'full_name': name,
  'mobile': '98765000${id.padLeft(2, '0')}',
  'gender': 'female',
  'member_shifts': [
    {
      'id': 'ms-$id',
      'shift_id': 'm',
      'seat_id': seat == null ? null : 'seat-$seat',
      'seat': seat == null ? null : {'label': seat},
      'start_date': XHelperFunctions.toDbDate(XHelperFunctions.todayInIndia().subtract(const Duration(days: 30))),
      'end_date': XHelperFunctions.toDbDate(XHelperFunctions.todayInIndia().add(Duration(days: daysLeft))),
      'shift': {
        'type': 'morning',
        'name': 'Morning',
        'start_time': '07:00:00',
        'end_time': '14:00:00',
        'default_fee': 500,
        'enabled': true,
      },
    },
  ],
  'created_at': '2026-11-01T10:00:00Z',
});

/// A signed-in user of [lib] (not Guest mode).
Future<List<Override>> overrides(LibraryModel lib, {List<Override> extra = const []}) async => [
  ...await baseOverrides(),
  guestModeProvider.overrideWithValue(false),
  currentLibraryProvider.overrideWithValue(lib),
  currentLibraryIdProvider.overrideWithValue(lib.id),
  myLibrariesProvider.overrideWith((ref) async => [lib]),
  notificationsProvider.overrideWith((ref) async => const []),
  ...extra,
];

void main() {
  final summary = DashboardSummary.fromJson({
    'can_see_money': true,
    'monthly_revenue': 45000,
    'today_revenue': 1500,
    'pending_fees': 2500,
    'total_members': 42,
    'active_members': 38,
    'total_seats': 50,
    'expired_plans': 4,
    'revenue_by_month': [
      {'month': '2026-10', 'amount': 40000},
      {'month': '2026-11', 'amount': 45000},
    ],
    'expired_with_seat': [
      {'id': 'm9', 'full_name': 'Old Member', 'seat': 'B2', 'plan_end': '2026-11-01'},
    ],
    'recent_activities': const [],
  });

  testWidgets('Home shows the library, revenue, cards, quick actions and expired prompt', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    addTearDown(tester.view.reset);
    await pumpScreen(
      tester,
      const HomeScreen(),
      await overrides(library(), extra: [dashboardProvider.overrideWith((ref) async => summary)]),
    );

    expect(find.text('Shiv Library'), findsOneWidget);
    expect(find.textContaining('Free trial'), findsOneWidget);
    expect(find.text('₹45,000'), findsWidgets);
    expect(find.text('Total members'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('These members are expired. Remove them from their seats?'), findsOneWidget);
    for (final action in ['Assign Seat', 'Collect Fee', 'Renew Plan', 'Add Member']) {
      expect(find.text(action), findsOneWidget);
    }
  });

  testWidgets('staff without money permissions see no revenue and only their actions', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    addTearDown(tester.view.reset);
    final staffSummary = DashboardSummary.fromJson({
      'can_see_money': false,
      'total_members': 42,
      'active_members': 38,
      'total_seats': 50,
      'expired_plans': 4,
    });
    await pumpScreen(
      tester,
      const HomeScreen(),
      await overrides(
        library(role: 'staff', permissions: {'add_members': true}),
        extra: [dashboardProvider.overrideWith((ref) async => staffSummary)],
      ),
    );

    expect(find.text('Monthly revenue'), findsNothing);
    expect(find.text('Add Member'), findsOneWidget);
    expect(find.text('Collect Fee'), findsNothing);
    expect(find.text('Assign Seat'), findsNothing);
  });

  testWidgets('Members list filters by status and search', (tester) async {
    await pumpScreen(
      tester,
      const MembersScreen(),
      await overrides(
        library(),
        extra: [
          membersProvider.overrideWith(
            (ref) async => [
              member('1', 'Asha Verma', 20, seat: 'A1'),
              member('2', 'Bina Rai', 3, seat: 'A2'),
              member('3', 'Chitra Das', -5),
              member('4', 'Divya Jain', 15),
            ],
          ),
        ],
      ),
    );

    // Present (checked in today) is the default: nobody has come yet.
    expect(find.text('Nobody has checked in today'), findsOneWidget);
    expect(find.text('Asha Verma'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.text('Asha Verma'), findsOneWidget);
    expect(find.text('Chitra Das'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Expired'));
    await tester.pumpAndSettle();
    expect(find.text('Chitra Das'), findsOneWidget);
    expect(find.text('Asha Verma'), findsNothing);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Unassigned'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Unassigned'));
    await tester.pumpAndSettle();
    expect(find.text('Divya Jain'), findsOneWidget);
    expect(find.text('Bina Rai'), findsNothing);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.enterText(find.byType(TextField), 'bina');
    await tester.pumpAndSettle();
    expect(find.text('Bina Rai'), findsOneWidget);
    expect(find.text('Asha Verma'), findsNothing);
  });

  List<Override> seatOverrides(List<ShiftModel> shifts, List<SeatModel> seats, DateTime today) => [
    seatsProvider.overrideWith((ref) async => seats),
    allShiftsProvider.overrideWith((ref) async => shifts),
    assignmentsProvider.overrideWith(
      (ref) async => [
        SeatAssignment(
          id: 'x',
          memberId: 'x',
          memberName: 'Asha',
          shiftId: 'm',
          seatId: 'a1',
          startDate: today,
          endDate: today.add(const Duration(days: 20)),
        ),
      ],
    ),
  ];

  testWidgets('Seat cards show every shift with the member sitting there, and the shift filter', (tester) async {
    tester.view.physicalSize = const Size(1000, 2000);
    addTearDown(tester.view.reset);
    const shifts = [
      ShiftModel(
        id: 'm',
        type: ShiftType.morning,
        name: 'Morning',
        startTime: '07:00:00',
        endTime: '14:00:00',
        defaultFee: 500,
        enabled: true,
      ),
      ShiftModel(
        id: 'e',
        type: ShiftType.evening,
        name: 'Evening',
        startTime: '14:00:00',
        endTime: '19:00:00',
        defaultFee: 500,
        enabled: true,
      ),
    ];
    const seats = [
      SeatModel(id: 'a1', series: 'A', number: 1, label: 'A1'),
      SeatModel(id: 'a2', series: 'A', number: 2, label: 'A2'),
      SeatModel(id: 'b1', series: 'B', number: 1, label: 'B1', underMaintenance: true),
    ];
    final today = XHelperFunctions.todayInIndia();
    final extra = await overrides(library(), extra: seatOverrides(shifts, seats, today));

    // Seats: one card per group with its counts; no seat grid here.
    await pumpScreen(tester, const SeatsScreen(), extra);
    expect(find.byKey(const ValueKey('seat_group_A')), findsOneWidget);
    expect(find.byKey(const ValueKey('seat_group_B')), findsOneWidget);
    expect(find.text('Seats 1–2'), findsOneWidget);
    expect(find.text('A1'), findsNothing);
    Finder inGroup(String group, String text) =>
        find.descendant(of: find.byKey(ValueKey('seat_group_$group')), matching: find.text(text));
    expect(inGroup('A', '2 Total'), findsOneWidget);
    expect(inGroup('A', '1 Free'), findsOneWidget); // A2 (A1 is taken in the morning)
    expect(inGroup('A', '1 Occupied'), findsOneWidget);
    expect(inGroup('B', '1 Maintenance'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // total of all groups
    await tester.tap(find.widgetWithText(ChoiceChip, 'Evening'));
    await tester.pumpAndSettle();
    expect(inGroup('A', '2 Free'), findsOneWidget);
    expect(find.text(shifts[1].timeLabel), findsOneWidget); // the chips show the timings

    // A group's seats, with every shift and the member sitting there, and the shift filter.
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, const SeatGroupScreen(name: 'a'), extra);
    expect(find.text('A has 1–2'), findsOneWidget);
    expect(find.text('A1'), findsOneWidget);
    expect(find.text('B1'), findsNothing); // other groups are not here
    // A1: Morning taken by Asha, Evening free.
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('1/2 free'), findsOneWidget); // two cards per row on a phone: short badge
    // All shifts: total 2, free in all 1 (A2), occupied 1 (A1), maintenance 0.
    expect(find.text('2'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(2));

    // Evening filter: A1 is free in the evening (Asha has it only in the morning).
    await tester.tap(find.widgetWithText(ChoiceChip, 'Evening'));
    await tester.pumpAndSettle();
    expect(find.text('Asha'), findsNothing);
    expect(find.text('2'), findsNWidgets(2)); // total 2, A1 and A2 free
  });

  testWidgets('Seat details show each shift today and every booking', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    addTearDown(tester.view.reset);
    const shifts = [
      ShiftModel(
        id: 'm',
        type: ShiftType.morning,
        name: 'Morning',
        startTime: '07:00:00',
        endTime: '14:00:00',
        defaultFee: 500,
        enabled: true,
      ),
      ShiftModel(
        id: 'e',
        type: ShiftType.evening,
        name: 'Evening',
        startTime: '14:00:00',
        endTime: '19:00:00',
        defaultFee: 500,
        enabled: true,
      ),
    ];
    const seats = [
      SeatModel(id: 'a1', series: 'A', number: 1, label: 'A1'),
      SeatModel(id: 'a2', series: 'A', number: 2, label: 'A2'),
      SeatModel(id: 'b1', series: 'B', number: 1, label: 'B1', underMaintenance: true),
    ];
    final today = XHelperFunctions.todayInIndia();
    await pumpScreen(
      tester,
      const SeatDetailsScreen(seatId: 'a1'),
      await overrides(library(), extra: seatOverrides(shifts, seats, today)),
    );

    expect(find.text('Seat A1'), findsOneWidget);
    expect(find.text('Free in 1 of 2 shifts'), findsOneWidget);
    expect(find.text('Asha'), findsNWidgets(2)); // today's Morning row + the bookings list
    expect(find.text('Free'), findsOneWidget); // Evening today
    expect(find.text('Active'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Under maintenance'), 200);
    expect(find.text('Under maintenance'), findsOneWidget); // owner's maintenance switch
  });

  testWidgets('Settings theme switch changes the theme', (tester) async {
    final ov = await overrides(library());
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: ov,
        child: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            return const MaterialApp(home: SettingsScreen());
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Library profile'), findsOneWidget); // owner sees library settings
    expect(find.byKey(const ValueKey('switch_role')), findsOneWidget); // Switch without logging out
    await tester.scrollUntilVisible(find.text('Dark'), 200);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -150)); // clear of the bottom bar
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(widgetRef.read(themeControllerProvider), ThemeMode.dark);
  });

  group('Small phone (320 x 640): no overflow, light and dark', () {
    const shifts = [
      ShiftModel(
        id: 'm',
        type: ShiftType.morning,
        name: 'Morning',
        startTime: '07:00:00',
        endTime: '14:00:00',
        defaultFee: 500,
        enabled: true,
      ),
      ShiftModel(
        id: 'e',
        type: ShiftType.evening,
        name: 'Evening',
        startTime: '14:00:00',
        endTime: '19:00:00',
        defaultFee: 500,
        enabled: true,
      ),
    ];
    const seats = [
      SeatModel(id: 'a1', series: 'A', number: 1, label: 'A1'),
      SeatModel(id: 'a2', series: 'A', number: 2, label: 'A2'),
    ];
    final screens = <String, Widget>{
      'Home': const HomeScreen(),
      'Members': const MembersScreen(),
      'Seats': const SeatsScreen(),
      'Seat group': const SeatGroupScreen(name: 'A'),
      'Seat details': const SeatDetailsScreen(seatId: 'a1'),
      'Settings': const SettingsScreen(),
    };
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final entry in screens.entries) {
        testWidgets('${entry.key} (${mode.name})', (tester) async {
          tester.view
            ..physicalSize = const Size(320, 640)
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final today = XHelperFunctions.todayInIndia();
          await tester.pumpWidget(
            ProviderScope(
              overrides: await overrides(
                library(),
                extra: [
                  dashboardProvider.overrideWith((ref) async => summary),
                  membersProvider.overrideWith(
                    (ref) async => [
                      member('1', 'Asha Verma with a very long family name', 20, seat: 'A1'),
                      member('2', 'Bina Rai', 3),
                    ],
                  ),
                  ...seatOverrides(shifts, seats, today),
                ],
              ),
              child: MaterialApp(
                theme: XAppTheme.lightTheme,
                darkTheme: XAppTheme.darkTheme,
                themeMode: mode,
                home: entry.value,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
