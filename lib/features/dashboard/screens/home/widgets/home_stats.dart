import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/animations/animations.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../models/dashboard_models.dart';

/// -- Monthly revenue on top, the other dashboard numbers as small cards below (2 to 4 per row). Numbers count up,
/// and every card opens its details. Staff without money permissions see member and seat numbers only.
class XHomeStats extends StatelessWidget {
  const XHomeStats({super.key, required this.summary, this.onFeesDue});

  final DashboardSummary summary;

  /// Pending fees / expired plans: the list of plans that ended and were not renewed.
  final VoidCallback? onFeesDue;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);
    String money(double value) => XHelperFunctions.formatRupees(value.round());
    String count(double value) => '${value.round()}';

    // icon, label, value, format, color, what a tap does
    final stats = <(IconData, String, double, String Function(double), Color, VoidCallback?)>[
      if (summary.canSeeMoney) ...[
        (
          Iconsax.money_recive,
          "Today's revenue",
          summary.todayRevenue ?? 0,
          money,
          XColors.revenue,
          () => context.go('${XRoutes.insights}?period=day'),
        ),
        (Iconsax.money_time, 'Pending fees', summary.pendingFees ?? 0, money, XColors.pending, onFeesDue),
      ],
      (
        Iconsax.people,
        'Total members',
        summary.totalMembers.toDouble(),
        count,
        XColors.members,
        () => context.push(XRoutes.members),
      ),
      (
        Iconsax.profile_tick,
        'Active members',
        summary.activeMembers.toDouble(),
        count,
        XColors.members,
        () => context.push(XRoutes.members),
      ),
      (
        Iconsax.element_3,
        'Total seats',
        summary.totalSeats.toDouble(),
        count,
        XColors.seats,
        () => context.push(XRoutes.seats),
      ),
      (Iconsax.ticket_expired, 'Expired plans', summary.expiredPlans.toDouble(), count, XColors.expired, onFeesDue),
    ];

    return Column(
      children: [
        /// Monthly revenue
        if (summary.canSeeMoney) ...[
          InkWell(
            key: const ValueKey('monthly_revenue'),
            onTap: () => context.go(XRoutes.insights),
            borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
            child: XRoundedContainer(
              width: double.infinity,
              backgroundColor: dark ? XColors.darkContainer : XColors.primaryBackground,
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 26,
                    backgroundColor: XColors.primary,
                    child: Icon(Iconsax.calendar_1, color: Colors.white),
                  ),
                  const SizedBox(width: XSizes.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Monthly revenue', style: textTheme.labelMedium),
                        XCountUp(value: summary.monthlyRevenue ?? 0, format: money, style: textTheme.headlineMedium),
                      ],
                    ),
                  ),
                  const Icon(Iconsax.arrow_right_3, size: 18, color: XColors.darkGrey),
                ],
              ),
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
        ],

        /// Other numbers
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 900 ? 4 : (constraints.maxWidth >= 600 ? 3 : 2);
            final cardWidth = (constraints.maxWidth - XSizes.gridViewSpacing * (columns - 1)) / columns;
            return Wrap(
              spacing: XSizes.gridViewSpacing,
              runSpacing: XSizes.gridViewSpacing,
              children: [
                for (final (icon, label, value, format, color, onTap) in stats)
                  SizedBox(
                    width: cardWidth,
                    child: XHomeStatCard(
                      icon: icon,
                      label: label,
                      value: value,
                      format: format,
                      color: color,
                      onTap: onTap,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class XHomeStatCard extends StatelessWidget {
  const XHomeStatCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.format,
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final double value;
  final String Function(double value) format;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.18),
              child: Icon(icon, color: color, size: XSizes.iconSm + 2),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            FittedBox(
              child: XCountUp(value: value, format: format, style: textTheme.headlineSmall),
            ),
            Text(label, style: textTheme.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}
