import '../../../utils/helpers/helper_function.dart';

class ExpenseModel {
  /// Category of the expenses pay_salary records (note: `Name, paid up to 30 Nov 2026`).
  static const salaryCategory = 'Staff salary';

  const ExpenseModel({
    required this.id,
    required this.category,
    required this.amount,
    required this.spentOn,
    this.notes,
  });

  final String id, category;
  final double amount;
  final DateTime spentOn;
  final String? notes;

  bool get isSalary => category == salaryCategory;

  factory ExpenseModel.fromJson(Map<String, dynamic> json) {
    return ExpenseModel(
      id: json['id'] as String,
      category: json['category'] as String,
      amount: (json['amount'] as num).toDouble(),
      spentOn: XHelperFunctions.parseDbDate(json['spent_on'])!,
      notes: json['notes'] as String?,
    );
  }
}

class ExpenseCategoryModel {
  const ExpenseCategoryModel({required this.id, required this.name});

  final String id, name;

  factory ExpenseCategoryModel.fromJson(Map<String, dynamic> json) {
    return ExpenseCategoryModel(id: json['id'] as String, name: json['name'] as String);
  }
}

/// -- Salary record of a staff member (not a login).
class SalaryStaffModel {
  const SalaryStaffModel({
    required this.id,
    required this.name,
    required this.joinDate,
    required this.monthlySalary,
    this.paidUpTo,
  });

  final String id, name;
  final DateTime joinDate;
  final double monthlySalary;
  final DateTime? paidUpTo;

  /// Salary is due when "paid up to" is before today.
  bool get isDue => paidUpTo == null || paidUpTo!.isBefore(XHelperFunctions.todayInIndia());

  /// Days the salary has been due (0 when paid): since "paid up to", or since joining when never paid.
  int daysDue(DateTime today) {
    if (!isDue) return 0;
    final since = paidUpTo ?? joinDate.subtract(const Duration(days: 1));
    final days = today.difference(since).inDays;
    return days < 0 ? 0 : days;
  }

  factory SalaryStaffModel.fromJson(Map<String, dynamic> json) {
    return SalaryStaffModel(
      id: json['id'] as String,
      name: json['name'] as String,
      joinDate: XHelperFunctions.parseDbDate(json['join_date'])!,
      monthlySalary: (json['monthly_salary'] as num).toDouble(),
      paidUpTo: XHelperFunctions.parseDbDate(json['paid_up_to']),
    );
  }
}
