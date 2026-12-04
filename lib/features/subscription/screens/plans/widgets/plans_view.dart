import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/loaders/async_view.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/exceptions/exception_handler.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../app_control/controllers/app_config_controller.dart';
import '../../../../app_control/models/app_config.dart';
import '../../../../seats/controllers/seat_controller.dart';
import '../../../controllers/subscription_controller.dart';
import '../../../models/offer_models.dart';
import '../../../models/plan_models.dart';
import '../../../models/subscription_models.dart';
import '../../widgets/subscription_widgets.dart';
import 'plan_card.dart';

/// -- Choose a plan and a period. The payment type follows from the library's subscription:
/// - on the free trial: the first plan (bought during the trial it starts when the trial ends);
/// - the current plan: renewal;
/// - another plan: upgrade from the next cycle (default) or upgrade now (warned before paying).
/// Every amount shown comes from the server.
class XPlansView extends ConsumerStatefulWidget {
  const XPlansView({super.key});

  @override
  ConsumerState<XPlansView> createState() => _XPlansViewState();
}

class _XPlansViewState extends ConsumerState<XPlansView> {
  String? _planId;
  int? _months;
  bool _upgradeNow = false;

  /// Ticks the offer countdowns; when an offer ends while the screen is open, prices are reloaded.
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted) return;
    final before = _now;
    final now = DateTime.now();
    final offers = ref.read(libraryOffersProvider).value ?? const <String, PlanOffer>{};
    final ended = offers.values.any((o) => !o.endsAt.isAfter(now) && o.endsAt.isAfter(before));
    setState(() => _now = now);
    if (ended) {
      ref.invalidate(libraryOffersProvider);
      ref.invalidate(subscriptionQuoteProvider);
    }
  }

  Future<void> _pay(PaymentIntent intent, SubscriptionQuote quote) async {
    // The server prices the order; check the price once more so an offer that just ended is never a surprise.
    final fresh = await ref.refresh(subscriptionQuoteProvider(intent).future);
    if (!mounted) return;
    if (fresh.amount != quote.amount) {
      ref.invalidate(libraryOffersProvider);
      await XDialogs.confirm(
        context,
        title: 'The price has changed',
        message: quote.hasOffer && !fresh.hasOffer
            ? 'The offer has ended. The price is now ${XHelperFunctions.formatRupees(fresh.amount)}.'
            : 'The price is now ${XHelperFunctions.formatRupees(fresh.amount)}. Please check and pay again.',
        confirmLabel: 'OK',
        destructive: false,
      );
      return;
    }
    quote = fresh;
    if (quote.forfeits) {
      final ok = await XDialogs.confirm(
        context,
        title: 'Upgrade now?',
        message: SubscriptionQuote.forfeitWarning,
        confirmLabel: 'Continue to pay',
        destructive: false,
      );
      if (!ok) return;
    }
    if (mounted) await XPayments.start(context, ref, intent);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final sub = ref.watch(currentSubscriptionProvider).value;
    final seatsInUse = ref.watch(seatsProvider).value?.length ?? 0;
    final mode = ref.watch(appConfigProvider).value?.paymentMode ?? PaymentMode.razorpay;
    final offers = ref.watch(libraryOffersProvider).value ?? const <String, PlanOffer>{};

    return XAsyncView<List<SubscriptionPlanModel>>(
      value: ref.watch(activePlansProvider),
      onRetry: () => ref.invalidate(activePlansProvider),
      builder: (plans) {
        if (plans.isEmpty) {
          return const XEmptyState(
            icon: Iconsax.crown_1,
            title: 'No plans yet',
            subTitle: 'Please contact EDOX support.',
          );
        }
        final plan = plans.where((p) => p.id == _planId).firstOrNull;
        final type = plan == null ? null : XPlansViewRules.typeFor(sub, plan.id!, upgradeNow: _upgradeNow);
        final intent = plan == null || _months == null
            ? null
            : PaymentIntent(type: type!, planId: plan.id, months: _months);
        final quote = intent == null ? null : ref.watch(subscriptionQuoteProvider(intent));
        final changingPlan = type == PaymentType.upgradeNextCycle || type == PaymentType.upgradeNow;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sub?.isTrial == true && sub?.hasEnded == false)
              Padding(
                padding: const EdgeInsets.only(bottom: XSizes.spaceBtwItems),
                child: Text(
                  'You are on the free trial. A plan you buy now starts when the trial ends.',
                  style: textTheme.labelMedium,
                ),
              ),

            /// Plans
            for (final p in plans) ...[
              XPlanCard(
                plan: p,
                seatsInUse: seatsInUse,
                isCurrent: sub != null && !sub.isTrial && sub.planId == p.id,
                selectedMonths: p.id == _planId ? _months : null,
                offer: offers[p.id],
                now: _now,
                onSelect: (m) => setState(() {
                  _planId = p.id;
                  _months = m;
                }),
              ),
              const SizedBox(height: XSizes.spaceBtwItems),
            ],

            /// Upgrade: next cycle (default) or now
            if (changingPlan && sub != null && !sub.hasEnded) ...[
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('From next cycle'), icon: Icon(Iconsax.calendar_tick)),
                  ButtonSegment(value: true, label: Text('Upgrade now'), icon: Icon(Iconsax.flash_1)),
                ],
                selected: {_upgradeNow},
                onSelectionChanged: (s) => setState(() => _upgradeNow = s.first),
              ),
              const SizedBox(height: XSizes.xs),
              Text(
                _upgradeNow
                    ? 'The new plan starts today.'
                    : 'The new plan starts automatically on '
                          '${XHelperFunctions.formatInIndia(sub.endsAt, 'dd MMM yyyy')}, when your current plan ends.',
                style: textTheme.labelMedium,
              ),
              const SizedBox(height: XSizes.spaceBtwItems),
            ],

            /// Server price
            if (quote != null)
              quote.when(
                data: (q) => XQuoteBox(quote: q),
                loading: () => const Padding(
                  padding: EdgeInsets.all(XSizes.md),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Text(
                  XExceptionHandler.message(e),
                  key: const ValueKey('quote_error'),
                  style: textTheme.bodyMedium!.copyWith(color: XColors.error),
                ),
              ),
            const SizedBox(height: XSizes.spaceBtwItems),

            /// Pay
            if (mode == PaymentMode.off)
              Text(
                'Online payments are turned off. Please contact EDOX support to renew.',
                key: const ValueKey('payments_off'),
                style: textTheme.titleSmall,
              )
            else
              XAsyncButton(
                label: quote?.value == null
                    ? 'Choose a plan and period'
                    : 'Pay ${XHelperFunctions.formatRupees(quote!.value!.amount)}'
                          '${mode == PaymentMode.web && XPlatform.isMobileApp ? ' on the website' : ''}',
                icon: Iconsax.card,
                errorTitle: 'Could not start the payment',
                onPressed: quote?.value == null ? null : () => _pay(intent!, quote!.value!),
              ),
          ],
        );
      },
    );
  }
}

/// -- Which payment a plan choice is (see [XPlansView]).
class XPlansViewRules {
  XPlansViewRules._();

  /// The payment type for [planId].
  static PaymentType typeFor(LibrarySubscriptionModel? sub, String planId, {required bool upgradeNow}) {
    if (sub == null || sub.isTrial) return PaymentType.newPlan;
    if (sub.planId == planId) return PaymentType.renewal;
    // After the plan ended a new plan can only start today.
    if (upgradeNow || sub.hasEnded) return PaymentType.upgradeNow;
    return PaymentType.upgradeNextCycle;
  }
}
