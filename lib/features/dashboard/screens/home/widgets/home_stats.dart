import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../models/dashboard_models.dart';

/// -- Monthly revenue on top, the other dashboard numbers as small cards below (2 to 4 per row).
/// Staff without money permissions see member and seat numbers only.
class XHomeStats extends StatelessWidget {
  const XHomeStats({super.key, required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);
    String money(double? value) => XHelperFunctions.formatRupees(value ?? 0);

    final stats = <(IconData, String, String, Color, String?)>[
      if (summary.canSeeMoney) ...[
        (Iconsax.money_recive, "Today's revenue", money(summary.todayRevenue), XColors.revenue, null),
        (Iconsax.money_time, 'Pending fees', money(summary.pendingFees), XColors.pending, XRoutes.members),
      ],
      (Iconsax.people, 'Total members', '${summary.totalMembers}', XColors.members, XRoutes.members),
      (Iconsax.profile_tick, 'Active members', '${summary.activeMembers}', XColors.members, XRoutes.members),
      (Iconsax.element_3, 'Total seats', '${summary.totalSeats}', XColors.seats, XRoutes.seats),
      (Iconsax.ticket_expired, 'Expired plans', '${summary.expiredPlans}', XColors.expired, XRoutes.members),
    ];

    return Column(
      children: [
        /// Monthly revenue
        if (summary.canSeeMoney) ...[
          XRoundedContainer(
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
                      Text(money(summary.monthlyRevenue), style: textTheme.headlineMedium),
                    ],
                  ),
                ),
              ],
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
                for (final (icon, label, value, color, route) in stats)
                  SizedBox(
                    width: cardWidth,
                    child: XHomeStatCard(
                      icon: icon,
                      label: label,
                      value: value,
                      color: color,
                      onTap: route == null ? null : () => context.push(route),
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
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String label, value;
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
            FittedBox(child: Text(value, style: textTheme.headlineSmall)),
            Text(label, style: textTheme.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}
