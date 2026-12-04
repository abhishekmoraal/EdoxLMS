import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/repositories/members/invoice_repository.dart';
import '../../../utils/helpers/launcher_helper.dart';
import '../../../utils/logging/logger.dart';
import '../models/invoice_model.dart';
import '../screens/invoices/widgets/invoice_pdf.dart';
import 'member_controller.dart';

/// -- A member's invoices, newest first. Refreshed after every payment (MemberController), so a new one shows at once.
final memberInvoicesProvider = FutureProvider.family<List<InvoiceModel>, String>(
  (ref, memberId) => ref.watch(invoiceRepositoryProvider).fetchMemberInvoices(memberId),
);

final invoiceControllerProvider = Provider<InvoiceController>(InvoiceController.new);

class InvoiceController {
  InvoiceController(this._ref);

  final Ref _ref;

  InvoiceRepository get _repository => _ref.read(invoiceRepositoryProvider);

  /// The invoice of the payment just saved, or null if it cannot be loaded (the payment is saved either way).
  Future<InvoiceModel?> latestFor(String memberId) async {
    try {
      return await _repository.fetchLatest(memberId);
    } catch (e) {
      XLoggerHelper.error('Could not load the invoice: $e');
      return null;
    }
  }

  /// Opens WhatsApp to the member's number with the payment summary typed in.
  Future<void> sendOnWhatsApp(InvoiceModel invoice) async {
    if (!invoice.hasMobile) throw 'No mobile number';
    await _log(invoice, 'whatsapp');
    await launchUrl(
      XLauncher.whatsAppUri(invoice.memberMobile!, invoice.whatsAppText()),
      mode: LaunchMode.externalApplication,
    );
  }

  /// The PDF through the share sheet (choose WhatsApp). On the web it is downloaded instead.
  Future<void> sharePdf(InvoiceModel invoice) async {
    await _log(invoice, 'pdf');
    final bytes = await XInvoicePdf.generate(invoice);
    final name = XInvoicePdf.fileName(invoice);
    if (kIsWeb) {
      await Printing.sharePdf(bytes: bytes, filename: name);
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'application/pdf', name: name)],
        fileNameOverrides: [name],
        text: invoice.whatsAppText(),
      ),
    );
  }

  /// Opens the PDF (to view, save or print). On the web it is downloaded.
  Future<void> viewPdf(InvoiceModel invoice) async {
    final bytes = await XInvoicePdf.generate(invoice);
    final name = XInvoicePdf.fileName(invoice);
    if (kIsWeb) {
      await Printing.sharePdf(bytes: bytes, filename: name);
      return;
    }
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
  }

  Future<void> _log(InvoiceModel invoice, String action) async {
    await _repository.logAction(invoice.id, action);
    if (invoice.memberId != null) _ref.invalidate(memberHistoryProvider(invoice.memberId!));
  }
}
