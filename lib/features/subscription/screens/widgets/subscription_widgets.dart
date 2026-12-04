import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../controllers/payment_controller.dart';
import '../../controllers/subscription_controller.dart';
import '../../models/subscription_models.dart';

/// -- Starts a payment from a screen and opens what comes next (status screen, failure, website).
class XPayments {
  XPayments._();

  static Future<void> start(
    BuildContext context,
    WidgetRef ref,
    PaymentIntent intent, {
    bool fromApp = false,
    String? libraryId,
  }) async {
    final router = GoRouter.of(context);
    final outcome = await ref.read(paymentControllerProvider).pay(intent, libraryId: libraryId);
    switch (outcome) {
      case PaymentStarted(:final orderId):
        router.push(XRoutes.payment(orderId, fromApp: fromApp));
      case PaymentFailedOutcome(:final orderId, :final message):
        router.push(XRoutes.payment(orderId, failed: message, fromApp: fromApp));
      case PaymentCancelledOutcome():
        XLoaders.warningSnackBar(title: 'Payment cancelled', message: 'Nothing was charged.');
      case PaymentOpenedOnWeb():
        XLoaders.infoSnackBar(
          title: 'Complete the payment on the website',
          message: 'Your subscription updates here as soon as it is paid.',
        );
    }
  }
}

/// -- Plan, status, end date and seats of a library.
class XSubscriptionSummary extends StatelessWidget {
  const XSubscriptionSummary({
    super.key,
    required this.subscription,
    this.planName,
    this.seatsInUse,
    this.graceDays = 3,
    this.suspended = false,
  });

  final LibrarySubscriptionModel subscription;
  final String? planName;
  final int? seatsInUse;
  final int graceDays;
  final bool suspended;

  static Color statusColor(SubscriptionStatus status) => switch (status) {
    SubscriptionStatus.trial => XColors.info,
    SubscriptionStatus.active => XColors.success,
    SubscriptionStatus.grace => XColors.warning,
    SubscriptionStatus.expired => XColors.error,
  };

  @override
  Widget build(BuildContext context) {
    final s = subscription;
    final textTheme = Theme.of(context).textTheme;
    final color = suspended ? XColors.warning : statusColor(s.status);
    final end = XHelperFunctions.formatInIndia(s.endsAt, 'dd MMM yyyy');
    final graceEnd = XHelperFunctions.formatInIndia(s.endsAt.add(Duration(days: graceDays)), 'dd MMM yyyy');
    final limit = s.seatLimit;

    return XRoundedContainer(
      backgroundColor: color.withValues(alpha: 0.12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Iconsax.crown_1, color: XColors.secondary),
              const SizedBox(width: XSizes.sm),
              Expanded(
                child: Text(
                  s.isTrial ? 'Free trial' : (planName ?? 'Plan'),
                  style: textTheme.headlineSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              XStatusChip(label: suspended ? 'Suspended' : s.status.label, color: color),
            ],
          ),
          const SizedBox(height: XSizes.sm),
          Text(switch (s.status) {
            SubscriptionStatus.trial ||
            SubscriptionStatus.active => 'Valid until $end (${s.daysLeft} day${s.daysLeft == 1 ? '' : 's'} left)',
            SubscriptionStatus.grace => 'Ended on $end. Read-only until $graceEnd: pay to keep using it.',
            SubscriptionStatus.expired => 'Ended on $end.',
          }, style: textTheme.titleMedium),
          const SizedBox(height: XSizes.xs),
          Text(
            limit == null
                ? 'No seat limit during the free trial${seatsInUse == null ? '' : ' · $seatsInUse seats added'}'
                : 'Seats: ${seatsInUse == null ? '' : '$seatsInUse of '}$limit'
                      ' (${s.includedSeats ?? 0} included${s.extraSeats > 0 ? ' + ${s.extraSeats} extra' : ''})',
            style: textTheme.labelMedium,
          ),
          if (s.extraSeats > 0) Text('Extra seats end with the plan on $end.', style: textTheme.labelSmall),
        ],
      ),
    );
  }
}

/// -- The server's price, explained: plan price, extra seats, dates, and the upgrade-now warning.
class XQuoteBox extends StatelessWidget {
  const XQuoteBox({super.key, required this.quote});

  final SubscriptionQuote quote;

  @override
  Widget build(BuildContext context) {
    final q = quote;
    final textTheme = Theme.of(context).textTheme;
    final money = XHelperFunctions.formatRupees;
    String day(DateTime t) => XHelperFunctions.formatInIndia(t, 'dd MMM yyyy');

    return XRoundedContainer(
      backgroundColor: XColors.primary.withValues(alpha: 0.10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (q.type == PaymentType.extraSeats)
            Text(q.extraSeatsMessage, key: const ValueKey('quote_message'), style: textTheme.titleSmall)
          else ...[
            if (q.hasOffer) ...[
              Row(
                key: const ValueKey('quote_offer'),
                children: [
                  Expanded(
                    child: Text(
                      '${q.planName} · ${q.months} month${q.months == 1 ? '' : 's'}',
                      style: textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    money(q.normalPlanPrice!),
                    style: textTheme.bodyMedium!.copyWith(
                      decoration: TextDecoration.lineThrough,
                      color: XColors.darkGrey,
                    ),
                  ),
                  const SizedBox(width: XSizes.xs),
                  Text(money(q.planPrice), style: textTheme.bodyMedium!.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
              Text(
                '${q.offerLabel ?? 'Offer'} applied'
                '${q.offerEndsAt == null ? '' : ' · ends ${XHelperFunctions.formatInIndia(q.offerEndsAt!, 'dd MMM yyyy, h:mm a')}'}',
                style: textTheme.labelMedium!.copyWith(color: XColors.pending),
              ),
            ] else
              _row(context, '${q.planName} · ${q.months} month${q.months == 1 ? '' : 's'}', money(q.planPrice)),
            if (q.extraSeats > 0)
              _row(
                context,
                '${q.extraSeats} extra seat${q.extraSeats == 1 ? '' : 's'} × ${money(q.fee)} × ${q.months} month'
                '${q.months == 1 ? '' : 's'}',
                money(q.extraAmount),
              ),
            const Divider(),
            _row(context, 'Total', money(q.amount), bold: true),
            const SizedBox(height: XSizes.xs),
            Text(
              q.scheduled
                  ? 'Starts on ${day(q.startsAt)}, valid until ${day(q.endsAt)}.'
                  : 'Valid from ${day(q.startsAt)} until ${day(q.endsAt)}.',
              key: const ValueKey('quote_dates'),
              style: textTheme.labelMedium,
            ),
            if (q.extraSeats > 0)
              Text(
                'Your library uses ${q.seatsInUse} seats; the plan includes ${q.includedSeats}.',
                style: textTheme.labelSmall,
              ),
          ],
          if (q.forfeits) ...[
            const SizedBox(height: XSizes.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Iconsax.warning_2, color: XColors.warning, size: 18),
                const SizedBox(width: XSizes.xs),
                Expanded(
                  child: Text(
                    SubscriptionQuote.forfeitWarning,
                    style: textTheme.labelMedium!.copyWith(color: XColors.warning),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value, {bool bold = false}) {
    final style = bold ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

/// -- Full payment history of a library: amount, type, date, Razorpay payment id and status.
class XPaymentHistory extends ConsumerWidget {
  const XPaymentHistory({super.key, required this.libraryId});

  final String libraryId;

  static Color statusColor(String status) => switch (status) {
    'paid' => XColors.success,
    'verified' || 'created' => XColors.info,
    'failed' || 'cancelled' => XColors.error,
    _ => XColors.warning,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return XAsyncView<List<SubscriptionOrderModel>>(
      value: ref.watch(subscriptionOrdersProvider(libraryId)),
      onRetry: () => ref.invalidate(subscriptionOrdersProvider(libraryId)),
      builder: (orders) {
        final shown = orders.where((o) => o.status != 'created' || o.amount == 0).toList();
        if (shown.isEmpty) return Text('No payments yet.', style: textTheme.labelMedium);
        return Column(
          children: [
            for (final o in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: XSizes.sm),
                child: XRoundedContainer(
                  padding: const EdgeInsets.all(XSizes.sm + 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(o.title, style: textTheme.titleMedium),
                            Text(
                              '${o.type.label} · ${XHelperFunctions.formatDateTime(o.paidAt ?? o.createdAt)}',
                              style: textTheme.labelMedium,
                            ),
                            if (o.razorpayPaymentId != null)
                              Text('Razorpay: ${o.razorpayPaymentId}', style: textTheme.labelSmall),
                            if (o.source == 'offline') Text('Offline payment', style: textTheme.labelSmall),
                            if (o.failureReason != null && !o.isPaid)
                              Text(o.failureReason!, style: textTheme.labelSmall!.copyWith(color: XColors.error)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            o.amount == 0 ? 'Free' : XHelperFunctions.formatRupees(o.amount),
                            style: textTheme.titleMedium,
                          ),
                          XStatusChip(label: o.statusLabel, color: statusColor(o.status)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
