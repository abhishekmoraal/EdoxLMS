import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/subscription/subscription_repository.dart';
import '../../library/controllers/library_controller.dart';
import '../models/offer_models.dart';
import '../models/plan_models.dart';
import '../models/subscription_models.dart';

/// -- Active plans Administration created.
final activePlansProvider = FutureProvider<List<SubscriptionPlanModel>>(
  (ref) => ref.watch(subscriptionRepositoryProvider).fetchActivePlans(),
);

/// -- Offers the open library may use now (owner only; staff never see plans). Plan id → offer.
final libraryOffersProvider = FutureProvider<Map<String, PlanOffer>>((ref) async {
  final library = ref.watch(currentLibraryProvider);
  if (library == null || !library.isOwner) return const {};
  final offers = await ref.watch(subscriptionRepositoryProvider).fetchLibraryOffers(library.id);
  return {for (final o in offers) o.planId: o};
});

/// -- The open library's subscription (plan, end date, included and extra seats, status).
final currentSubscriptionProvider = FutureProvider<LibrarySubscriptionModel?>((ref) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return null;
  return ref.watch(subscriptionRepositoryProvider).fetchSubscription(libraryId);
});

/// -- A plan change waiting for its date (upgrade from next cycle, or a plan bought during the trial).
final scheduledChangeProvider = FutureProvider<ScheduledPlanChangeModel?>((ref) async {
  final library = ref.watch(currentLibraryProvider);
  if (library == null || !library.isOwner) return null;
  return ref.watch(subscriptionRepositoryProvider).fetchScheduledChange(library.id);
});

/// -- Payment history of a library (owner: own library; Administration: any), newest first.
final subscriptionOrdersProvider = FutureProvider.family<List<SubscriptionOrderModel>, String>(
  (ref, libraryId) => ref.watch(subscriptionRepositoryProvider).fetchOrders(libraryId),
);

/// -- Subscription history of a library (trial, payments, extra seats, upgrades, manual extensions), newest first.
final subscriptionHistoryProvider = FutureProvider.family<List<SubscriptionHistoryModel>, String>(
  (ref, libraryId) => ref.watch(subscriptionRepositoryProvider).fetchHistory(libraryId),
);

/// -- The server's price for a payment of the open library.
final subscriptionQuoteProvider = FutureProvider.autoDispose.family<SubscriptionQuote, PaymentIntent>((
  ref,
  intent,
) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) throw 'Open a library first.';
  return ref.watch(subscriptionRepositoryProvider).quote(libraryId, intent);
});

/// -- Reloads everything a payment or a cancelled plan change can change.
void refreshSubscriptionData(Ref ref) {
  ref.invalidate(myLibrariesProvider);
  ref.invalidate(currentSubscriptionProvider);
  ref.invalidate(scheduledChangeProvider);
  ref.invalidate(subscriptionOrdersProvider);
  ref.invalidate(subscriptionHistoryProvider);
}
