import '../../../utils/constants/enums.dart';
import '../../../utils/helpers/helper_function.dart';
import '../../seats/models/seat_models.dart';

/// -- Status of a plan from its last day.
MemberStatus planStatus(DateTime? end) {
  if (end == null) return MemberStatus.expired;
  final days = end.difference(XHelperFunctions.todayInIndia()).inDays;
  if (days < 0) return MemberStatus.expired;
  if (days <= 7) return MemberStatus.expiringSoon;
  return MemberStatus.active;
}

/// -- One shift of a member: its seat (or Unassigned) and its own plan dates.
class MemberShiftModel {
  const MemberShiftModel({
    required this.id,
    required this.shift,
    this.seatId,
    this.seatLabel,
    required this.startDate,
    required this.endDate,
    this.planLabel,
  });

  final String id;
  final ShiftModel shift;
  final String? seatId, seatLabel, planLabel;
  final DateTime startDate, endDate;

  int get daysLeft => endDate.difference(XHelperFunctions.todayInIndia()).inDays;
  bool get isActive => daysLeft >= 0;
  bool get hasSeat => seatId != null;
  MemberStatus get status => planStatus(endDate);

  factory MemberShiftModel.fromJson(Map<String, dynamic> json) {
    final shift = (json['shift'] as Map).cast<String, dynamic>();
    return MemberShiftModel(
      id: json['id'] as String,
      shift: ShiftModel.fromJson({...shift, 'id': json['shift_id']}),
      seatId: json['seat_id'] as String?,
      seatLabel: (json['seat'] as Map?)?['label'] as String?,
      startDate: XHelperFunctions.parseDbDate(json['start_date'])!,
      endDate: XHelperFunctions.parseDbDate(json['end_date'])!,
      planLabel: json['plan_label'] as String?,
    );
  }
}

/// -- A library member (student) with their shifts, seats and locker.
class MemberModel {
  const MemberModel({
    required this.id,
    required this.fullName,
    required this.mobile,
    required this.gender,
    this.altMobile,
    this.email,
    this.address,
    this.aadhaar,
    this.lockerId,
    this.lockerLabel,
    this.lockerAssignedAt,
    this.notes,
    this.shifts = const [],
    required this.createdAt,
    this.deletedAt,
  });

  final String id, fullName, mobile;
  final Gender gender;
  final String? altMobile, email, address, aadhaar, notes, lockerId, lockerLabel;

  /// When the current locker was given (stamped by the database).
  final DateTime? lockerAssignedAt;

  /// Sorted by shift start time.
  final List<MemberShiftModel> shifts;
  final DateTime createdAt;
  final DateTime? deletedAt;

  /// Columns to select, with every shift (shift, seat, dates) and the locker. The seat and locker name their foreign key:
  /// members and member shifts also point to seats / lockers for the Bin (deleted_seat_id, deleted_locker_id), and
  /// without the name the server refuses the query as ambiguous.
  static const selectColumns =
      '*, locker:lockers!members_locker_id_fkey(label), '
      'member_shifts(id, shift_id, seat_id, start_date, end_date, plan_label, '
      'shift:shifts(type, name, start_time, end_time, default_fee, enabled), '
      'seat:seats!member_shifts_seat_id_fkey(label))';

  List<MemberShiftModel> get activeShifts => shifts.where((s) => s.isActive).toList();

  /// Last day of the plan that ends last.
  DateTime? get planEnd => shifts.isEmpty ? null : shifts.map((s) => s.endDate).reduce((a, b) => a.isAfter(b) ? a : b);

  /// Days until the latest plan ends (0 = last day, negative = every shift expired).
  int get daysLeft => planEnd == null ? -1 : planEnd!.difference(XHelperFunctions.todayInIndia()).inDays;

  /// Expired when no shift is active; expiring soon when an active shift ends within 7 days.
  MemberStatus get status {
    final active = activeShifts;
    if (active.isEmpty) return MemberStatus.expired;
    if (active.any((s) => s.status == MemberStatus.expiringSoon)) return MemberStatus.expiringSoon;
    return MemberStatus.active;
  }

  bool get isActive => activeShifts.isNotEmpty;
  bool get hasSeat => shifts.any((s) => s.hasSeat);

  /// "A1 (Morning), A3 (Evening)" or "No seat".
  String get placeLabel {
    if (shifts.isEmpty) return 'No shift';
    return shifts.map((s) => '${s.shift.name}${s.seatLabel == null ? ' · no seat' : ' · ${s.seatLabel}'}').join(', ');
  }

  /// Filters work per shift: a member shows if any of their shifts matches. [present] holds the members who checked
  /// in today.
  bool matches(MemberFilter filter, {Set<String> present = const {}}) => switch (filter) {
    MemberFilter.present => present.contains(id),
    MemberFilter.all => true,
    MemberFilter.active => shifts.any((s) => s.isActive),
    MemberFilter.expiringSoon => shifts.any((s) => s.status == MemberStatus.expiringSoon),
    MemberFilter.expired => shifts.any((s) => !s.isActive) || shifts.isEmpty,
    MemberFilter.unassigned => shifts.any((s) => s.isActive && !s.hasSeat),
  };

  /// The member (not [exceptId]) who already has [mobile], if any. Two students cannot share a mobile number.
  static MemberModel? withMobile(List<MemberModel> members, String mobile, {String? exceptId}) {
    for (final m in members) {
      if (m.mobile == mobile && m.id != exceptId) return m;
    }
    return null;
  }

  /// The member (not [exceptId]) who already has [email] (any case), if any. The email is the member's ID in the EDOX
  /// student app, so it is unique in the library.
  static MemberModel? withEmail(List<MemberModel> members, String email, {String? exceptId}) {
    final wanted = email.trim().toLowerCase();
    for (final m in members) {
      if (m.email?.toLowerCase() == wanted && m.id != exceptId) return m;
    }
    return null;
  }

  bool matchesSearch(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return fullName.toLowerCase().contains(q) ||
        mobile.contains(q) ||
        (email?.contains(q) ?? false) ||
        shifts.any((s) => (s.seatLabel?.toLowerCase().contains(q) ?? false) || s.shift.name.toLowerCase().contains(q));
  }

  factory MemberModel.fromJson(Map<String, dynamic> json) {
    final shifts =
        ((json['member_shifts'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(MemberShiftModel.fromJson)
            .toList()
          ..sort(
            (a, b) =>
                XHelperFunctions.timeToMinutes(a.shift.startTime)
                    .compareTo(XHelperFunctions.timeToMinutes(b.shift.startTime)),
          );
    return MemberModel(
      id: json['id'] as String,
      fullName: json['full_name'] as String,
      mobile: json['mobile'] as String,
      gender: Gender.fromValue(json['gender'] as String?),
      altMobile: json['alt_mobile'] as String?,
      email: json['email'] as String?,
      address: json['address'] as String?,
      aadhaar: json['aadhaar'] as String?,
      lockerId: json['locker_id'] as String?,
      lockerLabel: (json['locker'] as Map?)?['label'] as String?,
      lockerAssignedAt: json['locker_assigned_at'] == null
          ? null
          : DateTime.parse(json['locker_assigned_at'] as String),
      notes: json['notes'] as String?,
      shifts: shifts,
      createdAt: DateTime.parse(json['created_at'] as String),
      deletedAt: json['deleted_at'] == null ? null : DateTime.parse(json['deleted_at'] as String),
    );
  }
}

/// -- A fee payment (new admission or renewal).
class PaymentModel {
  const PaymentModel({
    required this.id,
    required this.kind,
    required this.amount,
    required this.method,
    required this.months,
    required this.periodStart,
    required this.periodEnd,
    this.planLabel,
    this.slotName,
    this.seatLabel,
    this.collectedByName,
    this.memberId,
    required this.paidAt,
  });

  final String id, kind;
  final double amount;
  final PaymentMethod method;
  final int months;
  final DateTime periodStart, periodEnd, paidAt;
  final String? planLabel, slotName, seatLabel, collectedByName, memberId;

  factory PaymentModel.fromJson(Map<String, dynamic> json) {
    return PaymentModel(
      id: json['id'] as String,
      kind: json['kind'] as String,
      amount: (json['amount'] as num).toDouble(),
      method: PaymentMethod.fromValue(json['method'] as String?),
      months: json['months'] as int,
      periodStart: XHelperFunctions.parseDbDate(json['period_start'])!,
      periodEnd: XHelperFunctions.parseDbDate(json['period_end'])!,
      planLabel: json['plan_label'] as String?,
      slotName: json['slot_name'] as String?,
      seatLabel: json['seat_label'] as String?,
      collectedByName: json['collected_by_name'] as String?,
      memberId: json['member_id'] as String?,
      paidAt: DateTime.parse(json['paid_at'] as String),
    );
  }
}

/// -- One entry in a member's history (payments, renewals, seat and shift changes ...).
class MemberEventModel {
  const MemberEventModel({
    required this.kind,
    required this.details,
    this.actorName,
    required this.createdAt,
    this.memberName,
    this.memberId,
  });

  final String kind;
  final Map<String, dynamic> details;
  final String? actorName, memberName, memberId;
  final DateTime createdAt;

  /// Readable sentence, e.g. "Seat changed from A1 to B4".
  String get title {
    String money() {
      final amount = details['amount'];
      return amount is num ? XHelperFunctions.formatRupees(amount) : '';
    }

    String months() => details['months'] == 1 ? '1 month' : '${details['months']} months';
    String fromTo(String what) {
      final from = details['from'], to = details['to'];
      if (from == null) return '$what set to $to';
      if (to == null) return '$what $from removed';
      return '$what changed from $from to $to';
    }

    return switch (kind) {
      'joined' => 'Joined${details['slot'] != null ? ' (${details['slot']})' : ''}',
      'payment' => 'Paid ${money()} for ${months()}',
      'renewal' => 'Renewed${details['shift'] != null ? ' ${details['shift']}' : ''}: ${money()} for ${months()}',
      'seat_changed' => fromTo('Seat'),
      'seat_unassigned' =>
        'Removed from seat ${details['from'] ?? ''}${details['shift'] != null ? ' (${details['shift']})' : ''}',
      'shift_added' => 'Added ${details['shift']}: ${money()} for ${months()}',
      'shift_removed' => 'Stopped ${details['shift']}',
      'slot_changed' => fromTo('Shift'),
      'locker_changed' => fromTo('Locker'),
      'details_edited' => 'Details edited',
      'deleted' => 'Moved to bin',
      'restored' => 'Restored from bin',
      'invoice_sent' => 'Invoice sent on WhatsApp',
      'invoice_shared' => 'Invoice PDF shared',
      'attendance_manual' =>
        details['action'] == 'check_out' ? 'Checked out (marked by staff)' : 'Checked in (marked by staff)',
      'attendance_device_reset' => 'Attendance phone reset',
      _ => kind,
    };
  }

  factory MemberEventModel.fromJson(Map<String, dynamic> json) {
    return MemberEventModel(
      kind: json['kind'] as String,
      details: (json['details'] as Map?)?.cast<String, dynamic>() ?? const {},
      actorName: json['actor_name'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      memberName: json['member_name'] as String?,
      memberId: json['member_id'] as String?,
    );
  }
}
