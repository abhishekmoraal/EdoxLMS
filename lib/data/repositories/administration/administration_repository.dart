import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/administration/models/admin_models.dart';
import '../../../features/subscription/models/plan_models.dart';
import '../supabase_client.dart';

final administrationRepositoryProvider = Provider<AdministrationRepository>(
  (ref) => AdministrationRepository(ref.watch(supabaseClientProvider)),
);

/// -- Platform owner's data. Every call is also checked in the database (is_platform_admin).
class AdministrationRepository {
  AdministrationRepository(this._supabase);

  final SupabaseClient _supabase;

  Future<AdminDashboardModel> fetchDashboard() async {
    final json = await _supabase.rpc('admin_dashboard');
    return AdminDashboardModel.fromJson((json as Map).cast<String, dynamic>());
  }

  Future<List<AdminLibraryModel>> fetchLibraries() async {
    final rows = await _supabase.rpc('admin_libraries') as List;
    return rows.cast<Map<String, dynamic>>().map(AdminLibraryModel.fromJson).toList();
  }

  Future<List<PlatformPaymentModel>> fetchLibraryPayments(String libraryId) async {
    final rows = await _supabase
        .from('platform_payments')
        .select()
        .eq('library_id', libraryId)
        .order('created_at', ascending: false);
    return rows.map(PlatformPaymentModel.fromJson).toList();
  }

  /// Extends access without payment. Returns the new end.
  Future<DateTime> extendLibrary(String libraryId, int months, String? note) async {
    final until = await _supabase.rpc(
      'admin_extend_library',
      params: {'p_library': libraryId, 'p_months': months, 'p_note': note},
    );
    return DateTime.parse(until as String);
  }

  /* ---------------------------- Plans ---------------------------------*/

  Future<List<SubscriptionPlanModel>> fetchPlans() async {
    final rows = await _supabase.from('subscription_plans').select().order('sort_order').order('name');
    return rows.map(SubscriptionPlanModel.fromJson).toList();
  }

  Future<void> savePlan(SubscriptionPlanModel plan) async {
    final columns = {...plan.toJson(), 'updated_at': DateTime.now().toUtc().toIso8601String()};
    if (plan.id == null) {
      await _supabase.from('subscription_plans').insert(columns);
    } else {
      await _supabase.from('subscription_plans').update(columns).eq('id', plan.id!);
    }
  }

  Future<void> setPlanActive(String planId, bool active) async {
    await _supabase.from('subscription_plans').update({'is_active': active}).eq('id', planId);
  }

  Future<void> deletePlan(String planId) async {
    await _supabase.from('subscription_plans').delete().eq('id', planId);
  }

  /* ---------------------------- Messages ---------------------------------*/

  /// Returns how many owners received it.
  Future<int> sendAnnouncement(String title, String body) async {
    return (await _supabase.rpc('admin_send_announcement', params: {'p_title': title, 'p_body': body}) as num).toInt();
  }

  Future<List<SupportMessageModel>> fetchSupportInbox() async {
    final rows = await _supabase
        .from('support_messages')
        .select('*, library:libraries(name)')
        .order('created_at', ascending: false)
        .limit(200);
    return rows.map(SupportMessageModel.fromJson).toList();
  }

  Future<void> replySupport(String messageId, String reply, {bool close = true}) async {
    await _supabase.rpc('admin_reply_support', params: {'p_message': messageId, 'p_reply': reply, 'p_close': close});
  }

  /* ---------------------------- Settings ---------------------------------*/

  Future<String> fetchSetting(String key) async {
    final row = await _supabase.from('app_settings').select('value').eq('key', key).maybeSingle();
    return row?['value'] as String? ?? '';
  }

  Future<void> saveSetting(String key, String value) async {
    await _supabase
        .from('app_settings')
        .update({'value': value, 'updated_at': DateTime.now().toUtc().toIso8601String()})
        .eq('key', key);
  }
}
