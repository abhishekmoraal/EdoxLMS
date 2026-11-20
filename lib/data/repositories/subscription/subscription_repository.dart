import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/subscription/models/plan_models.dart';
import '../supabase_client.dart';

final subscriptionRepositoryProvider = Provider<SubscriptionRepository>(
  (ref) => SubscriptionRepository(ref.watch(supabaseClientProvider)),
);

/// -- Result of starting a subscription payment.
class PaymentLinkResult {
  const PaymentLinkResult({required this.paymentId, this.url, this.paid = false});

  final String paymentId;

  /// Razorpay page to open; null when nothing has to be paid.
  final String? url;
  final bool paid;
}

class SubscriptionRepository {
  SubscriptionRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Active plans priced for this library (for [wantedSeats] when upgrading).
  Future<List<PlanQuote>> fetchQuotes(String libraryId, {int? wantedSeats}) async {
    final rows = await _supabase.rpc('quote_plans', params: {'lib': libraryId, 'wanted_seats': wantedSeats}) as List;
    return rows.cast<Map<String, dynamic>>().map(PlanQuote.fromJson).toList();
  }

  /// Creates a Razorpay Payment Link (create-payment-link Edge Function).
  Future<PaymentLinkResult> createPaymentLink(
    String libraryId, {
    required String planId,
    required int months,
    int? seats,
  }) async {
    final response = await _supabase.functions.invoke(
      'create-payment-link',
      body: {'library_id': libraryId, 'plan_id': planId, 'months': months, 'seats': seats},
    );
    final data = (response.data as Map).cast<String, dynamic>();
    return PaymentLinkResult(
      paymentId: data['payment_id'] as String,
      url: data['url'] as String?,
      paid: data['paid'] == true,
    );
  }

  Future<String?> fetchPaymentStatus(String paymentId) async {
    final row = await _supabase.from('platform_payments').select('status').eq('id', paymentId).maybeSingle();
    return row?['status'] as String?;
  }

  Future<List<PlatformPaymentModel>> fetchPayments(String libraryId) async {
    final rows = await _supabase
        .from('platform_payments')
        .select()
        .eq('library_id', libraryId)
        .order('created_at', ascending: false)
        .limit(50);
    return rows.map(PlatformPaymentModel.fromJson).toList();
  }
}
