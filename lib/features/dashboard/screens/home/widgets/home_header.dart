import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../../utils/popups/loaders.dart';

/// -- Date, greeting with the library name (tap to switch library) and the notification bell.
class XHomeHeader extends StatelessWidget {
  const XHomeHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final now = XHelperFunctions.nowInIndia();
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(XHelperFunctions.getFormattedDate(now, format: 'EEEE, d MMM'), style: textTheme.labelMedium),
              Text(
                XHelperFunctions.greeting(now),
                style: textTheme.headlineMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),

              /// Library switcher
              InkWell(
                borderRadius: BorderRadius.circular(XSizes.borderRadiusMd),
                onTap: () => XLoaders.infoSnackBar(title: 'Library switcher is coming soon'),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Your library', style: textTheme.titleMedium),
                    const SizedBox(width: XSizes.xs),
                    const Icon(Iconsax.arrow_down_1, size: XSizes.iconSm),
                  ],
                ),
              ),
            ],
          ),
        ),

        /// Notifications bell
        IconButton(
          tooltip: 'Notifications',
          onPressed: () => XLoaders.infoSnackBar(title: 'Notifications are coming soon'),
          icon: const Icon(Iconsax.notification),
        ),
      ],
    );
  }
}
