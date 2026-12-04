/// -- Numbers on the Administration dashboard.
class AdminDashboardModel {
  const AdminDashboardModel({
    required this.totalLibraries,
    required this.onTrial,
    required this.paid,
    required this.expired,
    required this.expiringSoon,
    required this.revenueThisMonth,
    required this.trialEnding,
  });

  final int totalLibraries, onTrial, paid, expired, expiringSoon;
  final double revenueThisMonth;
  final List<TrialEndingLibrary> trialEnding;

  factory AdminDashboardModel.fromJson(Map<String, dynamic> json) {
    return AdminDashboardModel(
      totalLibraries: json['total_libraries'] as int? ?? 0,
      onTrial: json['on_trial'] as int? ?? 0,
      paid: json['paid'] as int? ?? 0,
      expired: json['expired'] as int? ?? 0,
      expiringSoon: json['expiring_soon'] as int? ?? 0,
      revenueThisMonth: (json['revenue_this_month'] as num?)?.toDouble() ?? 0,
      trialEnding: ((json['trial_ending'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(TrialEndingLibrary.fromJson)
          .toList(),
    );
  }
}

class TrialEndingLibrary {
  const TrialEndingLibrary({required this.id, required this.name, this.ownerPhone, required this.accessUntil});

  final String id, name;
  final String? ownerPhone;
  final DateTime accessUntil;

  factory TrialEndingLibrary.fromJson(Map<String, dynamic> json) {
    return TrialEndingLibrary(
      id: json['id'] as String,
      name: json['name'] as String,
      ownerPhone: json['owner_phone'] as String?,
      accessUntil: DateTime.parse(json['access_until'] as String),
    );
  }
}

/// -- A library in the Administration list.
class AdminLibraryModel {
  const AdminLibraryModel({
    required this.id,
    required this.name,
    required this.address,
    this.location,
    this.ownerName,
    this.ownerPhone,
    this.ownerEmail,
    this.planName,
    required this.isTrial,
    required this.accessUntil,
    this.seatLimit,
    required this.seatCount,
    required this.memberCount,
    required this.createdAt,
    this.planId,
    this.suspendedAt,
    this.suspendedReason,
    this.adminNote,
    this.includedSeats,
    this.extraSeats = 0,
    this.subscriptionStatus,
    this.scheduledPlan,
    this.scheduledAt,
    this.startsAt,
  });

  final String id, name, address;
  final String? location, ownerName, ownerPhone, ownerEmail, planName, planId, suspendedReason, adminNote;
  final bool isTrial;
  final DateTime accessUntil, createdAt;
  final DateTime? suspendedAt;
  final int? seatLimit, includedSeats;
  final int seatCount, memberCount, extraSeats;

  /// trial, active, grace or expired (from the server).
  final String? subscriptionStatus, scheduledPlan;
  final DateTime? scheduledAt, startsAt;

  bool get isSuspended => suspendedAt != null;
  bool get inGrace => subscriptionStatus == 'grace';

  /// Has time left on the trial or plan (a suspended library may still have time left).
  bool get hasTimeLeft => accessUntil.isAfter(DateTime.now());

  /// Can be used: time left and not suspended.
  bool get isActive => hasTimeLeft && !isSuspended;

  /// Ends within 7 days (and is not suspended).
  bool get isExpiringSoon => isActive && accessUntil.isBefore(DateTime.now().add(const Duration(days: 7)));

  String get statusLabel {
    if (isSuspended) return 'Suspended';
    if (!hasTimeLeft) return inGrace ? 'Grace period' : 'Expired';
    return isTrial ? 'On trial' : 'Paid';
  }

  bool matchesSearch(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return name.toLowerCase().contains(q) ||
        (ownerName?.toLowerCase().contains(q) ?? false) ||
        (ownerPhone?.contains(q) ?? false) ||
        (ownerEmail?.toLowerCase().contains(q) ?? false) ||
        (location?.toLowerCase().contains(q) ?? false);
  }

  factory AdminLibraryModel.fromJson(Map<String, dynamic> json) {
    return AdminLibraryModel(
      id: json['id'] as String,
      name: json['name'] as String,
      address: json['address'] as String? ?? '',
      location: json['location'] as String?,
      ownerName: json['owner_name'] as String?,
      ownerPhone: json['owner_phone'] as String?,
      ownerEmail: json['owner_email'] as String?,
      planName: json['plan_name'] as String?,
      isTrial: json['is_trial'] as bool? ?? false,
      accessUntil: DateTime.parse(json['access_until'] as String),
      seatLimit: json['seat_limit'] as int?,
      seatCount: (json['seat_count'] as num?)?.toInt() ?? 0,
      memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(json['created_at'] as String),
      planId: json['plan_id'] as String?,
      suspendedAt: json['suspended_at'] == null ? null : DateTime.parse(json['suspended_at'] as String),
      suspendedReason: json['suspended_reason'] as String?,
      adminNote: json['admin_note'] as String?,
      includedSeats: (json['included_seats'] as num?)?.toInt(),
      extraSeats: (json['extra_seats'] as num?)?.toInt() ?? 0,
      subscriptionStatus: json['status'] as String?,
      scheduledPlan: json['scheduled_plan'] as String?,
      scheduledAt: json['scheduled_at'] == null ? null : DateTime.parse(json['scheduled_at'] as String),
      startsAt: json['starts_at'] == null ? null : DateTime.parse(json['starts_at'] as String),
    );
  }
}

/// -- A problem or feedback message from a library admin.
class SupportMessageModel {
  const SupportMessageModel({
    required this.id,
    required this.libraryId,
    this.libraryName,
    required this.message,
    required this.status,
    this.reply,
    this.repliedAt,
    required this.createdAt,
  });

  final String id, libraryId, message, status;
  final String? libraryName, reply;
  final DateTime? repliedAt;
  final DateTime createdAt;

  bool get isOpen => status == 'open';

  factory SupportMessageModel.fromJson(Map<String, dynamic> json) {
    return SupportMessageModel(
      id: json['id'] as String,
      libraryId: json['library_id'] as String,
      libraryName: (json['library'] as Map?)?['name'] as String?,
      message: json['message'] as String,
      status: json['status'] as String,
      reply: json['reply'] as String?,
      repliedAt: json['replied_at'] == null ? null : DateTime.parse(json['replied_at'] as String),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}
