import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/expenses/models/expense_models.dart';
import '../../../utils/helpers/helper_function.dart';
import '../guest/guest_mode.dart';

final expenseRepositoryProvider = Provider<ExpenseRepository>(
  (ref) => ExpenseRepository(ref.watch(dataClientProvider)),
);

class ExpenseRepository {
  ExpenseRepository(this._supabase);

  final SupabaseClient _supabase;

  /* ---------------------------- Expenses ---------------------------------*/

  /// Expenses from the first day of [fromMonth] to the end of [toMonth] (for the 6-month trend).
  Future<List<ExpenseModel>> fetchExpenseMonths(String libraryId, DateTime fromMonth, DateTime toMonth) async {
    final rows = await _supabase
        .from('expenses')
        .select()
        .eq('library_id', libraryId)
        .gte('spent_on', XHelperFunctions.toDbDate(DateTime(fromMonth.year, fromMonth.month)))
        .lt('spent_on', XHelperFunctions.toDbDate(DateTime(toMonth.year, toMonth.month + 1)))
        .order('spent_on', ascending: false);
    return rows.map(ExpenseModel.fromJson).toList();
  }

  /// Salary payments ("Staff salary" expenses), newest first.
  Future<List<ExpenseModel>> fetchSalaryPayments(String libraryId) async {
    final rows = await _supabase
        .from('expenses')
        .select()
        .eq('library_id', libraryId)
        .eq('category', ExpenseModel.salaryCategory)
        .order('spent_on', ascending: false)
        .order('created_at', ascending: false)
        .limit(500);
    return rows.map(ExpenseModel.fromJson).toList();
  }

  Future<void> saveExpense(
    String libraryId, {
    String? id,
    required String category,
    required double amount,
    required DateTime spentOn,
    String? notes,
  }) async {
    final columns = {
      'category': category.trim(),
      'amount': amount,
      'spent_on': XHelperFunctions.toDbDate(spentOn),
      'notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
    };
    if (id == null) {
      await _supabase.from('expenses').insert({
        ...columns,
        'library_id': libraryId,
        'created_by': _supabase.auth.currentUser?.id,
      });
    } else {
      await _supabase.from('expenses').update(columns).eq('id', id);
    }
  }

  Future<void> deleteExpense(String id) async {
    await _supabase.from('expenses').delete().eq('id', id);
  }

  /* ---------------------------- Custom categories ---------------------------------*/

  Future<List<ExpenseCategoryModel>> fetchCategories(String libraryId) async {
    final rows = await _supabase
        .from('expense_categories')
        .select()
        .eq('library_id', libraryId)
        .order('name', ascending: true);
    return rows.map(ExpenseCategoryModel.fromJson).toList();
  }

  Future<void> addCategory(String libraryId, String name) async {
    await _supabase.from('expense_categories').insert({'library_id': libraryId, 'name': name.trim()});
  }

  /* ---------------------------- Staff salaries ---------------------------------*/

  Future<List<SalaryStaffModel>> fetchSalaryStaff(String libraryId) async {
    final rows = await _supabase
        .from('salary_staff')
        .select()
        .eq('library_id', libraryId)
        .order('name', ascending: true);
    return rows.map(SalaryStaffModel.fromJson).toList();
  }

  Future<void> saveSalaryStaff(
    String libraryId, {
    String? id,
    required String name,
    required DateTime joinDate,
    required double monthlySalary,
  }) async {
    final columns = {
      'name': name.trim(),
      'join_date': XHelperFunctions.toDbDate(joinDate),
      'monthly_salary': monthlySalary,
    };
    if (id == null) {
      await _supabase.from('salary_staff').insert({...columns, 'library_id': libraryId});
    } else {
      await _supabase.from('salary_staff').update(columns).eq('id', id);
    }
  }

  Future<void> deleteSalaryStaff(String id) async {
    await _supabase.from('salary_staff').delete().eq('id', id);
  }

  /// Records the salary as an expense and moves "paid up to" forward. Returns the new date.
  Future<DateTime?> paySalary(String staffId, int months) async {
    final result = await _supabase.rpc('pay_salary', params: {'p_staff': staffId, 'p_months': months});
    return XHelperFunctions.parseDbDate(result);
  }
}
