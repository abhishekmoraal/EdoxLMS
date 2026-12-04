import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/guest/guest_mode.dart';
import '../../../data/repositories/library/library_repository.dart';
import '../../../data/repositories/notifications/notification_repository.dart';
import '../../authentication/controllers/auth_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../models/dashboard_models.dart';

/// -- Home numbers of the open library.
final dashboardProvider = FutureProvider<DashboardSummary?>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return null;
  return ref.watch(libraryRepositoryProvider).fetchDashboard(libraryId);
});

/// -- In-app notifications of the signed-in user.
final notificationsProvider = FutureProvider<List<NotificationModel>>((ref) async {
  if (ref.watch(currentUserIdProvider) == null && !ref.watch(guestModeProvider)) return const [];
  return ref.watch(notificationRepositoryProvider).fetchNotifications();
});

final unreadNotificationsProvider = Provider<int>((ref) {
  final notifications = ref.watch(notificationsProvider).value ?? const [];
  return notifications.where((n) => !n.isRead).length;
});
