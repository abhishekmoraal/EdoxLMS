import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/form/form_fields.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../models/offer_models.dart';
import '../../../models/plan_models.dart';

/// -- A plan: name, included seats, extra-seat fee, and one chip per period with its price. Tap a period to choose it.
/// With an active [offer]: its label, the normal price struck through next to the offer price, the end date and a
/// countdown. (Shown prices are a guide; the server charges the price of the moment the order is made.)
class XPlanCard extends StatelessWidget {
  const XPlanCard({
    super.key,
    required this.plan,
    required this.seatsInUse,
    this.isCurrent = false,
    this.selectedMonths,
    required this.onSelect,
    this.offer,
    this.now,
  });

  final SubscriptionPlanModel plan;

  /// The plan's active offer for this library (null = normal prices).
  final PlanOffer? offer;

  /// The current time (the screen ticks it so the countdown stays right).
  final DateTime? now;
  final int seatsInUse;
  final bool isCurrent;

  /// The chosen period when this plan is the selected one.
  final int? selectedMonths;
  final ValueChanged<int> onSelect;

  static String period(int months) => switch (months) {
    1 => 'Monthly',
    3 => 'Quarterly',
    6 => '6 months',
    12 => '1 year',
    _ => '$months months',
  };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fits = plan.fits(seatsInUse);
    final extraNeeded = seatsInUse > plan.includedSeats ? seatsInUse - plan.includedSeats : 0;
    final selected = selectedMonths != null;
    final time = now ?? DateTime.now();
    final activeOffer = offer != null && offer!.isActiveAt(time) ? offer : null;
    final offered = activeOffer != null && plan.durations.any((m) => activeOffer.priceFor(m, plan.prices[m]) != null);

    return Opacity(
      opacity: fits ? 1 : 0.55,
      child: XRoundedContainer(
        showBorder: true,
        borderColor: selected ? XColors.primary : XColors.borderLight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(plan.name, style: textTheme.titleLarge)),
                if (isCurrent) const XStatusChip(label: 'Current plan', color: XColors.primary),
              ],
            ),
            if ((plan.description ?? '').isNotEmpty) Text(plan.description!, style: textTheme.labelMedium),
            const SizedBox(height: XSizes.xs),
            Row(
              children: [
                const Icon(Iconsax.element_3, size: 16, color: XColors.darkGrey),
                const SizedBox(width: XSizes.xs),
                Expanded(child: Text(plan.summary, style: textTheme.bodyMedium)),
              ],
            ),
            if (!fits)
              Padding(
                padding: const EdgeInsets.only(top: XSizes.xs),
                child: Text(
                  'Your library has $seatsInUse seats. This plan allows ${plan.maxSeats}.',
                  style: textTheme.labelMedium!.copyWith(color: XColors.error),
                ),
              )
            else if (extraNeeded > 0)
              Padding(
                padding: const EdgeInsets.only(top: XSizes.xs),
                child: Text(
                  'Your $seatsInUse seats need $extraNeeded extra seat${extraNeeded == 1 ? '' : 's'} on this plan.',
                  style: textTheme.labelMedium!.copyWith(color: XColors.warning),
                ),
              ),
            const SizedBox(height: XSizes.sm),

            /// Offer
            if (offered) ...[
              XRoundedContainer(
                key: ValueKey('offer_${plan.id}'),
                padding: const EdgeInsets.all(XSizes.sm),
                backgroundColor: XColors.pending.withValues(alpha: 0.12),
                child: Row(
                  children: [
                    const Icon(Iconsax.discount_shape, color: XColors.pending, size: 20),
                    const SizedBox(width: XSizes.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(activeOffer.label ?? 'Special offer', style: textTheme.titleSmall),
                          Text(
                            activeOffer.countdown(time),
                            key: ValueKey('offer_countdown_${plan.id}'),
                            style: textTheme.labelMedium!.copyWith(color: XColors.pending, fontWeight: FontWeight.w600),
                          ),
                          Text(activeOffer.endsLabel, style: textTheme.labelSmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: XSizes.sm),
            ],

            /// Periods
            Wrap(
              spacing: XSizes.sm,
              runSpacing: XSizes.sm,
              children: [
                for (final m in plan.durations)
                  ChoiceChip(
                    key: ValueKey('plan_${plan.id}_$m'),
                    label: _price(context, m, activeOffer?.priceFor(m, plan.prices[m])),
                    selected: selectedMonths == m,
                    onSelected: fits ? (_) => onSelect(m) : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// "Monthly · ₹249" or, with an offer, "Monthly · ~~₹249~~ ₹199".
  Widget _price(BuildContext context, int months, double? offerPrice) {
    final normal = XHelperFunctions.formatRupees(plan.prices[months]!);
    if (offerPrice == null) return Text('${period(months)} · $normal');
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '${period(months)} · '),
          TextSpan(
            text: normal,
            style: const TextStyle(decoration: TextDecoration.lineThrough, color: XColors.darkGrey),
          ),
          TextSpan(
            text: ' ${XHelperFunctions.formatRupees(offerPrice)}',
            style: const TextStyle(fontWeight: FontWeight.w700, color: XColors.pending),
          ),
        ],
      ),
      key: ValueKey('offer_price_${plan.id}_$months'),
    );
  }
}
