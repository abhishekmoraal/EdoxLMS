import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../utils/exceptions/exception_handler.dart';
import '../../../features/subscription/models/offer_models.dart';
import '../../../features/subscription/models/plan_models.dart';
import '../../../features/subscription/models/subscription_models.dart';
import '../guest/guest_mode.dart';

final subscriptionRepositoryProvider = Provider<SubscriptionRepository>(
  (ref) => SubscriptionRepository(ref.watch(dataClientProvider)),
);

/// -- A payment the server refused, with its reason (payments_off, pay_on_web, refused ...).
class PaymentException implements XAppException {
  const PaymentException(this.message, {this.code = 'refused'});

  @override
  final String message;
  final String code;

  bool get payOnWeb => code == 'pay_on_web';
  bool get paymentsOff => code == 'payments_off';

  /// From a FunctionException of create_order / verify_payment.
  factory PaymentException.from(FunctionException e) {
    final details = e.details is Map ? (e.details as Map).cast<String, dynamic>() : const <String, dynamic>{};
    return PaymentException(
      details['error'] as String? ?? 'Could not start the payment. Please try again.',
      code: details['code'] as String? ?? 'refused',
    );
  }

  @override
  String toString() => message;
}

/// -- Plans, the library's subscription, prices, orders and payments. Every price comes from the server.
class SubscriptionRepository {
  SubscriptionRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Active plans as Administration created them.
  Future<List<SubscriptionPlanModel>> fetchActivePlans() async {
    final rows = await _supabase
        .from('subscription_plans')
        .select()
        .eq('is_active', true)
        .order('sort_order', ascending: true)
        .order('name', ascending: true);
    return rows.map(SubscriptionPlanModel.fromJson).toList();
  }

  Future<LibrarySubscriptionModel?> fetchSubscription(String libraryId) async {
    final row = await _supabase.from('library_subscriptions').select().eq('library_id', libraryId).maybeSingle();
    return row == null ? null : LibrarySubscriptionModel.fromJson(row);
  }

  Future<ScheduledPlanChangeModel?> fetchScheduledChange(String libraryId) async {
    final row = await _supabase
        .from('scheduled_plan_changes')
        .select('*, plan:subscription_plans(name)')
        .eq('library_id', libraryId)
        .eq('status', 'scheduled')
        .maybeSingle();
    return row == null ? null : ScheduledPlanChangeModel.fromJson(row);
  }

  /// The server's price for [intent] right now.
  /// Active offers this library may use (targeted, started, not ended). Scheduled offers are not included.
  Future<List<PlanOffer>> fetchLibraryOffers(String libraryId) async {
    final rows = await _supabase.rpc('library_plan_offers', params: {'p_library': libraryId}) as List;
    return rows.cast<Map<String, dynamic>>().map(PlanOffer.fromJson).toList();
  }

  Future<SubscriptionQuote> quote(String libraryId, PaymentIntent intent) async {
    final json = await _supabase.rpc(
      'quote_subscription',
      params: {
        'p_library': libraryId,
        'p_type': intent.type.value,
        'p_plan': intent.planId,
        'p_months': intent.months,
        'p_seats': intent.seats,
      },
    );
    return SubscriptionQuote.fromJson((json as Map).cast<String, dynamic>());
  }

  /// create_order Edge Function: the server prices the order and creates the Razorpay order.
  Future<CreatedOrder> createOrder(String libraryId, PaymentIntent intent, {required String platform}) async {
    try {
      final response = await _supabase.functions.invoke(
        'create_order',
        body: {'library_id': libraryId, ...intent.toJson(), 'platform': platform},
      );
      return CreatedOrder.fromJson((response.data as Map).cast<String, dynamic>());
    } on FunctionException catch (e) {
      throw PaymentException.from(e);
    }
  }

  /// verify_payment Edge Function: checks Razorpay's signature. Returns the order status ("verified" or "paid").
  Future<String> verifyPayment({
    required String orderId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    try {
      final response = await _supabase.functions.invoke(
        'verify_payment',
        body: {
          'order_id': orderId,
          'razorpay_order_id': razorpayOrderId,
          'razorpay_payment_id': razorpayPaymentId,
          'razorpay_signature': razorpaySignature,
        },
      );
      return (response.data as Map)['status'] as String? ?? 'verified';
    } on FunctionException catch (e) {
      throw PaymentException.from(e);
    }
  }

  Future<SubscriptionOrderModel?> fetchOrder(String orderId) async {
    final row = await _supabase.from('subscription_orders').select().eq('id', orderId).maybeSingle();
    return row == null ? null : SubscriptionOrderModel.fromJson(row);
  }

  /// Payment history, newest first (owner: own library; Administration: any).
  Future<List<SubscriptionOrderModel>> fetchOrders(String libraryId, {int limit = 100}) async {
    final rows = await _supabase
        .from('subscription_orders')
        .select()
        .eq('library_id', libraryId)
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.map(SubscriptionOrderModel.fromJson).toList();
  }

  /// "Payment on web": a one-time link that opens the website's payment page already logged in.
  Future<String> createWebHandoff(String libraryId, PaymentIntent intent) async {
    try {
      final response = await _supabase.functions.invoke(
        'create_web_handoff',
        body: {'library_id': libraryId, 'intent': intent.toJson()},
      );
      return (response.data as Map)['url'] as String;
    } on FunctionException catch (e) {
      throw PaymentException.from(e);
    }
  }

  /// The website's /pay page: exchanges the one-time token for a sign-in of the same user.
  /// Returns the library id and the payment intent.
  Future<({String libraryId, PaymentIntent intent})> redeemWebHandoff(String token) async {
    final Map<String, dynamic> data;
    try {
      final response = await _supabase.functions.invoke('redeem_web_handoff', body: {'token': token});
      data = (response.data as Map).cast<String, dynamic>();
    } on FunctionException catch (e) {
      throw PaymentException.from(e);
    }
    await _supabase.auth.verifyOTP(type: OtpType.magiclink, tokenHash: data['token_hash'] as String);
    return (
      libraryId: data['library_id'] as String,
      intent: PaymentIntent.fromJson(((data['intent'] as Map?) ?? const {}).cast<String, dynamic>()),
    );
  }

  /// Cancels a plan change before it starts; a paid one is refunded in full. Returns a message for the owner.
  Future<String> cancelPlanChange(String changeId) async {
    try {
      final response = await _supabase.functions.invoke('cancel_plan_change', body: {'change_id': changeId});
      final data = (response.data as Map).cast<String, dynamic>();
      if (data['refunded'] == true) return 'Cancelled. The payment is refunded to you.';
      return data['message'] as String? ?? 'Cancelled.';
    } on FunctionException catch (e) {
      throw PaymentException.from(e);
    }
  }

  /// Trial, payments and extensions of a library, newest first (owner: own library only; Administration: any).
  Future<List<SubscriptionHistoryModel>> fetchHistory(String libraryId) async {
    final rows = await _supabase
        .from('subscription_history')
        .select('type, duration_label, start_date, end_date, amount, note, done_by, created_at')
        .eq('library_id', libraryId)
        .order('created_at', ascending: false);
    return rows.map(SubscriptionHistoryModel.fromJson).toList();
  }
}
