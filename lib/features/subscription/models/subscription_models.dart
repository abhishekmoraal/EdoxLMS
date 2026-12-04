import '../../../utils/helpers/helper_function.dart';

/// -- What a payment is for. The server prices each one (public.price_subscription).
enum PaymentType {
  /// First plan after (or during) the free trial; bought during the trial it starts when the trial ends.
  newPlan('new', 'New plan'),
  renewal('renewal', 'Renewal'),

  /// Seats above the limit, for the days left in the current plan.
  extraSeats('extra_seats', 'Extra seats'),

  /// A different plan that starts automatically when the current plan ends.
  upgradeNextCycle('upgrade_next_cycle', 'Upgrade from next cycle'),

  /// A different plan that starts today; the rest of the current plan is not carried forward.
  upgradeNow('upgrade_now', 'Upgrade now'),
  manualExtension('manual_extension', 'Manual extension');

  const PaymentType(this.value, this.label);
  final String value;
  final String label;

  static PaymentType fromValue(String? value) =>
      PaymentType.values.firstWhere((t) => t.value == value, orElse: () => PaymentType.renewal);
}

/// -- What the owner wants to pay for (sent to create_order; the server works out the amount).
class PaymentIntent {
  const PaymentIntent({required this.type, this.planId, this.months, this.seats});

  final PaymentType type;
  final String? planId;
  final int? months;

  /// Extra seats to buy (extra-seat payments).
  final int? seats;

  Map<String, dynamic> toJson() => {'type': type.value, 'plan_id': planId, 'months': months, 'seats': seats};

  factory PaymentIntent.fromJson(Map<String, dynamic> json) => PaymentIntent(
    type: PaymentType.fromValue(json['type'] as String?),
    planId: json['plan_id'] as String?,
    months: (json['months'] as num?)?.toInt(),
    seats: (json['seats'] as num?)?.toInt(),
  );

  @override
  bool operator ==(Object other) =>
      other is PaymentIntent &&
      other.type == type &&
      other.planId == planId &&
      other.months == months &&
      other.seats == seats;

  @override
  int get hashCode => Object.hash(type, planId, months, seats);
}

/// -- trial / active / grace (read-only, can pay) / expired.
enum SubscriptionStatus {
  trial('trial', 'Free trial'),
  active('active', 'Active'),
  grace('grace', 'Grace period'),
  expired('expired', 'Expired');

  const SubscriptionStatus(this.value, this.label);
  final String value;
  final String label;

  static SubscriptionStatus fromValue(String? value) =>
      SubscriptionStatus.values.firstWhere((s) => s.value == value, orElse: () => SubscriptionStatus.expired);
}

/// -- The library's subscription (public.library_subscriptions).
class LibrarySubscriptionModel {
  const LibrarySubscriptionModel({
    required this.libraryId,
    this.planId,
    required this.isTrial,
    required this.startsAt,
    required this.endsAt,
    this.includedSeats,
    this.extraSeats = 0,
    required this.status,
  });

  final String libraryId;
  final String? planId;
  final bool isTrial;
  final DateTime startsAt, endsAt;
  final int? includedSeats;
  final int extraSeats;
  final SubscriptionStatus status;

  /// Included + extra seats; null during the trial (no limit).
  int? get seatLimit => isTrial ? null : (includedSeats ?? 0) + extraSeats;

  bool get hasEnded => !endsAt.isAfter(DateTime.now());

  /// Whole days left (rounded up, like the server's extra-seat price).
  int get daysLeft {
    final ms = endsAt.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / Duration.millisecondsPerDay).ceil();
  }

  factory LibrarySubscriptionModel.fromJson(Map<String, dynamic> json) => LibrarySubscriptionModel(
    libraryId: json['library_id'] as String,
    planId: json['plan_id'] as String?,
    isTrial: json['is_trial'] as bool? ?? false,
    startsAt: DateTime.parse(json['starts_at'] as String),
    endsAt: DateTime.parse(json['ends_at'] as String),
    includedSeats: (json['included_seats'] as num?)?.toInt(),
    extraSeats: (json['extra_seats'] as num?)?.toInt() ?? 0,
    status: SubscriptionStatus.fromValue(json['status'] as String?),
  );
}

/// -- A plan change waiting for its date (upgrade next cycle, or a plan bought during the trial).
class ScheduledPlanChangeModel {
  const ScheduledPlanChangeModel({
    required this.id,
    required this.planId,
    this.planName,
    required this.months,
    required this.effectiveAt,
    this.orderId,
  });

  final String id, planId;
  final String? planName, orderId;
  final int months;
  final DateTime effectiveAt;

  factory ScheduledPlanChangeModel.fromJson(Map<String, dynamic> json) => ScheduledPlanChangeModel(
    id: json['id'] as String,
    planId: json['plan_id'] as String,
    planName: (json['plan'] as Map?)?['name'] as String?,
    months: (json['months'] as num).toInt(),
    effectiveAt: DateTime.parse(json['effective_at'] as String),
    orderId: json['order_id'] as String?,
  );
}

/// -- The server's price for a payment (public.quote_subscription / create_order). The app only shows it.
class SubscriptionQuote {
  const SubscriptionQuote({
    required this.type,
    this.planId,
    this.planName,
    this.months,
    this.days,
    this.seats = 0,
    this.extraSeats = 0,
    this.includedSeats,
    this.fee = 0,
    this.planPrice = 0,
    this.extraAmount = 0,
    required this.amount,
    required this.startsAt,
    required this.endsAt,
    this.seatsInUse = 0,
    this.seatLimit,
    this.scheduled = false,
    this.forfeits = false,
    this.message = '',
    this.normalPlanPrice,
    this.offerId,
    this.offerLabel,
    this.offerEndsAt,
  });

  final PaymentType type;
  final String? planId, planName;

  /// Set when an offer lowered the plan price (the server decides): the normal price, the offer and its end.
  final double? normalPlanPrice;
  final String? offerId, offerLabel;
  final DateTime? offerEndsAt;

  bool get hasOffer => offerId != null && normalPlanPrice != null && normalPlanPrice! > planPrice;
  final int? months, days, includedSeats, seatLimit;
  final int seats, extraSeats, seatsInUse;
  final double fee, planPrice, extraAmount, amount;
  final DateTime startsAt, endsAt;

  /// Starts later (upgrade next cycle, or bought during the trial).
  final bool scheduled;

  /// Upgrade now while the current plan still runs: its remaining amount is lost.
  final bool forfeits;
  final String message;

  static const forfeitWarning = "Your current plan's remaining amount will not be carried forward or adjusted.";

  /// "Your plan is valid until 21 Dec 2026. Extra amount for 2 seats: ₹4."
  String get extraSeatsMessage =>
      'Your plan is valid until ${XHelperFunctions.formatInIndia(endsAt, 'dd MMM yyyy')}. '
      'Extra amount for $seats seat${seats == 1 ? '' : 's'}: ${XHelperFunctions.formatRupees(amount)}.';

  factory SubscriptionQuote.fromJson(Map<String, dynamic> json) {
    double money(String key) => (json[key] as num?)?.toDouble() ?? 0;
    int? whole(String key) => (json[key] as num?)?.toInt();
    return SubscriptionQuote(
      type: PaymentType.fromValue(json['type'] as String?),
      planId: json['plan_id'] as String?,
      planName: json['plan_name'] as String?,
      months: whole('months'),
      days: whole('days'),
      seats: whole('seats') ?? 0,
      extraSeats: whole('extra_seats') ?? 0,
      includedSeats: whole('included_seats'),
      fee: money('fee'),
      planPrice: money('plan_price'),
      extraAmount: money('extra_amount'),
      amount: money('amount'),
      startsAt: DateTime.parse(json['starts_at'] as String),
      endsAt: DateTime.parse(json['ends_at'] as String),
      seatsInUse: whole('seats_in_use') ?? 0,
      seatLimit: whole('seat_limit'),
      scheduled: json['scheduled'] == true,
      forfeits: json['forfeits'] == true,
      message: json['message'] as String? ?? '',
      normalPlanPrice: (json['normal_plan_price'] as num?)?.toDouble(),
      offerId: json['offer_id'] as String?,
      offerLabel: json['offer_label'] as String?,
      offerEndsAt: json['offer_ends_at'] == null ? null : DateTime.parse(json['offer_ends_at'] as String),
    );
  }
}

/// -- A subscription order (public.subscription_orders): Razorpay, offline or manual.
class SubscriptionOrderModel {
  const SubscriptionOrderModel({
    required this.id,
    this.libraryId = '',
    required this.type,
    this.planId,
    this.planName,
    this.months,
    this.seats = 0,
    required this.amount,
    required this.status,
    required this.source,
    this.razorpayPaymentId,
    this.failureReason,
    this.note,
    this.periodStart,
    this.periodEnd,
    this.paidAt,
    required this.createdAt,
  });

  final String id, libraryId, status, source;
  final PaymentType type;
  final String? planId, planName, razorpayPaymentId, failureReason, note;
  final int? months;
  final int seats;
  final double amount;
  final DateTime? periodStart, periodEnd, paidAt;
  final DateTime createdAt;

  bool get isPaid => status == 'paid';
  bool get isFailed => status == 'failed';

  /// Signature checked, waiting for Razorpay's webhook.
  bool get isConfirming => status == 'verified' || status == 'created';

  String get statusLabel => switch (status) {
    'paid' => 'Paid',
    'verified' => 'Confirming',
    'created' => 'Not paid',
    'failed' => 'Failed',
    'cancelled' => 'Cancelled',
    'refund_pending' => 'Refund pending',
    'refunded' => 'Refunded',
    _ => status,
  };

  /// What to pay again with Retry.
  PaymentIntent get intent => PaymentIntent(type: type, planId: planId, months: months, seats: seats);

  /// "Basic plan · 3 months", "2 extra seats", "Manual extension".
  String get title => switch (type) {
    PaymentType.extraSeats => '$seats extra seat${seats == 1 ? '' : 's'}',
    PaymentType.manualExtension => 'Manual extension',
    _ => '${planName ?? 'Plan'}${months == null ? '' : ' · $months month${months == 1 ? '' : 's'}'}',
  };

  factory SubscriptionOrderModel.fromJson(Map<String, dynamic> json) {
    DateTime? date(String key) => json[key] == null ? null : DateTime.parse(json[key] as String);
    return SubscriptionOrderModel(
      id: json['id'] as String,
      libraryId: json['library_id'] as String? ?? '',
      type: PaymentType.fromValue(json['type'] as String?),
      planId: json['plan_id'] as String?,
      planName: json['plan_name'] as String?,
      months: (json['months'] as num?)?.toInt(),
      seats: (json['seats'] as num?)?.toInt() ?? 0,
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      status: json['status'] as String? ?? 'created',
      source: json['source'] as String? ?? 'razorpay',
      razorpayPaymentId: json['razorpay_payment_id'] as String?,
      failureReason: json['failure_reason'] as String?,
      note: json['note'] as String?,
      periodStart: date('period_start'),
      periodEnd: date('period_end'),
      paidAt: date('paid_at'),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

/// -- create_order's answer: the order, and what Razorpay Checkout needs.
class CreatedOrder {
  const CreatedOrder({
    required this.orderId,
    required this.quote,
    this.razorpayOrderId,
    this.keyId,
    this.amountPaise = 0,
    this.description = '',
    this.contact,
    this.paid = false,
  });

  final String orderId;
  final SubscriptionQuote quote;
  final String? razorpayOrderId, keyId, contact;
  final int amountPaise;
  final String description;

  /// Nothing to pay: already applied.
  final bool paid;

  factory CreatedOrder.fromJson(Map<String, dynamic> json) => CreatedOrder(
    orderId: json['order_id'] as String,
    quote: SubscriptionQuote.fromJson(json),
    razorpayOrderId: json['razorpay_order_id'] as String?,
    keyId: json['key_id'] as String?,
    amountPaise: (json['amount_paise'] as num?)?.toInt() ?? 0,
    description: json['description'] as String? ?? '',
    contact: (json['prefill'] as Map?)?['contact'] as String?,
    paid: json['paid'] == true,
  );
}
