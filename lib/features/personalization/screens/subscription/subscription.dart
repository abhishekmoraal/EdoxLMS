import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../app_control/controllers/app_config_controller.dart';
import '../../../app_control/models/app_config.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../seats/controllers/seat_controller.dart';
import '../../../subscription/controllers/payment_controller.dart';
import '../../../subscription/controllers/subscription_controller.dart';
import '../../../subscription/models/subscription_models.dart';
import '../../../subscription/screens/extra_seats/extra_seats_sheet.dart';
import '../../../subscription/screens/widgets/subscription_history.dart';
import '../../../subscription/screens/widgets/subscription_widgets.dart';

/// -- Settings > Subscription: plan, seats, end date, a scheduled upgrade (cancellable), Renew / Buy extra seats /
/// Change plan, and the payment and subscription history.
class SubscriptionScreen extends ConsumerWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final config = ref.watch(appConfigProvider).value ?? AppConfig.fallback;
    final seatsInUse = ref.watch(seatsProvider).value?.length;
    final scheduled = ref.watch(scheduledChangeProvider).value;
    final textTheme = Theme.of(context).textTheme;
    final paymentsOff = config.paymentMode == PaymentMode.off;

    return Scaffold(
      appBar: const XAppBar(title: Text('Subscription'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.read(paymentControllerProvider).refresh();
          await ref.read(currentSubscriptionProvider.future);
        },
        child: XAsyncView<LibrarySubscriptionModel?>(
          value: ref.watch(currentSubscriptionProvider),
          onRetry: () => ref.invalidate(currentSubscriptionProvider),
          builder: (sub) {
            if (sub == null) return const Center(child: Text('No subscription found.'));
            final canBuyExtra = !sub.isTrial && !sub.hasEnded && scheduled == null;
            return ListView(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              children: [
                /// Current plan
                XSubscriptionSummary(
                  subscription: sub,
                  planName: library.planName,
                  seatsInUse: seatsInUse,
                  graceDays: config.graceDays,
                  suspended: library.isSuspended,
                ),
                const SizedBox(height: XSizes.spaceBtwItems),

                /// Scheduled plan change
                if (scheduled != null) ...[
                  XRoundedContainer(
                    key: const ValueKey('scheduled_change'),
                    backgroundColor: XColors.info.withValues(alpha: 0.10),
                    child: Row(
                      children: [
                        const Icon(Iconsax.calendar_tick, color: XColors.info),
                        const SizedBox(width: XSizes.md),
                        Expanded(
                          child: Text(
                            '${scheduled.planName ?? 'New plan'} starts on '
                            '${XHelperFunctions.formatInIndia(scheduled.effectiveAt, 'dd MMM yyyy')} '
                            '(${scheduled.months} month${scheduled.months == 1 ? '' : 's'}).',
                            style: textTheme.titleSmall,
                          ),
                        ),
                        if (library.isOwner)
                          TextButton(
                            onPressed: () => xRun(() async {
                              final ok = await XDialogs.confirm(
                                context,
                                title: 'Cancel the plan change?',
                                message: 'It has not started yet. A paid plan change is refunded in full.',
                                confirmLabel: 'Cancel plan change',
                              );
                              if (!ok) return;
                              final message = await ref.read(paymentControllerProvider).cancelPlanChange(scheduled.id);
                              XLoaders.successSnackBar(title: message);
                            }, errorTitle: 'Could not cancel'),
                            child: const Text('Cancel'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: XSizes.spaceBtwItems),
                ],

                /// Actions (owner only)
                if (library.isOwner && !library.isSuspended) ...[
                  if (paymentsOff)
                    Text(
                      'Online payments are turned off. Please contact EDOX support to renew or add seats.',
                      key: const ValueKey('payments_off'),
                      style: textTheme.titleSmall,
                    )
                  else ...[
                    XAsyncButton(
                      label: sub.isTrial ? 'Choose a plan' : 'Renew',
                      icon: Iconsax.crown_1,
                      onPressed: () async => context.push(XRoutes.plans),
                    ),
                    if (canBuyExtra) ...[
                      const SizedBox(height: XSizes.sm),
                      XAsyncButton(
                        label: 'Buy extra seats',
                        icon: Iconsax.add_square,
                        outlined: true,
                        onPressed: () => XExtraSeatsSheet.show(context, ref),
                      ),
                    ],
                    if (!sub.isTrial) ...[
                      const SizedBox(height: XSizes.sm),
                      XAsyncButton(
                        label: 'Change plan',
                        icon: Iconsax.arrow_swap_horizontal,
                        outlined: true,
                        onPressed: () async => context.push(XRoutes.plans),
                      ),
                    ],
                  ],
                  const SizedBox(height: XSizes.spaceBtwSections),
                ],

                /// History
                if (library.isOwner) ...[
                  const XSectionHeading(title: 'Payments', showActionButton: false),
                  const SizedBox(height: XSizes.sm),
                  XPaymentHistory(libraryId: library.id),
                  const SizedBox(height: XSizes.spaceBtwSections),
                  const XSectionHeading(title: 'Subscription History', showActionButton: false),
                  const SizedBox(height: XSizes.sm),
                  XSubscriptionHistory(libraryId: library.id),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
