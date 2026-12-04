import 'package:edoxlms/features/insights/models/insights_report.dart';
import 'package:edoxlms/features/insights/screens/insights.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// A report as library_insights_report returns it.
final report = InsightsReport.fromJson({
  'current': {
    'income': 1988,
    'expenses': 1405,
    'salaries': 14,
    'new_members': 3,
    'renewals': 1,
    'payments': 4,
    'paying_members': 3,
  },
  'previous': {
    'income': 1000,
    'expenses': 1500,
    'salaries': 0,
    'new_members': 3,
    'renewals': 0,
    'payments': 3,
    'paying_members': 3,
  },
  'payment_list': [
    {
      'id': 'p1',
      'member_id': 'm-aditya',
      'member_name': 'aditya',
      'kind': 'renewal',
      'method': 'upi',
      'amount': 488,
      'paid_at': '2026-11-21T05:08:25Z',
      'shifts': ['Evening'],
    },
    {
      'id': 'p2',
      'member_id': 'm-priyas',
      'member_name': 'Priyas Moral',
      'kind': 'new',
      'method': 'cash',
      'amount': 900,
      'paid_at': '2026-11-20T23:55:08Z',
      'shifts': ['Morning', 'Evening'],
    },
  ],
  'expense_list': [
    {'id': 'e1', 'date': '2026-11-21', 'category': 'Electricity', 'amount': 1405, 'note': null, 'is_salary': false},
    {'id': 'e2', 'date': '2026-11-21', 'category': 'Staff salary', 'amount': 14, 'note': 'Ramesh', 'is_salary': true},
  ],
  'by_method': [
    {'key': 'cash', 'amount': 1200, 'count': 2},
    {'key': 'upi', 'amount': 788, 'count': 2},
  ],
  'by_kind': [
    {'key': 'new', 'amount': 1500, 'count': 3},
    {'key': 'renewal', 'amount': 488, 'count': 1},
  ],
  'by_shift': [
    {'key': 'Evening', 'amount': 1088, 'count': 2},
    {'key': 'Morning', 'amount': 900, 'count': 3},
  ],
  'total_seats': 20,
  'occupancy': [
    {'shift_id': 's1', 'shift_name': 'Complete', 'booked': []},
    {
      'shift_id': 's2',
      'shift_name': 'Morning',
      'booked': [
        {'seat_id': 'a1', 'seat_label': 'A1', 'member_id': 'm-priyas', 'member_name': 'Priyas Moral'},
      ],
    },
    {
      'shift_id': 's3',
      'shift_name': 'Evening',
      'booked': [
        {'seat_id': 'a5', 'seat_label': 'A5', 'member_id': 'm-priyas', 'member_name': 'Priyas Moral'},
        {'seat_id': 'a7', 'seat_label': 'A7', 'member_id': 'm-aditya', 'member_name': 'aditya'},
      ],
    },
  ],
  'empty_seats': [
    {'seat_id': 'a2', 'seat_label': 'A2'},
  ],
  'active_members': 3,
  'expiring_soon': [
    {'member_id': 'm-aarav', 'member_name': 'aarav', 'shift_name': 'Morning', 'end_date': '2026-11-25'},
  ],
  'expired': [],
  'lapsed': [
    {'member_id': 'm-old', 'member_name': 'Old Member', 'shift_name': 'Night', 'end_date': '2026-11-10'},
  ],
  'months': [
    for (var m = 6; m <= 11; m++)
      {'month': '2026-${m.toString().padLeft(2, '0')}', 'income': m * 100, 'expenses': m * 50, 'new_members': m - 5},
  ],
});

void main() {
  group('Periods', () {
    test('week is Monday to Sunday; month is the calendar month', () {
      final week = InsightsPeriod.week(DateTime(2026, 11, 21)); // Saturday
      expect(week.from, DateTime(2026, 11, 16));
      expect(week.to, DateTime(2026, 11, 22));
      final month = InsightsPeriod.month(DateTime(2026, 2, 10));
      expect(month.from, DateTime(2026, 2, 1));
      expect(month.to, DateTime(2026, 2, 28));
    });

    test('previous / next move by the same length (months by a calendar month)', () {
      expect(InsightsPeriod.month(DateTime(2026, 3, 5)).shift(-1).from, DateTime(2026, 2, 1));
      expect(InsightsPeriod.day(DateTime(2026, 11, 1)).shift(-1).from, DateTime(2026, 10, 31));
      final custom = InsightsPeriod.custom(DateTime(2026, 11, 1), DateTime(2026, 11, 10));
      expect(custom.days, 10);
      expect(custom.shift(-1).from, DateTime(2026, 10, 22));
      expect(custom.comparedTo, 'vs previous 10 days');
    });

    test('labels', () {
      final today = DateTime(2026, 11, 21);
      expect(InsightsPeriod.day(today).label(today), 'Today');
      expect(InsightsPeriod.month(today).label(today), 'November 2026');
      expect(InsightsPeriod.week(today).label(today), '16 Nov – 22 Nov 2026');
    });
  });

  test('change against the previous period', () {
    expect(insightsChange(1988, 1000), '+99%');
    expect(insightsChange(1405, 1500), '−6%');
    expect(insightsChange(1, 0), 'New');
    expect(insightsChange(0, 0), isNull);
    expect(insightsChange(3, 3), '0%');
  });

  test('report: profit, average, renewal rate, busiest shift', () {
    expect(report.current.profit, 1988 - 1405 - 14);
    expect(report.current.averageFee.round(), 663);
    expect(report.dueCount, 2); // 1 renewed + 1 lapsed
    expect(report.renewalRate, 0.5);
    expect(report.busiestShift!.shiftName, 'Evening');
  });

  group('Screen', () {
    Future<List<String>> pump(
      WidgetTester tester, {
      ThemeMode mode = ThemeMode.light,
      ValueChanged<DateTime>? onMonth,
    }) async {
      tester.view
        ..physicalSize = const Size(340, 2800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <String>[];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: XInsightsBody(
                  report: report,
                  period: InsightsPeriod.month(DateTime(2026, 11, 21)),
                  onPickMonth: onMonth ?? (_) {},
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/manage/members',
            builder: (context, state) {
              opened.add(state.uri.path);
              return const Scaffold(body: Text('Members page'));
            },
            routes: [
              GoRoute(
                path: ':id',
                builder: (context, state) {
                  opened.add(state.uri.path);
                  return const Scaffold(body: Text('Member page'));
                },
              ),
            ],
          ),
          GoRoute(
            path: '/manage/seats/:id',
            builder: (context, state) {
              opened.add(state.uri.path);
              return const Scaffold(body: Text('Seat page'));
            },
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: XAppTheme.lightTheme,
          darkTheme: XAppTheme.darkTheme,
          themeMode: mode,
        ),
      );
      await tester.pumpAndSettle();
      return opened;
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('shows every section with changes, no overflow (${mode.name})', (tester) async {
        await pump(tester, mode: mode);
        expect(find.text('₹1,988'), findsOneWidget); // income
        expect(find.text('+99%'), findsWidgets); // income and average per member
        // Removed from Insights on request.
        expect(find.text('Money breakdown'), findsNothing);
        expect(find.text('Seat occupancy today · 20 seats'), findsNothing);
        expect(find.text('Renewed 1 of 2'), findsOneWidget);
        expect(find.text('50%'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Income opens its payments; a payment opens the member', (tester) async {
      final opened = await pump(tester);
      await tester.tap(find.text('Income').first); // the tile (the chart legend says Income too)
      await tester.pumpAndSettle();
      expect(find.text('2 payments · ₹1,388'), findsOneWidget);
      await tester.tap(find.text('aditya'));
      await tester.pumpAndSettle();
      expect(opened, ['/manage/members/m-aditya']);
    });

    testWidgets('member tiles open their lists; Active opens Members', (tester) async {
      final opened = await pump(tester);
      await tester.tap(find.text('Expiring in 7 days'));
      await tester.pumpAndSettle();
      expect(find.text('aarav'), findsOneWidget);
      Navigator.of(tester.element(find.text('aarav'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Renewed 1 of 2'));
      await tester.pumpAndSettle();
      expect(find.text('Not renewed · Night ended 10 Nov 2026'), findsOneWidget);
      Navigator.of(tester.element(find.text('Old Member'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Active today'));
      await tester.pumpAndSettle();
      expect(opened, ['/manage/members']);
    });

    testWidgets('tapping a month in a chart opens that month', (tester) async {
      DateTime? month;
      await pump(tester, onMonth: (m) => month = m);
      await tester.tap(find.byKey(const ValueKey('bar_group_2')).first); // August
      expect(month, DateTime(2026, 8));
    });
  });
}
