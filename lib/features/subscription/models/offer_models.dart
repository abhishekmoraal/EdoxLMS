import '../../../utils/helpers/helper_function.dart';

/// -- Who an offer is for (public.plan_offers.target).
enum OfferTarget {
  all('all', 'All libraries'),
  trial('trial', 'On free trial'),
  expired('expired', 'Expired libraries'),
  selected('selected', 'Selected libraries');

  const OfferTarget(this.value, this.label);
  final String value, label;

  static OfferTarget fromValue(String? value) =>
      OfferTarget.values.firstWhere((t) => t.value == value, orElse: () => OfferTarget.all);
}

/// -- An offer's state: Active (price applies now), Scheduled (starts later, hidden from libraries), Ended, Removed.
enum OfferStatus {
  active('active', 'Active'),
  scheduled('scheduled', 'Scheduled'),
  ended('ended', 'Ended'),
  removed('removed', 'Removed');

  const OfferStatus(this.value, this.label);
  final String value, label;

  static OfferStatus fromValue(String? value) =>
      OfferStatus.values.firstWhere((s) => s.value == value, orElse: () => OfferStatus.ended);
}

/// -- A lower price for a plan, for a time window (one offer price per period: 1, 3, 6 or 12 months). The server
/// charges it only while it is active and only to targeted libraries.
class PlanOffer {
  const PlanOffer({
    required this.id,
    required this.planId,
    required this.offerPrices,
    required this.startsAt,
    required this.endsAt,
    this.planName,
    this.label,
    this.target = OfferTarget.all,
    this.targetLibraries = const [],
    this.notify = true,
    this.notifiedAt,
    this.removedAt,
    this.createdByName,
    this.createdAt,
    this.status,
    this.librariesPaid = 0,
    this.revenue = 0,
  });

  final String id, planId;
  final String? planName, label, createdByName;

  /// Months → offer price (only the periods with an offer).
  final Map<int, double> offerPrices;
  final DateTime startsAt, endsAt;
  final DateTime? notifiedAt, removedAt, createdAt;
  final OfferTarget target;
  final List<String> targetLibraries;
  final bool notify;

  /// From the server (Administration); computed from the dates otherwise.
  final OfferStatus? status;
  final int librariesPaid;
  final double revenue;

  /// Status now (the server's, or from the dates when the server did not send one).
  OfferStatus statusAt(DateTime now) {
    if (removedAt != null) return OfferStatus.removed;
    if (now.isBefore(startsAt)) return OfferStatus.scheduled;
    if (!now.isBefore(endsAt)) return OfferStatus.ended;
    return OfferStatus.active;
  }

  bool isActiveAt(DateTime now) => statusAt(now) == OfferStatus.active;

  /// The offer price for [months] when it is below [normal], else null.
  double? priceFor(int months, double? normal) {
    final price = offerPrices[months];
    if (price == null || (normal != null && price >= normal)) return null;
    return price;
  }

  /// "Offer ends in 3 days", "Offer ends in 5 hours", "Offer ends in 20 minutes".
  String countdown(DateTime now) {
    final left = endsAt.difference(now);
    if (left.isNegative) return 'Offer ended';
    if (left.inDays >= 1) return 'Offer ends in ${left.inDays} day${left.inDays == 1 ? '' : 's'}';
    if (left.inHours >= 1) return 'Offer ends in ${left.inHours} hour${left.inHours == 1 ? '' : 's'}';
    final minutes = left.inMinutes < 1 ? 1 : left.inMinutes;
    return 'Offer ends in $minutes minute${minutes == 1 ? '' : 's'}';
  }

  /// "Offer ends on 05 Nov 2026, 11:59 PM" (India time).
  String get endsLabel => 'Offer ends on ${XHelperFunctions.formatInIndia(endsAt, 'dd MMM yyyy, h:mm a')}';

  factory PlanOffer.fromJson(Map<String, dynamic> json) {
    final prices = (json['offer_prices'] as Map?)?.cast<String, dynamic>() ?? const {};
    DateTime? time(String key) => json[key] == null ? null : DateTime.parse(json[key] as String);
    return PlanOffer(
      id: json['id'] as String,
      planId: json['plan_id'] as String,
      planName: json['plan_name'] as String?,
      label: (json['label'] as String?)?.trim().isEmpty ?? true ? null : (json['label'] as String).trim(),
      offerPrices: {
        for (final e in prices.entries)
          if (int.tryParse(e.key) != null && e.value is num) int.parse(e.key): (e.value as num).toDouble(),
      },
      startsAt: DateTime.parse(json['starts_at'] as String),
      endsAt: DateTime.parse(json['ends_at'] as String),
      target: OfferTarget.fromValue(json['target'] as String?),
      targetLibraries: ((json['target_libraries'] as List?) ?? const []).cast<String>(),
      notify: json['notify'] != false,
      notifiedAt: time('notified_at'),
      removedAt: time('removed_at'),
      createdByName: json['created_by_name'] as String?,
      createdAt: time('created_at'),
      status: json['status'] == null ? null : OfferStatus.fromValue(json['status'] as String?),
      librariesPaid: (json['libraries_paid'] as num?)?.toInt() ?? 0,
      revenue: (json['revenue'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// -- One payment made with an offer (usage report).
class OfferPayment {
  const OfferPayment({
    required this.libraryName,
    required this.amount,
    this.paidAt,
    this.planPrice,
    this.normalPlanPrice,
    this.months,
  });

  final String libraryName;
  final double amount;
  final double? planPrice, normalPlanPrice;
  final DateTime? paidAt;
  final int? months;

  factory OfferPayment.fromJson(Map<String, dynamic> json) => OfferPayment(
    libraryName: json['library_name'] as String? ?? 'Deleted library',
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    planPrice: (json['plan_price'] as num?)?.toDouble(),
    normalPlanPrice: (json['normal_plan_price'] as num?)?.toDouble(),
    paidAt: json['paid_at'] == null ? null : DateTime.parse(json['paid_at'] as String),
    months: (json['months'] as num?)?.toInt(),
  );
}

/// -- How an offer was used: libraries that paid with it, total revenue and the price cut given.
class OfferReport {
  const OfferReport({this.librariesPaid = 0, this.revenue = 0, this.savings = 0, this.payments = const []});

  final int librariesPaid;
  final double revenue, savings;
  final List<OfferPayment> payments;

  factory OfferReport.fromJson(Map<String, dynamic> json) => OfferReport(
    librariesPaid: (json['libraries_paid'] as num?)?.toInt() ?? 0,
    revenue: (json['revenue'] as num?)?.toDouble() ?? 0,
    savings: (json['savings'] as num?)?.toDouble() ?? 0,
    payments: ((json['payments'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(OfferPayment.fromJson)
        .toList(),
  );
}
