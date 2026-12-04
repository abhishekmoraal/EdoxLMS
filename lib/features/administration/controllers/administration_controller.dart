import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/administration/administration_repository.dart';
import '../../subscription/models/offer_models.dart';
import '../../subscription/models/plan_models.dart';
import '../models/admin_control_models.dart';
import '../models/admin_models.dart';

final adminDashboardProvider = FutureProvider<AdminDashboardModel>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchDashboard(),
);

final adminLibrariesProvider = FutureProvider<List<AdminLibraryModel>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchLibraries(),
);

final adminPlansProvider = FutureProvider<List<SubscriptionPlanModel>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchPlans(),
);

final supportInboxProvider = FutureProvider<List<SupportMessageModel>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchSupportInbox(),
);

final adminRevenueProvider = FutureProvider<RevenueReport>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchRevenueReport(),
);

/// -- Google Drive connection and the backup history (Administration > Backup).
final backupStatusProvider = FutureProvider<BackupStatus>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchBackupStatus(),
);
final backupHistoryProvider = FutureProvider<List<BackupEntry>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchBackups(),
);

/// -- Every plan offer (Administration plan list badges, offer history). Refreshed after each change.
final adminOffersProvider = FutureProvider<List<PlanOffer>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchOffers(),
);

/// -- Usage of one offer.
final offerReportProvider = FutureProvider.autoDispose.family<OfferReport, String>(
  (ref, offerId) => ref.watch(administrationRepositoryProvider).offerReport(offerId),
);

final adminTeamProvider = FutureProvider<List<AdminTeamMember>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchAdmins(),
);

/// All admin actions (null) or one library's.
final adminAuditLogProvider = FutureProvider.family<List<AdminAuditEntry>, String?>(
  (ref, libraryId) => ref.watch(administrationRepositoryProvider).fetchAuditLog(libraryId: libraryId),
);

/// After an admin action: reload the lists that show it.
void refreshAdminData(WidgetRef ref) {
  ref.invalidate(adminLibrariesProvider);
  ref.invalidate(adminDashboardProvider);
  ref.invalidate(adminRevenueProvider);
  ref.invalidate(adminAuditLogProvider);
}

/// -- Settings keys editable by Administration.
const dailySummaryTemplateKey = 'daily_summary_template';
const freeTrialDaysKey = 'free_trial_days';
