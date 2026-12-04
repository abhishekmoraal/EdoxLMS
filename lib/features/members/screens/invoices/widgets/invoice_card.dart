import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../library/controllers/library_controller.dart';
import '../../../controllers/invoice_controller.dart';
import '../../../models/invoice_model.dart';
import 'invoice_sheets.dart';

/// -- An invoice in member details: date, shifts and seats, total and method, and the share buttons.
class XInvoiceCard extends StatelessWidget {
  const XInvoiceCard({super.key, required this.invoice});

  final InvoiceModel invoice;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => XInvoiceSheets.view(context, invoice),
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        showBorder: true,
        borderColor: XHelperFunctions.isDarkMode(context) ? XColors.borderDark : XColors.borderLight,
        padding: const EdgeInsets.all(XSizes.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Iconsax.receipt_2, size: 18, color: XColors.revenue),
                const SizedBox(width: XSizes.xs),
                Expanded(child: Text(invoice.dateLabel, style: textTheme.titleMedium)),
                Text(XHelperFunctions.formatRupees(invoice.total), style: textTheme.titleLarge),
              ],
            ),
            const SizedBox(height: XSizes.xs),
            if (invoice.shiftsLabel.isNotEmpty) Text(invoice.shiftsLabel, style: textTheme.bodyMedium),
            Text('Paid by ${invoice.method.label}', style: textTheme.labelMedium),
            const SizedBox(height: XSizes.sm),
            XInvoiceActions(invoice: invoice, compact: true),
          ],
        ),
      ),
    );
  }
}

/// -- "Send on WhatsApp", "Share PDF on WhatsApp" and "View / Download PDF". Sending and sharing need the
/// "collect fees" permission (the database checks it too); everyone who can see the member can view the PDF.
class XInvoiceActions extends ConsumerWidget {
  const XInvoiceActions({super.key, required this.invoice, this.compact = false});

  final InvoiceModel invoice;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider);
    final canShare = library?.can(StaffPermission.collectFees) ?? false;
    final controller = ref.read(invoiceControllerProvider);
    final canSend = canShare && invoice.hasMobile;

    final note = !canShare
        ? 'You can view invoices. Sending needs the "Collect fees" permission.'
        : !invoice.hasMobile
        ? 'No mobile number'
        : null;

    final actions = <(String, IconData, Future<void> Function()?, String)>[
      (
        'Send on WhatsApp',
        Iconsax.message,
        canSend ? () => controller.sendOnWhatsApp(invoice) : null,
        'Could not open WhatsApp',
      ),
      (
        'Share PDF on WhatsApp',
        Iconsax.share,
        canSend ? () => controller.sharePdf(invoice) : null,
        'Could not share the PDF',
      ),
      ('View / Download PDF', Iconsax.document_download, () => controller.viewPdf(invoice), 'Could not open the PDF'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact)
          Wrap(
            spacing: XSizes.xs,
            runSpacing: XSizes.xs,
            children: [
              for (final (label, icon, onPressed, error) in actions)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: XSizes.sm, vertical: XSizes.xs),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onPressed == null ? null : () => xRun(onPressed, errorTitle: error),
                  icon: Icon(icon, size: 16),
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                ),
            ],
          )
        else
          for (final (i, (label, icon, onPressed, error)) in actions.indexed) ...[
            XAsyncButton(label: label, icon: icon, outlined: i > 0, errorTitle: error, onPressed: onPressed),
            const SizedBox(height: XSizes.sm),
          ],
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: XSizes.xs),
            child: Text(note, style: Theme.of(context).textTheme.labelMedium),
          ),
      ],
    );
  }
}

/// -- The invoice on screen: [short] shows only the date, lines and total (Payment Successful sheet).
class XInvoicePreview extends StatelessWidget {
  const XInvoicePreview({super.key, required this.invoice, this.short = false});

  final InvoiceModel invoice;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);

    Widget row(String label, String value, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 120, child: Text(label, style: textTheme.labelMedium)),
          Expanded(child: Text(value, style: style ?? textTheme.bodyMedium)),
        ],
      ),
    );

    return XRoundedContainer(
      backgroundColor: dark ? XColors.darkContainer : XColors.lightContainer,
      padding: const EdgeInsets.all(XSizes.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          /// Library
          Text(invoice.libraryName, style: textTheme.titleLarge!.copyWith(color: XColors.primary)),
          if (!short && invoice.libraryAddress != null) Text(invoice.libraryAddress!, style: textTheme.labelMedium),
          if (!short && invoice.ownerMobile != null)
            Text('Mobile: ${XHelperFunctions.formatPhone(invoice.ownerMobile!)}', style: textTheme.labelMedium),
          const Divider(height: XSizes.spaceBtwItems * 1.5),

          /// Payment and member
          row('Date', invoice.dateLabel),
          if (invoice.collectedBy != null) row('Collected by', invoice.collectedBy!),
          row('Member', invoice.memberName, style: textTheme.titleSmall),
          if (!short)
            for (final (label, value) in invoice.memberFields) row(label, value)
          else if (invoice.memberMobile != null)
            row('Mobile', XHelperFunctions.formatPhone(invoice.memberMobile!)),
          const Divider(height: XSizes.spaceBtwItems * 1.5),

          /// One line per shift
          for (final item in invoice.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: XSizes.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [item.shiftName, if (item.seatLabel != null) 'Seat ${item.seatLabel}'].join(' · '),
                          style: textTheme.titleSmall,
                        ),
                        if (item.plan != null || item.period != null)
                          Text(
                            [if (item.plan != null) item.plan!, if (item.period != null) item.period!].join(' · '),
                            style: textTheme.labelMedium,
                          ),
                      ],
                    ),
                  ),
                  Text(XHelperFunctions.formatRupees(item.amount), style: textTheme.bodyLarge),
                ],
              ),
            ),
          const Divider(height: XSizes.spaceBtwItems * 1.5),

          /// Total
          Row(
            children: [
              Expanded(child: Text('Total (${invoice.method.label})', style: textTheme.titleMedium)),
              Text(XHelperFunctions.formatRupees(invoice.total), style: textTheme.headlineSmall),
            ],
          ),
          if (!short && invoice.notes != null) ...[const SizedBox(height: XSizes.sm), row('Notes', invoice.notes!)],
          if (!short) ...[
            const SizedBox(height: XSizes.spaceBtwItems),
            Center(child: Text('Thank you for choosing ${invoice.libraryName}', style: textTheme.titleSmall)),
            Center(child: Text('Generated by EDOX Library', style: textTheme.labelSmall)),
          ],
        ],
      ),
    );
  }
}
