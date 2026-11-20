import '../../../utils/helpers/helper_function.dart';

class ExpenseModel {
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
