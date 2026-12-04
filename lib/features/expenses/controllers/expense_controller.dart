import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/expenses/expense_repository.dart';
import '../../../utils/constants/enums.dart';
import '../../insights/controllers/insights_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../models/expense_models.dart';

final customCategoriesProvider = FutureProvider<List<ExpenseCategoryModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(expenseRepositoryProvider).fetchCategories(libraryId);
});

/// -- Preset + custom category names.
final expenseCategoryNamesProvider = Provider<List<String>>((ref) {
  final custom = ref.watch(customCategoriesProvider).value ?? const [];
  return [...presetExpenseCategories, ...custom.map((c) => c.name)];
});

final salaryStaffProvider = FutureProvider<List<SalaryStaffModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(expenseRepositoryProvider).fetchSalaryStaff(libraryId);
});

/// -- Expenses of the 6 months ending with [month] (summary, category bars and trend).
final expenseMonthsProvider = FutureProvider.family<List<ExpenseModel>, DateTime>((ref, month) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref
      .watch(expenseRepositoryProvider)
      .fetchExpenseMonths(libraryId, DateTime(month.year, month.month - 5), month);
});

/// -- Every salary payment, newest first (salary dashboard and history).
final salaryPaymentsProvider = FutureProvider<List<ExpenseModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(expenseRepositoryProvider).fetchSalaryPayments(libraryId);
});

final expenseControllerProvider = Provider<ExpenseController>(ExpenseController.new);

class ExpenseController {
  ExpenseController(this._ref);

  final Ref _ref;

  ExpenseRepository get _repository => _ref.read(expenseRepositoryProvider);
  String get _libraryId => _ref.read(currentLibraryIdProvider)!;

  void _refreshExpenses() {
    _ref.invalidate(expenseMonthsProvider);
    _ref.invalidate(salaryPaymentsProvider);
    _ref.invalidate(insightsProvider);
  }

  Future<void> saveExpense({
    String? id,
    required String category,
    required double amount,
    required DateTime spentOn,
    String? notes,
  }) async {
    await _repository.saveExpense(
      _libraryId,
      id: id,
      category: category,
      amount: amount,
      spentOn: spentOn,
      notes: notes,
    );
    _refreshExpenses();
  }

  Future<void> deleteExpense(String id) async {
    await _repository.deleteExpense(id);
    _refreshExpenses();
  }

  Future<void> addCategory(String name) async {
    await _repository.addCategory(_libraryId, name);
    _ref.invalidate(customCategoriesProvider);
  }

  Future<void> saveSalaryStaff({
    String? id,
    required String name,
    required DateTime joinDate,
    required double monthlySalary,
  }) async {
    await _repository.saveSalaryStaff(_libraryId, id: id, name: name, joinDate: joinDate, monthlySalary: monthlySalary);
    _ref.invalidate(salaryStaffProvider);
  }

  Future<void> deleteSalaryStaff(String id) async {
    await _repository.deleteSalaryStaff(id);
    _ref.invalidate(salaryStaffProvider);
  }

  Future<DateTime?> paySalary(String staffId, int months) async {
    final paidUpTo = await _repository.paySalary(staffId, months);
    _ref.invalidate(salaryStaffProvider);
    _refreshExpenses();
    return paidUpTo;
  }
}
