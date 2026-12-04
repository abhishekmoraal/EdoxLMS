import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../app_control/screens/widgets/support_contact.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../library/models/library_model.dart';
import '../plans/widgets/plans_view.dart';

/// -- After the trial or plan ends and the grace period is over, the library shows only this screen until it is paid.
/// A library suspended by EDOX Administration shows the reason and the support contact instead of the plans.
class ReactivateScreen extends ConsumerWidget {
  const ReactivateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider);
    final textTheme = Theme.of(context).textTheme;
    if (library == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      appBar: XAppBar(
        title: Text(library.name),
        actions: [
          IconButton(
            tooltip: 'Switch',
            onPressed: () => context.push(XRoutes.chooseRole),
            icon: const Icon(Iconsax.arrow_swap_horizontal),
          ),
          IconButton(
            tooltip: XTexts.xSignOut,
            onPressed: () => ref.read(authControllerProvider).logout(),
            icon: const Icon(Iconsax.logout),
          ),
        ],
      ),
      body: library.isSuspended
          ? XSuspendedView(library: library)
          : ListView(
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

/// -- The library is suspended by EDOX Administration: the reason, and that the data is safe.
class XSuspendedView extends ConsumerWidget {
  const XSuspendedView({super.key, required this.library});

  final LibraryModel library;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(myLibrariesProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          XRoundedContainer(
            backgroundColor: XColors.warning.withValues(alpha: 0.12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Iconsax.lock, color: XColors.warning),
                const SizedBox(width: XSizes.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('This library is suspended. Contact support.', style: textTheme.titleLarge),
                      const SizedBox(height: XSizes.xs),
                      Text('Reason: ${library.suspendedReason}', style: textTheme.titleSmall),
                      const SizedBox(height: XSizes.xs),
                      Text(
                        'EDOX Administration has paused this library. Your data is safe and nothing has been deleted. '
                        'Please contact EDOX support to reactivate it.',
                        style: textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
          const XSupportContact(message: 'Hello EDOX support, my library is suspended.'),
          const SizedBox(height: XSizes.spaceBtwSections),
          OutlinedButton.icon(
            onPressed: () => ref.invalidate(myLibrariesProvider),
            icon: const Icon(Iconsax.refresh),
            label: const Text('Check again'),
          ),
        ],
      ),
    );
  }
}
