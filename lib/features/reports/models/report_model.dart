import '../../../utils/constants/enums.dart';
import '../../../utils/helpers/helper_function.dart';

/// -- The period of a report: a whole month, or a date range (India dates, both days included).
class ReportPeriod {
  const ReportPeriod._(this.from, this.to, this.isMonth);

  /// The whole month of [month] (any day in it).
  factory ReportPeriod.month(DateTime month) {
    final first = DateTime(month.year, month.month);
    return ReportPeriod._(first, DateTime(month.year, month.month + 1, 0), true);
  }

  factory ReportPeriod.range(DateTime from, DateTime to) {
    if (to.isBefore(from)) throw 'The "To" date must be on or after the "From" date.';
    return ReportPeriod._(DateTime(from.year, from.month, from.day), DateTime(to.year, to.month, to.day), false);
  }

  final DateTime from, to;
  final bool isMonth;

  /// "Nov-2026", or "01-11-2026_to_15-11-2026" (used in file names).
  String get fileLabel => isMonth
      ? XHelperFunctions.getFormattedDate(from, format: 'MMM-yyyy')
      : '${XReport.date(from)}_to_${XReport.date(to)}';
}

/// -- One payment row (sheet "Members & Payments").
class ReportPayment {
  const ReportPayment({
    this.memberName,
    this.mobile,
    this.shift,
    this.seat,
    required this.paidAt,
    required this.amount,
    this.method,
    this.startDate,
    this.endDate,
  });

  final String? memberName, mobile, shift, seat, method;
  final DateTime paidAt;
  final double amount;
  final DateTime? startDate, endDate;

  factory ReportPayment.fromJson(Map<String, dynamic> json) => ReportPayment(
    memberName: XReport.text(json['member_name']),
    mobile: XReport.text(json['mobile']),
    shift: XReport.text(json['shift']),
    seat: XReport.text(json['seat']),
    paidAt: DateTime.parse(json['paid_at'] as String),
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    method: XReport.text(json['method']) == null ? null : PaymentMethod.fromValue(json['method'] as String).label,
    startDate: XHelperFunctions.parseDbDate(json['start_date']),
    endDate: XHelperFunctions.parseDbDate(json['end_date']),
  );
}

/// -- One expense or salary row.
class ReportExpense {
  const ReportExpense({required this.date, this.name, required this.amount, this.note});

  final DateTime date;

  /// Category (expenses) or staff name (salaries).
  final String? name;
  final double amount;
  final String? note;

  factory ReportExpense.fromJson(Map<String, dynamic> json, String nameKey) => ReportExpense(
    date: XHelperFunctions.parseDbDate(json['date'])!,
    name: XReport.text(json[nameKey]),
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    note: XReport.text(json['note']),
  );
}

/// -- Report data of one library for one period (from the library_report database function).
class LibraryReport {
  const LibraryReport({
    required this.libraryName,
    required this.income,
    required this.expensesTotal,
    required this.salariesTotal,
    required this.activeMembers,
    this.payments = const [],
    this.expenses = const [],
    this.salaries = const [],
  });

  final String libraryName;
  final double income, expensesTotal, salariesTotal;
  final int activeMembers;
  final List<ReportPayment> payments;
  final List<ReportExpense> expenses, salaries;

  /// Income − Expenses − Staff Salary.
  double get profit => income - expensesTotal - salariesTotal;

  factory LibraryReport.fromJson(Map<String, dynamic> json) {
    final summary = (json['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    List<Map<String, dynamic>> rows(String key) => ((json[key] as List?) ?? const []).cast<Map<String, dynamic>>();
    double number(Object? value) => (value as num?)?.toDouble() ?? 0;
    return LibraryReport(
      libraryName: json['library_name'] as String? ?? 'Library',
      income: number(summary['income']),
      expensesTotal: number(summary['expenses']),
      salariesTotal: number(summary['salaries']),
      activeMembers: (summary['active_members'] as num?)?.toInt() ?? 0,
      payments: rows('payments').map(ReportPayment.fromJson).toList(),
      expenses: rows('expenses').map((e) => ReportExpense.fromJson(e, 'category')).toList(),
      salaries: rows('salaries').map((e) => ReportExpense.fromJson(e, 'staff_name')).toList(),
    );
  }
}

/// -- Shared formatting for the report files.
class XReport {
  XReport._();

  /// dd-MM-yyyy
  static String date(DateTime date) => XHelperFunctions.getFormattedDate(date, format: 'dd-MM-yyyy');

  /// A text value, or null when empty (an empty cell, never "null").
  static String? text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty || text == 'null' ? null : text;
  }

  /// `LibraryName_Report_period.extension`, e.g. Priyas_Library_Report_Nov-2026.xlsx
  static String fileName(String libraryName, ReportPeriod period, String extension) {
    final name = libraryName.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return '${name.isEmpty ? 'Library' : name}_Report_${period.fileLabel}.$extension';
  }
}
