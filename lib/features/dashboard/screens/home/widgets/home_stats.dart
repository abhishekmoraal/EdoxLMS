import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';

/// -- Monthly revenue on top, the other dashboard numbers as small cards below (2 to 4 per row).
class XHomeStats extends StatelessWidget {
  const XHomeStats({super.key});

  static const _stats = <(IconData, String, Color)>[
    (Iconsax.money_recive, "Today's revenue", XColors.revenue),
    (Iconsax.money_time, 'Pending fees', XColors.pending),
    (Iconsax.people, 'Total members', XColors.members),
    (Iconsax.profile_tick, 'Active members', XColors.members),
    (Iconsax.element_3, 'Total seats', XColors.seats),
    (Iconsax.ticket_expired, 'Expired plans', XColors.expired),
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);

    return Column(
      children: [
        /// Monthly revenue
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
                    Text('—', style: textTheme.headlineMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Other numbers
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 900 ? 4 : (constraints.maxWidth >= 600 ? 3 : 2);
            final cardWidth = (constraints.maxWidth - XSizes.gridViewSpacing * (columns - 1)) / columns;
            return Wrap(
              spacing: XSizes.gridViewSpacing,
              runSpacing: XSizes.gridViewSpacing,
              children: [
                for (final (icon, label, color) in _stats)
                  SizedBox(
                    width: cardWidth,
                    child: XHomeStatCard(icon: icon, label: label, value: '—', color: color),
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
  const XHomeStatCard({super.key, required this.icon, required this.label, required this.value, required this.color});

  final IconData icon;
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return XRoundedContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withValues(alpha: 0.18),
            child: Icon(icon, color: color, size: XSizes.iconSm + 2),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
          Text(value, style: textTheme.headlineSmall),
          Text(label, style: textTheme.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
