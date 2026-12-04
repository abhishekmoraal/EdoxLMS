import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../models/invoice_model.dart';
import 'invoice_card.dart';

/// -- Bottom sheets with an invoice: "Payment Successful" right after a payment, and the full invoice.
class XInvoiceSheets {
  XInvoiceSheets._();

  /// Shown right after a payment is saved: a short preview, the share buttons and Done.
  static Future<void> paymentSuccess(BuildContext context, InvoiceModel invoice) {
    return XDialogs.sheet(
      context,
      title: 'Payment Successful',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Iconsax.tick_circle, color: XColors.success, size: 56),
          const SizedBox(height: XSizes.spaceBtwItems),
          XInvoicePreview(invoice: invoice, short: true),
          const SizedBox(height: XSizes.spaceBtwItems),
          XInvoiceActions(invoice: invoice),
          Builder(
            builder: (context) => TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
          ),
        ],
      ),
    );
  }

  /// The complete invoice with the share buttons.
  static Future<void> view(BuildContext context, InvoiceModel invoice) {
    return XDialogs.sheet(
      context,
      title: 'Invoice',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          XInvoicePreview(invoice: invoice),
          const SizedBox(height: XSizes.spaceBtwItems),
          XInvoiceActions(invoice: invoice),
        ],
      ),
    );
  }
}
