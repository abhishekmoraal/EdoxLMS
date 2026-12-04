import '../../../utils/helpers/helper_function.dart';
import 'expense_models.dart';

/// -- A month's spending: total, change against the month before, totals per category, and the 6-month trend.
class ExpenseSummary {
  const ExpenseSummary({
    required this.month,
    required this.total,
    required this.previousTotal,
    required this.byCategory,
    required this.months,
  });

  final DateTime month;
  final double total, previousTotal;

  /// (category, amount, count), largest first.
  final List<(String, double, int)> byCategory;

  /// (first day of the month, total) for the 6 months ending with [month].
  final List<(DateTime, double)> months;

  /// [expenses] covers the 6 months ending with [month].
  factory ExpenseSummary.from(List<ExpenseModel> expenses, DateTime month) {
    bool inMonth(ExpenseModel e, DateTime m) => e.spentOn.year == m.year && e.spentOn.month == m.month;
    final current = expenses.where((e) => inMonth(e, month)).toList();
    final previousMonth = DateTime(month.year, month.month - 1);
    final byCategory = <String, (double, int)>{};
    for (final e in current) {
      final (sum, n) = byCategory[e.category] ?? (0.0, 0);
      byCategory[e.category] = (sum + e.amount, n + 1);
    }
    double totalOf(Iterable<ExpenseModel> list) => list.fold(0, (sum, e) => sum + e.amount);
    return ExpenseSummary(
      month: DateTime(month.year, month.month),
      total: totalOf(current),
      previousTotal: totalOf(expenses.where((e) => inMonth(e, previousMonth))),
      byCategory: [for (final entry in byCategory.entries) (entry.key, entry.value.$1, entry.value.$2)]
        ..sort((a, b) => b.$2.compareTo(a.$2)),
      months: [
        for (var i = 5; i >= 0; i--)
          if (DateTime(month.year, month.month - i) case final m) (m, totalOf(expenses.where((e) => inMonth(e, m)))),
      ],
    );
  }
}

enum ExpenseSort { newest, highest }

/// -- Search text, one category, and the order of the list.
class ExpenseFilter {
  const ExpenseFilter({this.query = '', this.category, this.sort = ExpenseSort.newest});

  final String query;
  final String? category;
  final ExpenseSort sort;

  bool get isActive => query.trim().isNotEmpty || category != null;

  List<ExpenseModel> apply(List<ExpenseModel> expenses) {
    final q = query.trim().toLowerCase();
    final shown = expenses.where((e) {
      if (category != null && e.category != category) return false;
      if (q.isEmpty) return true;
      return e.category.toLowerCase().contains(q) ||
          (e.notes ?? '').toLowerCase().contains(q) ||
          e.amount.toStringAsFixed(0).contains(q);
    }).toList();
    shown.sort((a, b) => sort == ExpenseSort.highest ? b.amount.compareTo(a.amount) : b.spentOn.compareTo(a.spentOn));
    return shown;
  }
}

/// -- Expenses of one day, with the day's total.
class ExpenseDay {
  const ExpenseDay({required this.day, required this.expenses});

  final DateTime day;
  final List<ExpenseModel> expenses;

  double get total => expenses.fold(0, (sum, e) => sum + e.amount);

  /// "Today", "Yesterday", or "Sat, 18 Nov".
  String label(DateTime today) {
    final days = DateTime(today.year, today.month, today.day).difference(day).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    return XHelperFunctions.getFormattedDate(day, format: 'EEE, dd MMM');
  }

  /// Newest day first; keeps the order of [expenses] inside a day.
  static List<ExpenseDay> group(List<ExpenseModel> expenses) {
    final days = <DateTime, List<ExpenseModel>>{};
    for (final e in expenses) {
      days.putIfAbsent(DateTime(e.spentOn.year, e.spentOn.month, e.spentOn.day), () => []).add(e);
    }
    final keys = days.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final d in keys) ExpenseDay(day: d, expenses: days[d]!)];
  }
}

/// -- Salary tab overview: the monthly salary bill, what was paid this month, who is due, and each person's history.
class SalaryOverview {
  const SalaryOverview({
    required this.monthlyBill,
    required this.paidThisMonth,
    required this.due,
    required this.payments,
  });

  final double monthlyBill, paidThisMonth;

  /// Staff whose salary is due, longest waiting first.
  final List<SalaryStaffModel> due;

  /// All salary payments, newest first.
  final List<ExpenseModel> payments;

  double get dueAmount => due.fold(0, (sum, s) => sum + s.monthlySalary);

  factory SalaryOverview.from(List<SalaryStaffModel> staff, List<ExpenseModel> payments, DateTime today) {
    final due = staff.where((s) => s.isDue).toList()..sort((a, b) => b.daysDue(today).compareTo(a.daysDue(today)));
    return SalaryOverview(
      monthlyBill: staff.fold(0, (sum, s) => sum + s.monthlySalary),
      paidThisMonth: payments
          .where((p) => p.spentOn.year == today.year && p.spentOn.month == today.month)
          .fold(0, (sum, p) => sum + p.amount),
      due: due,
      payments: payments,
    );
  }

  /// Payments of one staff member (salary notes start with their name).
  List<ExpenseModel> historyOf(SalaryStaffModel staff) =>
      payments.where((p) => (p.notes ?? '').startsWith('${staff.name},')).toList();
}
