import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/administration/administration_repository.dart';
import '../../subscription/models/plan_models.dart';
import '../models/admin_models.dart';

final adminDashboardProvider = FutureProvider<AdminDashboardModel>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchDashboard(),
);

final adminLibrariesProvider = FutureProvider<List<AdminLibraryModel>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchLibraries(),
);

final adminLibraryPaymentsProvider = FutureProvider.family<List<PlatformPaymentModel>, String>(
  (ref, libraryId) => ref.watch(administrationRepositoryProvider).fetchLibraryPayments(libraryId),
);

final adminPlansProvider = FutureProvider<List<SubscriptionPlanModel>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchPlans(),
);

final supportInboxProvider = FutureProvider<List<SupportMessageModel>>(
  (ref) => ref.watch(administrationRepositoryProvider).fetchSupportInbox(),
);

/// -- Settings keys editable by Administration.
const dailySummaryTemplateKey = 'daily_summary_template';
