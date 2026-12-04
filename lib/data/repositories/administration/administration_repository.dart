import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/administration/models/admin_control_models.dart';
import '../../../features/administration/models/admin_models.dart';
import '../../../features/authentication/models/user_roles.dart';
import '../../../features/subscription/models/offer_models.dart';
import '../../../features/subscription/models/plan_models.dart';
import '../../../features/subscription/models/subscription_models.dart';
import '../../../utils/helpers/helper_function.dart';
import '../guest/guest_mode.dart';

final administrationRepositoryProvider = Provider<AdministrationRepository>(
  (ref) => AdministrationRepository(ref.watch(dataClientProvider)),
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

  /// Extends access without payment. Returns the new end.
  /// Extends a subscription by [days], [months] or to [endDate] (exactly one). Active: added to the current end;
  /// expired: from today. Returns the new end.
  /// New start and end dates (India dates) for a library's plan or trial: later end = extend, earlier = reduce.
  /// No payment; the server logs it and notifies the owner.
  Future<Map<String, dynamic>> setPlanDates(
    String libraryId, {
    required DateTime start,
    required DateTime end,
    String? note,
  }) async {
    final result = await _supabase.rpc(
      'admin_set_plan_dates',
      params: {
        'p_library': libraryId,
        'p_start': XHelperFunctions.toDbDate(start),
        'p_end': XHelperFunctions.toDbDate(end),
        'p_note': (note ?? '').trim().isEmpty ? null : note!.trim(),
      },
    );
    return (result as Map).cast<String, dynamic>();
  }

  /// Free trial days for libraries created from now on.
  Future<void> setTrialDays(int days) async {
    await _supabase.rpc('admin_set_trial_days', params: {'p_days': days});
  }

  /* ---------------------------- Library controls ---------------------------------*/

  /// Blocks all writes in the library (the owner sees [reason]). Data stays as it is.
  Future<void> suspendLibrary(String libraryId, String reason) async {
    await _supabase.rpc('admin_suspend_library', params: {'p_library': libraryId, 'p_reason': reason.trim()});
  }

  Future<void> reactivateLibrary(String libraryId) async {
    await _supabase.rpc('admin_reactivate_library', params: {'p_library': libraryId});
  }

  /// [planId] null keeps the plan; the seat limit is the plan's included seats + [extraSeats]. Choosing a plan ends
  /// the trial; the end date does not change.
  Future<void> setLibraryPlan(String libraryId, {String? planId, int? extraSeats}) async {
    await _supabase.rpc(
      'admin_set_library_plan',
      params: {'p_library': libraryId, 'p_plan': planId, 'p_extra_seats': extraSeats},
    );
  }

  /// Free extra seats until the plan end date.
  Future<void> addExtraSeats(String libraryId, int seats, String note) async {
    await _supabase.rpc(
      'admin_add_extra_seats',
      params: {'p_library': libraryId, 'p_seats': seats, 'p_note': note.trim().isEmpty ? null : note.trim()},
    );
  }

  /// A payment received outside Razorpay, applied like an online one ([amount] null = the app price).
  Future<void> recordOfflinePayment(String libraryId, PaymentIntent intent, {double? amount, String? note}) async {
    await _supabase.rpc(
      'admin_record_offline_payment',
      params: {
        'p_library': libraryId,
        'p_type': intent.type.value,
        'p_plan': intent.planId,
        'p_months': intent.months,
        'p_seats': intent.seats,
        'p_amount': amount,
        'p_note': (note ?? '').trim().isEmpty ? null : note!.trim(),
      },
    );
  }

  Future<void> updateLibrary(String libraryId, {required String name, required String address, String? note}) async {
    await _supabase.rpc(
      'admin_update_library',
      params: {'p_library': libraryId, 'p_name': name, 'p_address': address, 'p_note': note},
    );
  }

  /// In-app notification to the owners of [libraryIds]. Returns how many owners received it.
  Future<int> messageOwners(List<String> libraryIds, String title, String body) async {
    final count = await _supabase.rpc(
      'admin_message_owners',
      params: {'p_libraries': libraryIds, 'p_title': title, 'p_body': body},
    );
    return (count as num).toInt();
  }

  /* ---------------------------- Team and audit log ---------------------------------*/

  Future<List<AdminTeamMember>> fetchAdmins() async {
    final rows = await _supabase.rpc('admin_list_admins') as List;
    return rows.cast<Map<String, dynamic>>().map(AdminTeamMember.fromJson).toList();
  }

  /// Adds a Google account (email) to Administration. Returns the saved email (lowercase).
  Future<String> addAdmin(String email, String name, {AdminPermissions? permissions}) async {
    return await _supabase.rpc(
      'admin_add_admin',
      params: {'p_email': email.trim().toLowerCase(), 'p_name': name, 'p_permissions': permissions?.toJson()},
    ) as String;
  }

  Future<void> setAdminPermissions(String email, AdminPermissions permissions) async {
    await _supabase.rpc('admin_set_permissions', params: {'p_email': email, 'p_permissions': permissions.toJson()});
  }

  Future<void> removeAdmin(String email) async {
    await _supabase.rpc('admin_remove_admin', params: {'p_email': email});
  }

  /// Newest first; only one library's actions when [libraryId] is given.
  Future<List<AdminAuditEntry>> fetchAuditLog({String? libraryId, int limit = 300}) async {
    var query = _supabase.from('admin_activity_log').select('*, library:libraries(name)');
    if (libraryId != null) query = query.eq('library_id', libraryId);
    final rows = await query.order('created_at', ascending: false).limit(limit);
    return rows.map(AdminAuditEntry.fromJson).toList();
  }

  /* ---------------------------- Revenue ---------------------------------*/

  Future<RevenueReport> fetchRevenueReport() async {
    final json = await _supabase.rpc('admin_revenue_report');
    return RevenueReport.fromJson((json as Map).cast<String, dynamic>());
  }

  /* ---------------------------- Plans ---------------------------------*/

  Future<List<SubscriptionPlanModel>> fetchPlans() async {
    final rows = await _supabase
        .from('subscription_plans')
        .select()
        .order('sort_order', ascending: true)
        .order('name', ascending: true);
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

  Future<void> saveSetting(String key, String value) => saveSettings({key: value});

  /// Every Administration setting (key -> value).
  Future<Map<String, String>> fetchSettings() async {
    final rows = await _supabase.from('app_settings').select('key, value');
    return {for (final r in rows) r['key'] as String: r['value'] as String? ?? ''};
  }

  /// Checks and saves settings (public.admin_save_settings); each change is logged with its old and new value.
  Future<void> saveSettings(Map<String, String> values) async {
    await _supabase.rpc('admin_save_settings', params: {'p_values': values});
  }

  /* ---------------------------- Plan offers ---------------------------------*/

  /// Every offer (newest first), or one plan's: status, usage and revenue.
  Future<List<PlanOffer>> fetchOffers({String? planId}) async {
    final rows = await _supabase.rpc('admin_plan_offers', params: {'p_plan': planId}) as List;
    return rows.cast<Map<String, dynamic>>().map(PlanOffer.fromJson).toList();
  }

  /// Create ([offerId] null) or edit an offer. [prices]: months → offer price. Returns the offer id.
  Future<String> saveOffer({
    String? offerId,
    required String planId,
    required Map<int, double> prices,
    String? label,
    DateTime? startsAt,
    required DateTime endsAt,
    required OfferTarget target,
    List<String> libraries = const [],
    bool notify = true,
  }) async {
    return await _supabase.rpc(
      'admin_save_offer',
      params: {
        'p_offer': offerId,
        'p_plan': planId,
        'p_prices': {for (final e in prices.entries) '${e.key}': e.value},
        'p_label': (label ?? '').trim().isEmpty ? null : label!.trim(),
        'p_starts': startsAt?.toUtc().toIso8601String(),
        'p_ends': endsAt.toUtc().toIso8601String(),
        'p_target': target.value,
        'p_libraries': target == OfferTarget.selected ? libraries : null,
        'p_notify': notify,
      },
    ) as String;
  }

  Future<void> removeOffer(String offerId) async {
    await _supabase.rpc('admin_remove_offer', params: {'p_offer': offerId});
  }

  Future<OfferReport> offerReport(String offerId) async {
    final json = await _supabase.rpc('admin_offer_report', params: {'p_offer': offerId});
    return OfferReport.fromJson((json as Map).cast<String, dynamic>());
  }

  /* ---------------------------- Backup and permanent delete ---------------------------------*/

  /// Whether Google Drive is connected for the nightly backup.
  Future<BackupStatus> fetchBackupStatus() async {
    final json = await _supabase.rpc('admin_backup_status');
    return BackupStatus.fromJson((json as Map?)?.cast<String, dynamic>() ?? const {});
  }

  /// Backup history, newest first.
  Future<List<BackupEntry>> fetchBackups({int limit = 60}) async {
    final rows = await _supabase.from('backups').select().order('created_at', ascending: false).limit(limit);
    return rows.map(BackupEntry.fromJson).toList();
  }

  /// A full backup now (every table as JSON and every stored file), as a zip.
  Future<Uint8List> downloadBackup() async {
    final response = await _supabase.functions.invoke('admin_backup', body: {'mode': 'manual'});
    final data = response.data;
    if (data is Uint8List) return data;
    if (data is List<int>) return Uint8List.fromList(data);
    throw 'The backup could not be downloaded. Please try again.';
  }

  /// Google's consent page to connect Drive (opened in the browser).
  Future<String> driveConnectUrl() async {
    final response = await _supabase.functions.invoke('drive_oauth', body: const {});
    return (response.data as Map)['url'] as String;
  }

  Future<void> disconnectDrive() async {
    await _supabase.rpc('admin_disconnect_drive');
  }

  /// Deletes the library and everything in it. [confirmName] must be the library's exact name.
  Future<Map<String, dynamic>> deleteLibrary(String libraryId, String confirmName) async {
    final json = await _supabase.rpc(
      'admin_delete_library',
      params: {'p_library': libraryId, 'p_confirm_name': confirmName.trim()},
    );
    return (json as Map).cast<String, dynamic>();
  }
}
