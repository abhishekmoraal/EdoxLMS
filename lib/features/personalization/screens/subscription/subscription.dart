import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../subscription/controllers/subscription_controller.dart';
import '../../../subscription/models/plan_models.dart';

/// -- Settings > Subscription: current plan, expiry, payments and upgrade.
class SubscriptionScreen extends ConsumerWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final payments = ref.watch(platformPaymentsProvider);
    final textTheme = Theme.of(context).textTheme;
    final until = XHelperFunctions.toIndiaTime(library.accessUntil);

    return Scaffold(
      appBar: const XAppBar(title: Text('Subscription'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () {
          ref.read(libraryControllerProvider).refreshLibraries();
          return ref.refresh(platformPaymentsProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          children: [
            XRoundedContainer(
              backgroundColor: XColors.primary.withValues(alpha: 0.12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Iconsax.crown_1, color: XColors.secondary),
                      const SizedBox(width: XSizes.sm),
                      Expanded(
                        child: Text(
                          library.isTrial ? 'Free trial' : (library.planName ?? 'Plan'),
                          style: textTheme.headlineSmall,
                        ),
                      ),
                      XStatusChip(
                        label: library.isActive ? 'Active' : 'Expired',
                        color: library.isActive ? XColors.success : XColors.error,
                      ),
                    ],
                  ),
                  const SizedBox(height: XSizes.sm),
                  Text(
                    'Valid till ${XHelperFunctions.getFormattedDate(until)} (${library.daysLeft} days left)',
                    style: textTheme.titleMedium,
                  ),
                  Text(
                    library.seatLimit == null ? 'No seat limit' : 'Seat limit: ${library.seatLimit}',
                    style: textTheme.labelMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            XAsyncButton(
              label: library.isTrial ? 'Choose a plan' : 'Renew or upgrade',
              icon: Iconsax.crown_1,
              onPressed: () async => context.push(XRoutes.plans),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            const XSectionHeading(title: 'Payments', showActionButton: false),
            XAsyncView<List<PlatformPaymentModel>>(
              value: payments,
              onRetry: () => ref.invalidate(platformPaymentsProvider),
              builder: (list) => Column(
                children: [
                  if (list.isEmpty) const Padding(padding: EdgeInsets.all(XSizes.sm), child: Text('No payments yet.')),
                  for (final p in list)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        p.status == 'paid' ? Iconsax.tick_circle : Iconsax.clock,
                        color: p.status == 'paid' ? XColors.success : XColors.darkGrey,
                      ),
                      title: Text(
                        p.source == 'manual'
                            ? 'Extended by EDOX (${durationLabel(p.months)})'
                            : '${p.planName ?? 'Plan'} · ${durationLabel(p.months)} · ${XHelperFunctions.formatRupees(p.amount)}',
                      ),
                      subtitle: Text('${p.status} · ${XHelperFunctions.formatDateTime(p.createdAt)}'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
