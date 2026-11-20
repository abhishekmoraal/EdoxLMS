import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/loaders/async_view.dart';
import '../../../../../data/repositories/subscription/subscription_repository.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../../utils/helpers/launcher_helper.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../library/controllers/library_controller.dart';
import '../../../controllers/subscription_controller.dart';
import '../../../models/plan_models.dart';

/// -- Active plans priced for the library; pick a plan and a duration, then pay with Razorpay.
class XPlansView extends ConsumerStatefulWidget {
  const XPlansView({super.key, this.wantedSeats});

  /// Seat count to price for when upgrading (null = the library's seats now).
  final int? wantedSeats;

  @override
  ConsumerState<XPlansView> createState() => _XPlansViewState();
}

class _XPlansViewState extends ConsumerState<XPlansView> {
  PlanQuote? _selected;

  Future<void> _pay() async {
    final quote = _selected;
    final library = ref.read(currentLibraryProvider);
    if (quote == null || library == null) throw 'Choose a plan first.';
    final result = await ref
        .read(subscriptionRepositoryProvider)
        .createPaymentLink(library.id, planId: quote.planId, months: quote.months, seats: widget.wantedSeats);
    if (result.paid || result.url == null) {
      ref.read(libraryControllerProvider).refreshLibraries();
      XLoaders.successSnackBar(title: 'Plan activated');
      return;
    }
    await XLauncher.openUrl(result.url!);
    if (mounted) await _waitForPayment(result.paymentId);
  }

  /// After paying in the browser, the Razorpay webhook extends access; check and reload.
  Future<void> _waitForPayment(String paymentId) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Complete the payment'),
        content: const Text(
          'Pay on the Razorpay page that opened. Your access is extended automatically once the payment is received.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Later')),
          TextButton(
            onPressed: () async {
              final status = await ref.read(subscriptionRepositoryProvider).fetchPaymentStatus(paymentId);
              if (status == 'paid') {
                ref.read(libraryControllerProvider).refreshLibraries();
                ref.invalidate(platformPaymentsProvider);
                XLoaders.successSnackBar(title: 'Payment received', message: 'Your subscription is active.');
                if (context.mounted) Navigator.pop(context);
              } else {
                XLoaders.warningSnackBar(
                  title: 'Payment not received yet',
                  message: 'If you have paid, wait a minute and check again.',
                );
              }
            },
            child: const Text('I have paid'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quotes = ref.watch(planQuotesProvider(widget.wantedSeats));
    final textTheme = Theme.of(context).textTheme;

    return XAsyncView<List<PlanQuote>>(
      value: quotes,
      onRetry: () => ref.invalidate(planQuotesProvider(widget.wantedSeats)),
      builder: (list) {
        if (list.isEmpty) {
          return const XEmptyState(
            icon: Iconsax.crown_1,
            title: 'No plans available',
            subTitle: 'No plan fits this seat count yet. Please contact EDOX support.',
          );
        }
        // Group the durations of each plan.
        final plans = <String, List<PlanQuote>>{};
        for (final quote in list) {
          plans.putIfAbsent(quote.planId, () => []).add(quote);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final options in plans.values) ...[
              XRoundedContainer(
                showBorder: options.any((o) => o == _selected),
                borderColor: XColors.primary,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Iconsax.crown_1, color: XColors.secondary),
                        const SizedBox(width: XSizes.sm),
                        Expanded(child: Text(options.first.name, style: textTheme.headlineSmall)),
                        Text(
                          options.first.seatLimit == null
                              ? 'Unlimited seats'
                              : 'Up to ${options.first.seatLimit} seats',
                          style: textTheme.labelMedium,
                        ),
                      ],
                    ),
                    if ((options.first.description ?? '').isNotEmpty) ...[
                      const SizedBox(height: XSizes.xs),
                      Text(options.first.description!, style: textTheme.labelMedium),
                    ],
                    const SizedBox(height: XSizes.spaceBtwItems),
                    Wrap(
                      spacing: XSizes.sm,
                      runSpacing: XSizes.sm,
                      children: [
                        for (final option in options)
                          ChoiceChip(
                            selected: option == _selected,
                            onSelected: (_) => setState(() => _selected = option),
                            label: Text(
                              '${durationLabel(option.months)} · ${XHelperFunctions.formatRupees(option.price)}',
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: XSizes.spaceBtwItems),
            ],
            const SizedBox(height: XSizes.sm),
            XAsyncButton(
              label: _selected == null
                  ? 'Choose a plan'
                  : 'Pay ${XHelperFunctions.formatRupees(_selected!.price)} with Razorpay',
              icon: Iconsax.card,
              errorTitle: 'Could not start the payment',
              onPressed: _selected == null ? null : _pay,
            ),
          ],
        );
      },
    );
  }
}
