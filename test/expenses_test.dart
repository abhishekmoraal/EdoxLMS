import 'package:edoxlms/data/repositories/expenses/expense_repository.dart';
import 'package:edoxlms/features/expenses/controllers/expense_controller.dart';
import 'package:edoxlms/features/expenses/models/expense_models.dart';
import 'package:edoxlms/features/expenses/models/expense_overview.dart';
import 'package:edoxlms/features/expenses/screens/expenses.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/utils/helpers/helper_function.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

final today = XHelperFunctions.todayInIndia();
final thisMonth = DateTime(today.year, today.month);
final lastMonth = DateTime(today.year, today.month - 1);

ExpenseModel expense(String id, String category, double amount, DateTime day, [String? notes]) =>
    ExpenseModel(id: id, category: category, amount: amount, spentOn: day, notes: notes);

/// Two months of expenses; days kept inside the month whatever today is.
final expenses = [
  expense('1', 'Electricity', 1400, DateTime(today.year, today.month, 1), 'November bill'),
  expense('2', 'Rent', 5000, DateTime(today.year, today.month, 1)),
  expense('3', 'Electricity', 300, DateTime(today.year, today.month, 2), 'meter repair'),
  expense('4', ExpenseModel.salaryCategory, 6000, DateTime(today.year, today.month, 1), 'Ramesh, paid up to 30 Nov'),
  expense('5', 'Rent', 5000, DateTime(lastMonth.year, lastMonth.month, 1)),
];

final staff = [
  SalaryStaffModel(
    id: 's1',
    name: 'Ramesh',
    joinDate: DateTime(2026, 1, 1),
    monthlySalary: 6000,
    paidUpTo: today.add(const Duration(days: 9)),
  ),
  SalaryStaffModel(
    id: 's2',
    name: 'Sita',
    joinDate: DateTime(2026, 1, 1),
    monthlySalary: 4000,
    paidUpTo: today.subtract(const Duration(days: 12)),
  ),
  SalaryStaffModel(
    id: 's3',
    name: 'Gopal',
    joinDate: DateTime(2026, 1, 1),
    monthlySalary: 3000,
    paidUpTo: today.subtract(const Duration(days: 2)),
  ),
];

class FakeExpenseRepository extends ExpenseRepository {
  FakeExpenseRepository() : super(testSupabaseClient());

  final paid = <String>[];

  @override
  Future<DateTime?> paySalary(String staffId, int months) async {
    paid.add('$staffId×$months');
    return today.add(const Duration(days: 30));
  }
}

LibraryModel owner() => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Priyas Library',
  'address': 'Main Road',
  'is_trial': false,
  'access_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
  'role': 'owner',
});

void main() {
  group('Logic', () {
    test('month summary: total, last month, categories largest first, 6 months', () {
      final s = ExpenseSummary.from(expenses, thisMonth);
      expect(s.total, 12700);
      expect(s.previousTotal, 5000);
      expect(s.byCategory.map((c) => c.$1), [ExpenseModel.salaryCategory, 'Rent', 'Electricity']);
      expect(s.byCategory.last, ('Electricity', 1700.0, 2));
      expect(s.months.length, 6);
      expect(s.months.last, (thisMonth, 12700.0));
      expect(s.months[4], (lastMonth, 5000.0));
    });

    test('search, category and sort', () {
      final month = expenses.where((e) => e.spentOn.month == today.month && e.spentOn.year == today.year).toList();
      expect(const ExpenseFilter(query: 'repair').apply(month).map((e) => e.id), ['3']);
      expect(const ExpenseFilter(query: '5000').apply(month).map((e) => e.id), ['2']);
      expect(const ExpenseFilter(category: 'Electricity').apply(month).map((e) => e.id).toSet(), {'1', '3'});
      expect(const ExpenseFilter(sort: ExpenseSort.highest).apply(month).first.id, '4');
    });

    test('days are grouped newest first with totals', () {
      final days = ExpenseDay.group(
        const ExpenseFilter().apply(expenses.where((e) => e.spentOn.month == today.month).toList()),
      );
      expect(days.first.day, DateTime(today.year, today.month, 2));
      expect(days.last.total, 1400 + 5000 + 6000);
      expect(ExpenseDay(day: today, expenses: const []).label(today), 'Today');
      expect(ExpenseDay(day: today.subtract(const Duration(days: 1)), expenses: const []).label(today), 'Yesterday');
    });

    test('salary overview: bill, paid this month, due longest first, history', () {
      final o = SalaryOverview.from(staff, expenses.where((e) => e.isSalary).toList(), today);
      expect(o.monthlyBill, 13000);
      expect(o.paidThisMonth, 6000);
      expect(o.due.map((s) => s.name), ['Sita', 'Gopal']);
      expect(o.dueAmount, 7000);
      expect(staff[1].daysDue(today), 12);
      expect(staff[0].daysDue(today), 0);
      expect(o.historyOf(staff[0]).map((p) => p.id), ['4']);
      expect(o.historyOf(staff[1]), isEmpty);
    });
  });

  group('Screen', () {
    Future<FakeExpenseRepository> pump(
      WidgetTester tester, {
      ThemeMode mode = ThemeMode.light,
      double width = 400,
    }) async {
      tester.view
        ..physicalSize = Size(width, 3000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeExpenseRepository();
      final lib = owner();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await baseOverrides(),
            currentLibraryProvider.overrideWithValue(lib),
            currentLibraryIdProvider.overrideWithValue(lib.id),
            expenseRepositoryProvider.overrideWithValue(repository),
            expenseMonthsProvider.overrideWith((ref, month) async => expenses),
            customCategoriesProvider.overrideWith((ref) async => const []),
            salaryStaffProvider.overrideWith((ref) async => staff),
            salaryPaymentsProvider.overrideWith((ref) async => expenses.where((e) => e.isSalary).toList()),
          ],
          child: MaterialApp(
            scaffoldMessengerKey: XLoaders.messengerKey,
            theme: XAppTheme.lightTheme,
            darkTheme: XAppTheme.darkTheme,
            themeMode: mode,
            home: const ExpensesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repository;
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final width in [320.0, 400.0]) {
        testWidgets('both tabs without overflow (${mode.name}, ${width.round()} wide)', (tester) async {
          await pump(tester, mode: mode, width: width);
          expect(find.text('₹12,700'), findsOneWidget); // counted up
          expect(find.text('Last 6 months'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Staff salaries'));
          await tester.pumpAndSettle();
          expect(find.text('Salary bill / month'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('a category bar filters the list; tap again for all', (tester) async {
      await pump(tester);
      expect(find.textContaining('Rent · '), findsOneWidget);
      await tester.tap(find.text('Electricity').first); // the bar
      await tester.pumpAndSettle();
      expect(find.text('✓ Electricity'), findsOneWidget);
      expect(find.textContaining('Rent · '), findsNothing);
      expect(find.textContaining('Electricity · '), findsNWidgets(2));
      await tester.tap(find.text('✓ Electricity'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Rent · '), findsOneWidget);
    });

    testWidgets('search finds notes; days show their totals', (tester) async {
      await pump(tester);
      expect(find.text('₹12,400'), findsOneWidget); // day 1 total
      await tester.enterText(find.byKey(const ValueKey('expense_search')), 'repair');
      await tester.pumpAndSettle();
      expect(find.textContaining('Electricity · ₹300'), findsOneWidget);
      expect(find.textContaining('Rent · '), findsNothing);
    });

    testWidgets('tapping a month in the trend opens that month', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('bar_group_4'))); // last month
      await tester.pumpAndSettle();
      expect(find.text(XHelperFunctions.getFormattedDate(lastMonth, format: 'MMMM yyyy')), findsOneWidget);
    });

    testWidgets('salary: due days, history on tap, Pay all due pays everyone due', (tester) async {
      final repository = await pump(tester);
      await tester.tap(find.text('Staff salaries'));
      await tester.pumpAndSettle();
      expect(find.text('Due 12 days'), findsOneWidget);
      expect(find.text('2 due · ₹7,000 for a month'), findsOneWidget);

      await tester.tap(find.text('Ramesh'));
      await tester.pumpAndSettle();
      expect(find.text('Ramesh · salary history'), findsOneWidget);
      expect(find.text('1 payment · ₹6,000'), findsOneWidget);
      Navigator.of(tester.element(find.text('Ramesh · salary history'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('pay_all_due')));
      // The button shows its spinner while the dialog is open, so step time instead of waiting to settle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Pay 1 month to 2 staff?'), findsOneWidget);
      await tester.tap(find.text('Pay all'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(repository.paid, ['s2×1', 's3×1']);
      await tester.pump(const Duration(seconds: 4)); // let the snack bar go
    });
  });
}
