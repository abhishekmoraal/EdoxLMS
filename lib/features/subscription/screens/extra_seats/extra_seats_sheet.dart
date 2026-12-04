import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/exceptions/exception_handler.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../controllers/subscription_controller.dart';
import '../../models/subscription_models.dart';
import '../widgets/subscription_widgets.dart';

/// -- Buy extra seats for the days left in the current plan: new seats x fee per seat per month x days left / 30,
/// rounded up. Seats already bought are never charged again. The server works out the price.
class XExtraSeatsSheet {
  XExtraSeatsSheet._();

  /// Opens the sheet; Pay closes it and starts the payment from [context] (the screen behind the sheet).
  static Future<void> show(BuildContext context, WidgetRef ref, {int seats = 1}) async {
    final intent = await XDialogs.sheet<PaymentIntent>(
      context,
      title: 'Buy extra seats',
      child: _ExtraSeatsForm(initial: seats),
    );
    if (intent != null && context.mounted) await XPayments.start(context, ref, intent);
  }
}

class _ExtraSeatsForm extends ConsumerStatefulWidget {
  const _ExtraSeatsForm({required this.initial});

  final int initial;

  @override
  ConsumerState<_ExtraSeatsForm> createState() => _ExtraSeatsFormState();
}

class _ExtraSeatsFormState extends ConsumerState<_ExtraSeatsForm> {
  late int _seats = widget.initial.clamp(1, 1000);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final intent = PaymentIntent(type: PaymentType.extraSeats, seats: _seats);
    final quote = ref.watch(subscriptionQuoteProvider(intent));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Extra seats end with your plan. Deleting one later gives no refund; it is simply not included at the next '
          'renewal.',
          style: textTheme.labelMedium,
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// How many
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.filledTonal(
              tooltip: 'One seat less',
              onPressed: _seats > 1 ? () => setState(() => _seats--) : null,
              icon: const Icon(Iconsax.minus),
            ),
            SizedBox(
              width: 110,
              child: Text(
                '$_seats seat${_seats == 1 ? '' : 's'}',
                key: const ValueKey('extra_seat_count'),
                textAlign: TextAlign.center,
                style: textTheme.headlineSmall,
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'One seat more',
              onPressed: _seats < 1000 ? () => setState(() => _seats++) : null,
              icon: const Icon(Iconsax.add),
            ),
          ],
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Price from the server
        quote.when(
          data: (q) => XQuoteBox(quote: q),
          loading: () => const Padding(
            padding: EdgeInsets.all(XSizes.md),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) =>
              Text(XExceptionHandler.message(e), style: textTheme.bodyMedium!.copyWith(color: XColors.error)),
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
        XAsyncButton(
          label: quote.value == null ? 'Pay' : 'Pay ${XHelperFunctions.formatRupees(quote.value!.amount)}',
          icon: Iconsax.card,
          errorTitle: 'Could not start the payment',
          onPressed: quote.value == null ? null : () async => Navigator.of(context).pop(intent),
        ),
      ],
    );
  }
}
