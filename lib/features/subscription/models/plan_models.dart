import '../../../utils/constants/enums.dart';

/// -- A plan priced for one library and duration (from the quote_plans RPC).
class PlanQuote {
  const PlanQuote({
    required this.planId,
    required this.name,
    this.description,
    required this.pricingType,
    required this.months,
    required this.price,
    this.seatLimit,
  });

  final String planId, name;
  final String? description;
  final PricingType pricingType;
  final int months;
  final double price;
  final int? seatLimit;

  factory PlanQuote.fromJson(Map<String, dynamic> json) {
    return PlanQuote(
      planId: json['plan_id'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      pricingType: PricingType.fromValue(json['pricing_type'] as String?),
      months: json['months'] as int,
      price: (json['price'] as num).toDouble(),
      seatLimit: json['seat_limit'] as int?,
    );
  }
}

/// -- One seat range of a slab plan.
class PlanSlab {
  const PlanSlab({required this.minSeats, required this.maxSeats, required this.prices});

  final int minSeats, maxSeats;
  final Map<int, double> prices;

  factory PlanSlab.fromJson(Map<String, dynamic> json) {
    return PlanSlab(
      minSeats: json['min_seats'] as int,
      maxSeats: json['max_seats'] as int,
      prices: SubscriptionPlanModel.parsePrices(json['prices']),
    );
  }

  Map<String, dynamic> toJson() => {
    'min_seats': minSeats,
    'max_seats': maxSeats,
    'prices': SubscriptionPlanModel.pricesToJson(prices),
  };
}

/// -- A subscription plan as Administration edits it.
class SubscriptionPlanModel {
  const SubscriptionPlanModel({
    this.id,
    required this.name,
    this.description,
    required this.pricingType,
    this.prices = const {},
    this.includedSeats,
    this.extraSeatPrices = const {},
    this.slabs = const [],
    this.maxSeats,
    this.isActive = true,
    this.sortOrder = 0,
  });

  final String? id;
  final String name;
  final String? description;
  final PricingType pricingType;

  /// Months -> price (fixed price, or base price for base + per seat).
  final Map<int, double> prices;
  final int? includedSeats;
  final Map<int, double> extraSeatPrices;
  final List<PlanSlab> slabs;
  final int? maxSeats;
  final bool isActive;
  final int sortOrder;

  static Map<int, double> parsePrices(Object? value) {
    final map = (value as Map?) ?? const {};
    return {
      for (final entry in map.entries)
        if (entry.value != null) int.parse(entry.key.toString()): (entry.value as num).toDouble(),
    };
  }

  static Map<String, num> pricesToJson(Map<int, double> prices) => {
    for (final entry in prices.entries) entry.key.toString(): entry.value,
  };

  /// "₹149 / month + ₹5 per seat above 20" style summary.
  String get summary => switch (pricingType) {
    PricingType.fixed => 'Fixed price${maxSeats != null ? ', up to $maxSeats seats' : ''}',
    PricingType.basePlusSeat =>
      'Includes ${includedSeats ?? 0} seats, then per extra seat'
          '${maxSeats != null ? ', up to $maxSeats seats' : ''}',
    PricingType.slab => '${slabs.length} seat ranges',
  };

  factory SubscriptionPlanModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionPlanModel(
      id: json['id'] as String?,
      name: json['name'] as String,
      description: json['description'] as String?,
      pricingType: PricingType.fromValue(json['pricing_type'] as String?),
      prices: parsePrices(json['prices']),
      includedSeats: json['included_seats'] as int?,
      extraSeatPrices: parsePrices(json['extra_seat_prices']),
      slabs: ((json['slabs'] as List?) ?? const []).cast<Map<String, dynamic>>().map(PlanSlab.fromJson).toList(),
      maxSeats: json['max_seats'] as int?,
      isActive: json['is_active'] as bool? ?? true,
      sortOrder: json['sort_order'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name.trim(),
    'description': (description ?? '').trim().isEmpty ? null : description!.trim(),
    'pricing_type': pricingType.value,
    'prices': pricesToJson(prices),
    'included_seats': includedSeats,
    'extra_seat_prices': pricesToJson(extraSeatPrices),
    'slabs': slabs.map((s) => s.toJson()).toList(),
    'max_seats': maxSeats,
    'is_active': isActive,
    'sort_order': sortOrder,
  };
}

/// -- A subscription payment (Razorpay or manual extension by Administration).
class PlatformPaymentModel {
  const PlatformPaymentModel({
    required this.id,
    this.planName,
    required this.months,
    required this.amount,
    required this.status,
    required this.source,
    this.note,
    this.periodEnd,
    required this.createdAt,
  });

  final String id, status, source;
  final String? planName, note;
  final int months;
  final double amount;
  final DateTime? periodEnd;
  final DateTime createdAt;

  factory PlatformPaymentModel.fromJson(Map<String, dynamic> json) {
    return PlatformPaymentModel(
      id: json['id'] as String,
      planName: json['plan_name'] as String?,
      months: json['months'] as int,
      amount: (json['amount'] as num).toDouble(),
      status: json['status'] as String,
      source: json['source'] as String,
      note: json['note'] as String?,
      periodEnd: json['period_end'] == null ? null : DateTime.parse(json['period_end'] as String),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}
