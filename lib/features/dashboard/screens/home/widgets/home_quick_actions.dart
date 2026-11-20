import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/popups/loaders.dart';

class XHomeQuickActions extends StatelessWidget {
  const XHomeQuickActions({super.key});

  @override
  Widget build(BuildContext context) {
    void comingSoon(String title) => XLoaders.infoSnackBar(title: '$title is coming soon');

    final actions = <(IconData, String, VoidCallback)>[
      (Iconsax.element_3, 'Assign Seat', () => comingSoon('Assign Seat')),
      (Iconsax.money_recive, 'Collect Fee', () => comingSoon('Collect Fee')),
      (Iconsax.refresh_2, 'Renew Plan', () => comingSoon('Renew Plan')),
      (Iconsax.user_add, 'Add Member', () => comingSoon('Add Member')),
    ];

    return LayoutBuilder(
      builder: (context, constraints) => GridView.count(
        crossAxisCount: constraints.maxWidth >= 600 ? 4 : 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: XSizes.gridViewSpacing,
        crossAxisSpacing: XSizes.gridViewSpacing,
        childAspectRatio: 1.6,
        children: [
          for (final (icon, label, onTap) in actions)
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
              child: XRoundedContainer(
                padding: const EdgeInsets.all(XSizes.sm),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: XColors.primary, size: XSizes.iconLg),
                    const SizedBox(height: XSizes.sm),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelLarge,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
