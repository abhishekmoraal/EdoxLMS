import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../library/models/library_model.dart';

/// -- "Free trial: 12 days left" or "Subscription ends in 5 days", with a link to the plans.
class XHomeTrialBanner extends StatelessWidget {
  const XHomeTrialBanner({super.key, required this.library});

  final LibraryModel library;

  @override
  Widget build(BuildContext context) {
    final days = library.daysLeft;
    if (library.isReadOnly) {
      return XRoundedContainer(
        backgroundColor: XColors.info.withValues(alpha: 0.12),
        child: Text('Read-only support view of ${library.name}', style: Theme.of(context).textTheme.titleMedium),
      );
    }
    if (!library.isOwner) return const SizedBox.shrink(); // staff never see the subscription
    if (!library.isTrial && days > 7) return const SizedBox.shrink();
    final text = library.isTrial
        ? 'Free trial: ${days <= 0 ? 'ends today' : '$days day${days == 1 ? '' : 's'} left'}'
        : 'Your subscription ends in $days day${days == 1 ? '' : 's'}';
    final color = days <= 3 ? XColors.warning : XColors.primary;

    return InkWell(
      onTap: library.isOwner ? () => context.push(XRoutes.subscription) : null,
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Row(
          children: [
            Icon(Iconsax.crown_1, color: color),
            const SizedBox(width: XSizes.sm),
            Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
            if (library.isOwner) ...[
              Text(
                'See plans',
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
              Icon(Iconsax.arrow_right_3, color: color, size: 18),
            ],
          ],
        ),
      ),
    );
  }
}
