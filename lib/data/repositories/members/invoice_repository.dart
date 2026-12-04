import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/members/models/invoice_model.dart';
import '../guest/guest_mode.dart';

final invoiceRepositoryProvider = Provider<InvoiceRepository>(
  (ref) => InvoiceRepository(ref.watch(dataClientProvider)),
);

/// -- Invoices are created by the database with each payment (one per payment) and are read-only here.
class InvoiceRepository {
  InvoiceRepository(this._supabase);

  final SupabaseClient _supabase;

  /// A member's invoices, newest first.
  Future<List<InvoiceModel>> fetchMemberInvoices(String memberId) async {
    final rows = await _supabase
        .from('invoices')
        .select(InvoiceModel.selectColumns)
        .eq('member_id', memberId)
        .order('invoice_date', ascending: false)
        .order('created_at', ascending: false);
    return rows.map(InvoiceModel.fromJson).toList();
  }

  /// The invoice of the member's latest payment (just saved).
  Future<InvoiceModel?> fetchLatest(String memberId) async {
    final row = await _supabase
        .from('invoices')
        .select(InvoiceModel.selectColumns)
        .eq('member_id', memberId)
        .order('invoice_date', ascending: false)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : InvoiceModel.fromJson(row);
  }

  /// "Invoice sent on WhatsApp" ([action] whatsapp) or "Invoice PDF shared" (pdf) in the activity log.
  /// The database refuses it without the "collect fees" permission.
  Future<void> logAction(String invoiceId, String action) async {
    await _supabase.rpc('log_invoice_action', params: {'p_invoice': invoiceId, 'p_action': action});
  }
}
