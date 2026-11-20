import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../library/controllers/library_controller.dart';
import '../../../../library/screens/switcher/library_switcher.dart';
import '../../../controllers/dashboard_controller.dart';

/// -- "Good evening, Shiv Library" (tap the name to switch library) and the notification bell.
class XHomeHeader extends ConsumerWidget {
  const XHomeHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final library = ref.watch(currentLibraryProvider);
    final unread = ref.watch(unreadNotificationsProvider);
    final now = XHelperFunctions.nowInIndia();

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(XHelperFunctions.getFormattedDate(now, format: 'EEEE, d MMM'), style: textTheme.labelMedium),
              Text('${XHelperFunctions.greeting(now)},', style: textTheme.titleMedium),

              /// Library switcher
              InkWell(
                borderRadius: BorderRadius.circular(XSizes.borderRadiusMd),
                onTap: library == null || library.isReadOnly ? null : () => XLibrarySwitcher.show(context),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        library?.name ?? '',
                        style: textTheme.headlineMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (library != null && !library.isReadOnly) ...[
                      const SizedBox(width: XSizes.xs),
                      const Icon(Iconsax.arrow_down_1, size: XSizes.iconSm),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        /// Notifications bell with unread count
        IconButton(
          tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread unread',
          onPressed: () => context.push(XRoutes.notifications),
          icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Iconsax.notification)),
        ),
      ],
    );
  }
}
