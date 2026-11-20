import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/notifications/notification_repository.dart';
import '../../administration/models/admin_models.dart';
import '../../library/controllers/library_controller.dart';

/// -- Problems and feedback this library sent to Administration, with replies.
final supportMessagesProvider = FutureProvider<List<SupportMessageModel>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(notificationRepositoryProvider).fetchSupportMessages(libraryId);
});

/// -- Announcements sent to members.
final announcementsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return const [];
  return ref.watch(notificationRepositoryProvider).fetchAnnouncements(libraryId);
});
