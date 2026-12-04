import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/dashboard/models/dashboard_models.dart';
import '../../../features/insights/models/insights_report.dart';
import '../../../features/library/models/library_model.dart';
import '../../../features/library/models/staff_member_model.dart';
import '../../../utils/constants/enums.dart';
import '../../../utils/helpers/helper_function.dart';
import '../guest/guest_mode.dart';

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepository(ref.watch(dataClientProvider)),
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
    double? latitude,
    double? longitude,
  }) async {
    return await _supabase.rpc(
      'create_library',
      params: {
        'p_name': name,
        'p_address': address,
        'p_location': location,
        'p_owner_name': ownerName,
        'p_latitude': latitude,
        'p_longitude': longitude,
      },
    ) as String;
  }

  Future<void> updateLibrary(
    String libraryId, {
    required String name,
    required String address,
    String? location,
    int? reminderDaysBefore,
    double? latitude,
    double? longitude,
  }) async {
    await _supabase
        .from('libraries')
        .update({
          'name': name.trim(),
          'address': address.trim(),
          'location': (location ?? '').trim().isEmpty ? null : location!.trim(),
          'reminder_days_before': ?reminderDaysBefore,
          'latitude': ?latitude,
          'longitude': ?longitude,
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

  /// Insights of a period compared with the period before, with the records behind every number.
  Future<InsightsReport> fetchInsights(String libraryId, DateTime from, DateTime to) async {
    final json = await _supabase.rpc(
      'library_insights_report',
      params: {'lib': libraryId, 'p_from': XHelperFunctions.toDbDate(from), 'p_to': XHelperFunctions.toDbDate(to)},
    );
    return InsightsReport.fromJson((json as Map).cast<String, dynamic>());
  }

  /* ---------------------------- Team members (staff, sign in by email) ---------------------------------*/

  Future<List<StaffMemberModel>> fetchStaff(String libraryId) async {
    final rows = await _supabase
        .from('library_staff')
        .select()
        .eq('library_id', libraryId)
        .order('name', ascending: true);
    return rows.map(StaffMemberModel.fromJson).toList();
  }

  Future<void> saveStaff(
    String libraryId, {
    String? id,
    required String name,
    required String email,
    required String mobile,
    required Set<StaffPermission> permissions,
  }) async {
    final columns = StaffMemberModel.toColumns(name, email, mobile, permissions);
    if (id == null) {
      await _supabase.from('library_staff').insert({...columns, 'library_id': libraryId});
    } else {
      await _supabase.from('library_staff').update(columns).eq('id', id);
    }
  }

  Future<void> deleteStaff(String id) async {
    await _supabase.from('library_staff').delete().eq('id', id);
  }
}
