import '../../../utils/constants/enums.dart';
import '../../../utils/helpers/helper_function.dart';

/// -- A subscription plan as Administration edits it: included seats, a price for each period (1, 3, 6, 12 months)
/// and, optionally, extra seats at a fee per seat per month. Price changes apply only to new purchases and renewals.
class SubscriptionPlanModel {
  const SubscriptionPlanModel({
    this.id,
    required this.name,
    this.description,
    this.prices = const {},
    this.includedSeats = 0,
    this.allowExtraSeats = true,
    this.extraSeatFee = 0,
    this.maxExtraSeats,
    this.isActive = true,
    this.sortOrder = 0,
  });

  final String? id;
  final String name;
  final String? description;

  /// Months -> price of the plan for that period.
  final Map<int, double> prices;
  final int includedSeats;
  final bool allowExtraSeats;

  /// Fee for one extra seat for one month.
  final double extraSeatFee;

  /// Optional cap on extra seats (null = no cap).
  final int? maxExtraSeats;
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

  /// Periods this plan is sold for, in order.
  List<int> get durations => [
    for (final m in planDurations)
      if (prices[m] != null) m,
  ];

  /// Most seats a library on this plan can have (null = no cap).
  int? get maxSeats =>
      !allowExtraSeats ? includedSeats : (maxExtraSeats == null ? null : includedSeats + maxExtraSeats!);

  /// Whether a library with [seats] seats can use this plan (with extra seats when allowed).
  bool fits(int seats) => maxSeats == null || seats <= maxSeats!;

  /// "50 seats included · ₹2 per extra seat per month" style summary.
  String get summary {
    final extra = !allowExtraSeats
        ? 'no extra seats'
        : '${XHelperFunctions.formatRupees(extraSeatFee)} per extra seat per month'
              '${maxExtraSeats != null ? ' (up to $maxExtraSeats)' : ''}';
    return '$includedSeats seats included · $extra';
  }

  factory SubscriptionPlanModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionPlanModel(
      id: json['id'] as String?,
      name: json['name'] as String,
      description: json['description'] as String?,
      prices: parsePrices(json['prices']),
      includedSeats: (json['included_seats'] as num?)?.toInt() ?? 0,
      allowExtraSeats: json['allow_extra_seats'] as bool? ?? true,
      extraSeatFee: (json['extra_seat_fee'] as num?)?.toDouble() ?? 0,
      maxExtraSeats: (json['max_extra_seats'] as num?)?.toInt(),
      isActive: json['is_active'] as bool? ?? true,
      sortOrder: json['sort_order'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name.trim(),
    'description': (description ?? '').trim().isEmpty ? null : description!.trim(),
    'pricing_type': 'base_plus_seat',
    'prices': pricesToJson(prices),
    'included_seats': includedSeats,
    'allow_extra_seats': allowExtraSeats,
    'extra_seat_fee': allowExtraSeats ? extraSeatFee : 0,
    'max_extra_seats': allowExtraSeats ? maxExtraSeats : null,
    'is_active': isActive,
    'sort_order': sortOrder,
  };
}

/// -- One entry of a library's subscription history: the trial, a payment, extra seats, an upgrade or a manual
/// extension.
class SubscriptionHistoryModel {
  const SubscriptionHistoryModel({
    required this.type,
    this.durationLabel,
    required this.startDate,
    required this.endDate,
    this.amount = 0,
    this.note,
    this.doneBy,
    required this.createdAt,
  });

  /// trial, paid, extra_seats, upgrade or manual
  final String type;
  final String? durationLabel, note, doneBy;
  final DateTime startDate, endDate, createdAt;
  final double amount;

  String get typeLabel => switch (type) {
    'trial' => 'Trial',
    'paid' => 'Paid',
    'extra_seats' => 'Extra seats',
    'upgrade' => 'Plan upgrade',
    _ => 'Manual Extension',
  };

  /// ₹ for paid entries; "Free" for the trial, manual extensions and free extra seats.
  String get amountLabel =>
      type != 'trial' && type != 'manual' && amount > 0 ? XHelperFunctions.formatRupees(amount) : 'Free';

  factory SubscriptionHistoryModel.fromJson(Map<String, dynamic> json) => SubscriptionHistoryModel(
    type: json['type'] as String,
    durationLabel: json['duration_label'] as String?,
    startDate: DateTime.parse(json['start_date'] as String),
    endDate: DateTime.parse(json['end_date'] as String),
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    note: json['note'] as String?,
    doneBy: json['done_by'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
  );
}

/// -- dd-MM-yyyy in India time.
String istDate(DateTime time) => XHelperFunctions.formatInIndia(time, 'dd-MM-yyyy');
