import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../library/screens/switcher/library_switcher.dart';
import '../plans/widgets/plans_view.dart';

/// -- After the trial or subscription ends, the library shows only this screen until it is paid.
class ReactivateScreen extends ConsumerWidget {
  const ReactivateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider);
    final libraries = ref.watch(myLibrariesProvider).value ?? const [];
    final textTheme = Theme.of(context).textTheme;
    if (library == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      appBar: XAppBar(
        title: Text(library.name),
        actions: [
          if (libraries.length > 1 || library.isOwner)
            IconButton(
              tooltip: 'Switch library',
              onPressed: () => XLibrarySwitcher.show(context),
              icon: const Icon(Iconsax.arrow_swap_horizontal),
            ),
          IconButton(
            tooltip: XTexts.xSignOut,
            onPressed: () => ref.read(authControllerProvider).logout(),
            icon: const Icon(Iconsax.logout),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          /// Expired banner
          XRoundedContainer(
            backgroundColor: XColors.error.withValues(alpha: 0.12),
            child: Row(
              children: [
                const Icon(Iconsax.timer_pause, color: XColors.error),
                const SizedBox(width: XSizes.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        library.isTrial ? 'Your free trial has ended' : 'Your subscription has ended',
                        style: textTheme.titleLarge,
                      ),
                      Text(
                        'Ended on ${XHelperFunctions.getFormattedDate(XHelperFunctions.toIndiaTime(library.accessUntil))}. '
                        'Your data is safe. Reactivate to continue.',
                        style: textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Plans (owner) or a note (staff)
          if (library.isOwner) ...[
            Text('Reactivate', style: textTheme.headlineSmall),
            const SizedBox(height: XSizes.spaceBtwItems),
            const XPlansView(),
          ] else
            Text('Please ask the library owner to reactivate the subscription.', style: textTheme.titleMedium),
        ],
      ),
    );
  }
}
