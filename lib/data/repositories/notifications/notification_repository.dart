import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/administration/models/admin_models.dart';
import '../../../features/dashboard/models/dashboard_models.dart';
import '../supabase_client.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => NotificationRepository(ref.watch(supabaseClientProvider)),
);

/// -- In-app notifications, announcements to members and support messages.
class NotificationRepository {
  NotificationRepository(this._supabase);

  final SupabaseClient _supabase;

  String? get _uid => _supabase.auth.currentUser?.id;

  /* ---------------------------- Notifications ---------------------------------*/

  Future<List<NotificationModel>> fetchNotifications() async {
    final rows = await _supabase
        .from('notifications')
        .select()
        .eq('user_id', _uid ?? '')
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map(NotificationModel.fromJson).toList();
  }

  Future<void> markAllRead() async {
    await _supabase
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('user_id', _uid ?? '')
        .isFilter('read_at', null);
  }

  /* ---------------------------- Announcements ---------------------------------*/

  /// Keeps a record of an announcement that was sent to members.
  Future<void> logAnnouncement(String libraryId, String message) async {
    await _supabase.from('announcements').insert({'library_id': libraryId, 'message': message, 'sent_by': _uid});
  }

  Future<List<Map<String, dynamic>>> fetchAnnouncements(String libraryId) async {
    return await _supabase
        .from('announcements')
        .select('message, created_at')
        .eq('library_id', libraryId)
        .order('created_at', ascending: false)
        .limit(20);
  }

  /* ---------------------------- Support ---------------------------------*/

  Future<List<SupportMessageModel>> fetchSupportMessages(String libraryId) async {
    final rows = await _supabase
        .from('support_messages')
        .select()
        .eq('library_id', libraryId)
        .order('created_at', ascending: false);
    return rows.map(SupportMessageModel.fromJson).toList();
  }

  Future<void> sendSupportMessage(String libraryId, String message) async {
    await _supabase.from('support_messages').insert({
      'library_id': libraryId,
      'user_id': _uid,
      'message': message.trim(),
    });
  }
}
