import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/dashboard/models/dashboard_models.dart';
import '../../../features/insights/models/insights_summary.dart';
import '../../../features/library/models/library_model.dart';
import '../../../features/library/models/staff_member_model.dart';
import '../../../utils/constants/enums.dart';
import '../../../utils/helpers/helper_function.dart';
import '../supabase_client.dart';

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepository(ref.watch(supabaseClientProvider)),
);

class LibraryRepository {
  LibraryRepository(this._supabase);

  final SupabaseClient _supabase;

  /* ---------------------------- Libraries ---------------------------------*/

  /// Libraries the user owns or works at.
  Future<List<LibraryModel>> fetchMyLibraries() async {
    final rows = await _supabase.rpc('my_libraries') as List;
    return rows.cast<Map<String, dynamic>>().map(LibraryModel.fromJson).toList();
  }

  /// One library for the Administration support view (read-only).
  Future<LibraryModel> fetchLibraryForSupport(String libraryId) async {
    final row = await _supabase
        .from('libraries')
        .select('*, plan:subscription_plans(name)')
        .eq('id', libraryId)
        .single();
    return LibraryModel.fromJson({
      ...row,
      'plan_name': (row['plan'] as Map?)?['name'],
      'role': LibraryRole.support.value,
      'permissions': <String, dynamic>{},
    });
  }

  /// New library with a 1-month free trial. Returns its id.
  Future<String> createLibrary({
    required String ownerName,
    required String name,
    required String address,
    String? location,
  }) async {
    return await _supabase.rpc(
      'create_library',
      params: {'p_name': name, 'p_address': address, 'p_location': location, 'p_owner_name': ownerName},
    ) as String;
  }

  Future<void> updateLibrary(
    String libraryId, {
    required String name,
    required String address,
    String? location,
    int? reminderDaysBefore,
  }) async {
    await _supabase
        .from('libraries')
        .update({
          'name': name.trim(),
          'address': address.trim(),
          'location': (location ?? '').trim().isEmpty ? null : location!.trim(),
          'reminder_days_before': ?reminderDaysBefore,
        })
        .eq('id', libraryId);
  }

  Future<void> updateReminderDays(String libraryId, int days) async {
    await _supabase.from('libraries').update({'reminder_days_before': days}).eq('id', libraryId);
  }

  /* ---------------------------- Dashboard and insights ---------------------------------*/

  Future<DashboardSummary> fetchDashboard(String libraryId) async {
    final json = await _supabase.rpc('library_dashboard', params: {'lib': libraryId});
    return DashboardSummary.fromJson((json as Map).cast<String, dynamic>());
  }

  Future<InsightsSummary> fetchInsights(String libraryId, DateTime day) async {
    final json = await _supabase.rpc(
      'library_insights',
      params: {'lib': libraryId, 'p_day': XHelperFunctions.toDbDate(day)},
    );
    return InsightsSummary.fromJson((json as Map).cast<String, dynamic>());
  }

  /* ---------------------------- Team members (staff logins) ---------------------------------*/

  Future<List<StaffMemberModel>> fetchStaff(String libraryId) async {
    final rows = await _supabase.from('library_staff').select().eq('library_id', libraryId).order('name');
    return rows.map(StaffMemberModel.fromJson).toList();
  }

  Future<void> saveStaff(
    String libraryId, {
    String? id,
    required String name,
    required String mobile,
    required Set<StaffPermission> permissions,
  }) async {
    final columns = StaffMemberModel.toColumns(name, mobile, permissions);
    if (id == null) {
      await _supabase.from('library_staff').insert({...columns, 'library_id': libraryId});
    } else {
      await _supabase.from('library_staff').update(columns).eq('id', id);
    }
  }

  Future<void> deleteStaff(String id) async {
    await _supabase.from('library_staff').delete().eq('id', id);
  }

  /* ---------------------------- Export ---------------------------------*/

  /// All tables of one library, for the CSV export.
  Future<Map<String, List<Map<String, dynamic>>>> fetchExportData(String libraryId, {DateTime? from}) async {
    Future<List<Map<String, dynamic>>> table(String name, String select, {String? dateColumn}) async {
      var query = _supabase.from(name).select(select).eq('library_id', libraryId);
      if (from != null && dateColumn != null) query = query.gte(dateColumn, from.toUtc().toIso8601String());
      return await query;
    }

    final results = await Future.wait([
      table(
        'members',
        'full_name, mobile, gender, alt_mobile, email, address, notes, created_at, deleted_at, locker:lockers(label), '
            'member_shifts(start_date, end_date, plan_label, shift:shifts(name), seat:seats(label))',
      ),
      table(
        'payments',
        'paid_at, kind, amount, method, months, plan_label, period_start, period_end, slot_name, '
            'seat_label, collected_by_name',
        dateColumn: 'paid_at',
      ),
      table('expenses', 'spent_on, category, amount, notes', dateColumn: 'created_at'),
      table('seats', 'label, under_maintenance, deleted_at'),
      table('shifts', 'name, type, start_time, end_time, default_fee, enabled'),
    ]);
    return {
      'members': results[0],
      'payments': results[1],
      'expenses': results[2],
      'seats': results[3],
      'shifts': results[4],
    };
  }
}
