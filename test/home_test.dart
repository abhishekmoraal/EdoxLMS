import 'package:edoxlms/common/widgets/animations/animations.dart';
import 'package:edoxlms/features/dashboard/controllers/dashboard_controller.dart';
import 'package:edoxlms/features/dashboard/models/dashboard_models.dart';
import 'package:edoxlms/features/dashboard/models/home_today.dart';
import 'package:edoxlms/features/dashboard/screens/home/home.dart';
import 'package:edoxlms/features/insights/screens/insights.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/members/controllers/member_controller.dart';
import 'package:edoxlms/features/members/models/member_model.dart';
import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/utils/helpers/helper_function.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers/test_app.dart';

final today = XHelperFunctions.todayInIndia();
String day(int offset) => XHelperFunctions.toDbDate(today.add(Duration(days: offset)));

const shiftJson = {
  'type': 'evening',
  'name': 'Evening',
  'start_time': '14:00:00',
  'end_time': '19:00:00',
  'default_fee': 600,
  'enabled': true,
};

MemberModel member(String id, String name, {required int endsIn, String? seat}) => MemberModel.fromJson({
  'id': id,
  'full_name': name,
  'mobile': '98765000$id',
  'gender': 'male',
  'member_shifts': [
    {
      'id': 'ms-$id',
      'shift_id': 'e',
      'seat_id': seat == null ? null : 'seat-$seat',
      'seat': seat == null ? null : {'label': seat},
      'start_date': day(-30),
      'end_date': day(endsIn),
      'shift': shiftJson,
    },
  ],
  'created_at': '2026-11-01T10:00:00Z',
});

final members = [
  member('11', 'Today Tara', endsIn: 0, seat: 'A1'),
  member('12', 'Soon Sam', endsIn: 2, seat: 'A2'),
  member('13', 'Later Lata', endsIn: 20, seat: 'A3'),
  member('14', 'No Seat Nina', endsIn: 15),
  member('15', 'Ended Esha', endsIn: -4, seat: 'A4'),
];

LibraryModel owner() => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Priyas Library',
  'address': 'Main Road',
  'is_trial': false,
  'access_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
  'role': 'owner',
});

final summary = DashboardSummary.fromJson({
  'can_see_money': true,
  'monthly_revenue': 1988,
  'today_revenue': 488,
  'pending_fees': 600,
  'total_members': 5,
  'active_members': 4,
  'total_seats': 3,
  'expired_plans': 1,
  'revenue_by_month': [
    {'month': '2026-10', 'amount': 500},
    {'month': '2026-11', 'amount': 1988},
  ],
  'expired_with_seat': [],
  'recent_activities': [],
});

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
    id: 'd',
    type: ShiftType.day,
    name: 'Day',
    startTime: '07:00:00',
    endTime: '19:00:00',
    defaultFee: 800,
    enabled: true,
  ),
  ShiftModel(
    id: 'e',
    type: ShiftType.evening,
    name: 'Evening',
    startTime: '14:00:00',
    endTime: '19:00:00',
    defaultFee: 600,
    enabled: true,
  ),
];
const seats = [
  SeatModel(id: 'a1', series: 'A', number: 1, label: 'A1'),
  SeatModel(id: 'a2', series: 'A', number: 2, label: 'A2'),
  SeatModel(id: 'a3', series: 'A', number: 3, label: 'A3', underMaintenance: true),
];
final bookings = [
  SeatAssignment(
    id: 'b1',
    memberId: '11',
    memberName: 'Today Tara',
    shiftId: 'e',
    seatId: 'a1',
    startDate: today.subtract(const Duration(days: 5)),
    endDate: today.add(const Duration(days: 5)),
  ),
];

void main() {
  group('Today list', () {
    test('groups plans ending today, in 3 days, without a seat, and fees due', () {
      final todo = HomeTodo.from(members);
      expect(todo.endingToday.map((i) => i.member.fullName), ['Today Tara']);
      expect(todo.endingSoon.map((i) => i.member.fullName), ['Soon Sam']);
      expect(todo.unassigned.map((i) => i.member.fullName), ['No Seat Nina']);
      expect(todo.feesDue.map((i) => i.member.fullName), ['Ended Esha']);
      expect(todo.total, 4);
      expect(todo.feesDueAmount, 600);
    });

    test('nothing to do', () {
      expect(HomeTodo.from([member('1', 'Fine Farah', endsIn: 20, seat: 'A1')]).isEmpty, isTrue);
    });
  });

  test('seats now: booked, not valid and free per shift (maintenance seats left out)', () {
    final rows = HomeShiftSeats.from(
      seats: seats,
      shifts: shifts,
      allShifts: shifts,
      assignments: bookings,
      today: today,
    );
    final byName = {for (final r in rows) r.shift.name: (r.booked, r.notValid, r.free)};
    expect(rows.map((r) => r.shift.name), ['Day', 'Morning', 'Evening']); // fixed shift order
    expect(byName['Evening'], (1, 0, 1)); // A1 booked, A2 free
    expect(byName['Day'], (0, 1, 1)); // A1 overlaps the Evening booking
    expect(byName['Morning'], (0, 0, 2));
  });

  group('Animations', () {
    testWidgets('count-up ends on the exact number', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: XCountUp(value: 1988, format: (v) => XHelperFunctions.formatRupees(v.round()))),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('₹1,988'), findsNothing); // still counting
      await tester.pumpAndSettle();
      expect(find.text('₹1,988'), findsOneWidget);
    });

    testWidgets('no animation when the phone asks for less motion', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Column(
              children: [
                XCountUp(value: 42, format: (v) => '${v.round()}'),
                const XFadeSlideIn(delay: Duration(seconds: 5), child: Text('Shown at once')),
              ],
            ),
          ),
        ),
      );
      expect(find.text('42'), findsOneWidget);
      expect(find.text('Shown at once'), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
    });
  });

  test('Insights opens the month or today asked for by a Home link', () {
    expect(const InsightsScreen(month: '2026-10').requested(today)!.from, DateTime(2026, 10));
    expect(const InsightsScreen(period: 'day').requested(today)!.from, today);
    expect(const InsightsScreen().requested(today), isNull);
    expect(const InsightsScreen(month: 'junk').requested(today), isNull);
  });

  group('Home screen', () {
    Future<List<String>> pumpHome(WidgetTester tester, {ThemeMode mode = ThemeMode.light, double width = 360}) async {
      tester.view
        ..physicalSize = Size(width, 3600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <String>[];
      Widget page(String name) => Scaffold(body: Text(name));
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
          GoRoute(
            path: '/insights',
            builder: (context, state) {
              opened.add(state.uri.toString());
              return page('Insights page');
            },
          ),
          GoRoute(
            path: '/manage/members',
            builder: (context, state) {
              opened.add(state.uri.toString());
              return page('Members page');
            },
            routes: [
              GoRoute(
                path: ':id',
                builder: (context, state) {
                  opened.add(state.uri.toString());
                  return page('Member page');
                },
              ),
            ],
          ),
          GoRoute(
            path: '/manage/seats',
            builder: (context, state) {
              opened.add(state.uri.toString());
              return page('Seats page');
            },
          ),
        ],
      );
      final lib = owner();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await baseOverrides(),
            currentLibraryProvider.overrideWithValue(lib),
            currentLibraryIdProvider.overrideWithValue(lib.id),
            myLibrariesProvider.overrideWith((ref) async => [lib]),
            notificationsProvider.overrideWith((ref) async => const []),
            dashboardProvider.overrideWith((ref) async => summary),
            membersProvider.overrideWith((ref) async => members),
            seatsProvider.overrideWith((ref) async => seats),
            allShiftsProvider.overrideWith((ref) async => shifts),
            assignmentsProvider.overrideWith((ref) async => bookings),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            theme: XAppTheme.lightTheme,
            darkTheme: XAppTheme.darkTheme,
            themeMode: mode,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return opened;
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final width in [320.0, 400.0]) {
        testWidgets('shows every section without overflow (${mode.name}, ${width.round()} wide)', (tester) async {
          await pumpHome(tester, mode: mode, width: width);
          expect(find.text('Search members by name, mobile or seat'), findsOneWidget);
          expect(find.text('4 to do'), findsOneWidget);
          expect(find.text('Plans ending today · 1'), findsOneWidget);
          expect(find.text('No seat yet · 1'), findsOneWidget);
          // Removed from Home on request: the seat counts and the revenue chart.
          expect(find.text('Seats now'), findsNothing);
          expect(find.text('Revenue overview'), findsNothing);
          expect(find.text('₹1,988'), findsOneWidget); // monthly revenue, counted up
          for (final action in ['Add Expense', 'Send Reminder', 'Announcement', 'Download Report']) {
            expect(find.text(action), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('Pending fees opens who owes; a name opens the member', (tester) async {
      final opened = await pumpHome(tester);
      await tester.tap(find.text('Pending fees'));
      await tester.pumpAndSettle();
      expect(find.text('Fees due · 1'), findsOneWidget);
      await tester.tap(find.text('Ended Esha').last);
      await tester.pumpAndSettle();
      expect(opened, ['/manage/members/15']);
    });

    testWidgets('number cards open their details', (tester) async {
      final opened = await pumpHome(tester);
      await tester.tap(find.text("Today's revenue"));
      await tester.pumpAndSettle();
      expect(opened.last, '/insights?period=day');
    });

    testWidgets('a to-do name opens the member', (tester) async {
      final opened = await pumpHome(tester);
      await tester.tap(find.text('No Seat Nina'));
      await tester.pumpAndSettle();
      expect(opened, ['/manage/members/14']);
    });
  });
}
