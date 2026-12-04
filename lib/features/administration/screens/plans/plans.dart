import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../subscription/models/offer_models.dart';
import '../../../subscription/models/plan_models.dart';
import '../../controllers/administration_controller.dart';
import 'plan_offers.dart';

/// -- Subscription plans (any number). Library admins see only active plans.
class AdminPlansScreen extends ConsumerWidget {
  const AdminPlansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(adminPlansProvider);
    final offers = ref.watch(adminOffersProvider).value ?? const <PlanOffer>[];
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Subscription plans'), showBackArrow: true),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(XRoutes.adminPlanEdit),
        icon: const Icon(Iconsax.add),
        label: const Text('New plan'),
      ),
      body: XAsyncView<List<SubscriptionPlanModel>>(
        value: plans,
        onRetry: () => ref.invalidate(adminPlansProvider),
        builder: (list) {
          if (list.isEmpty) {
            return const XEmptyState(
              icon: Iconsax.crown_1,
              title: 'No plans yet',
              subTitle: 'Create at least one plan so libraries can pay after their free month.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.defaultSpace, XSizes.defaultSpace, 96),
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
            itemBuilder: (context, index) {
              final plan = list[index];
              final prices = plan.durations
                  .map((m) => '${durationLabel(m)} ${XHelperFunctions.formatRupees(plan.prices[m]!)}')
                  .join(' · ');
              return InkWell(
                onTap: () => context.push(XRoutes.adminPlanEdit, extra: plan),
                borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                child: XRoundedContainer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(plan.name, style: textTheme.titleLarge)),
                          XStatusChip(
                            label: plan.isActive ? 'On' : 'Off',
                            color: plan.isActive ? XColors.success : XColors.darkGrey,
                          ),
                          Switch(
                            value: plan.isActive,
                            onChanged: (value) => xRun(() async {
                              await ref.read(administrationRepositoryProvider).setPlanActive(plan.id!, value);
                              ref.invalidate(adminPlansProvider);
                            }),
                          ),
                        ],
                      ),
                      Text(plan.summary, style: textTheme.labelMedium),
                      Text(prices, style: textTheme.bodyMedium),
                      const SizedBox(height: XSizes.xs),
                      XPlanOfferBadge(offers: offers.where((o) => o.planId == plan.id).toList()),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton.icon(
                            key: ValueKey('plan_offers_${plan.id}'),
                            onPressed: () => context.push(XRoutes.adminPlanOffers, extra: plan),
                            icon: const Icon(Iconsax.discount_shape),
                            label: const Text('Offers'),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              final ok = await XDialogs.confirm(
                                context,
                                title: 'Delete ${plan.name}?',
                                message:
                                    'Libraries on this plan keep their access. You can also just switch the plan off.',
                              );
                              if (ok) {
                                await xRun(() async {
                                  await ref.read(administrationRepositoryProvider).deletePlan(plan.id!);
                                  ref.invalidate(adminPlansProvider);
                                }, success: 'Plan deleted');
                              }
                            },
                            icon: const Icon(Iconsax.trash, color: XColors.error),
                            label: const Text('Delete', style: TextStyle(color: XColors.error)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
