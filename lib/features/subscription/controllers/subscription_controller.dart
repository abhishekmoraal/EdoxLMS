import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/subscription/subscription_repository.dart';
import '../../library/controllers/library_controller.dart';
import '../models/plan_models.dart';

/// -- Plans priced for the open library. Key: wanted seat count when upgrading (null = current seats).
final planQuotesProvider = FutureProvider.family<List<PlanQuote>, int?>((ref, wantedSeats) async {
  final library = ref.watch(currentLibraryProvider);
  if (library == null || !library.isOwner) return const [];
  return ref.watch(subscriptionRepositoryProvider).fetchQuotes(library.id, wantedSeats: wantedSeats);
});

final platformPaymentsProvider = FutureProvider<List<PlatformPaymentModel>>((ref) async {
  final library = ref.watch(currentLibraryProvider);
  if (library == null || !library.isOwner) return const [];
  return ref.watch(subscriptionRepositoryProvider).fetchPayments(library.id);
});
