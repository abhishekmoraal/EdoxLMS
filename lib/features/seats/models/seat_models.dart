import '../../../utils/helpers/helper_function.dart';

/// -- The 7 fixed shift types. A library turns on only the ones it uses (max one of each).
enum ShiftType {
  complete('complete', 'Complete', ShiftGroup.complete, null),
  day('day', 'Day', ShiftGroup.day, null),
  morning('morning', 'Morning', ShiftGroup.day, 'day'),
  evening('evening', 'Evening', ShiftGroup.day, 'day'),
  night('night', 'Night', ShiftGroup.night, null),
  nightPhase1('night_phase_1', 'Night Phase 1', ShiftGroup.night, 'night'),
  nightPhase2('night_phase_2', 'Night Phase 2', ShiftGroup.night, 'night');

  const ShiftType(this.value, this.defaultName, this.group, this.parentValue);
  final String value;
  final String defaultName;
  final ShiftGroup group;
  final String? parentValue;

  ShiftType? get parent => parentValue == null ? null : fromValue(parentValue);
  bool get isChild => parentValue != null;

  static ShiftType fromValue(String? value) =>
      ShiftType.values.firstWhere((e) => e.value == value, orElse: () => ShiftType.complete);
}

enum ShiftGroup {
  complete('Complete'),
  day('Day'),
  night('Night');

  const ShiftGroup(this.label);
  final String label;

  List<ShiftType> get types => ShiftType.values.where((t) => t.group == this).toList();
}

/// -- A shift of a library: type, display name (renameable), timings, monthly fee, on/off.
class ShiftModel {
  const ShiftModel({
    required this.id,
    required this.type,
    required this.name,
    required this.startTime,
    required this.endTime,
    required this.defaultFee,
    required this.enabled,
  });

  final String id, name;
  final ShiftType type;

  /// Database times, "07:00:00". Complete is 00:00 - 00:00 (24 hours).
  final String startTime, endTime;

  /// Fee per month.
  final double defaultFee;
  final bool enabled;

  String get timeLabel => XHelperFunctions.timeRangeLabel(startTime, endTime);

  /// Uses the actual timings, never the name or type.
  bool overlaps(ShiftModel other) => XHelperFunctions.slotsOverlap(startTime, endTime, other.startTime, other.endTime);

  ShiftModel copyWith({String? name, String? startTime, String? endTime, double? defaultFee, bool? enabled}) {
    return ShiftModel(
      id: id,
      type: type,
      name: name ?? this.name,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      defaultFee: defaultFee ?? this.defaultFee,
      enabled: enabled ?? this.enabled,
    );
  }

  factory ShiftModel.fromJson(Map<String, dynamic> json) {
    return ShiftModel(
      id: json['id'] as String,
      type: ShiftType.fromValue(json['type'] as String?),
      name: json['name'] as String,
      startTime: json['start_time'] as String,
      endTime: json['end_time'] as String,
      defaultFee: (json['default_fee'] as num?)?.toDouble() ?? 0,
      enabled: json['enabled'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toSaveJson() => {
    'id': id,
    'name': name.trim(),
    'start_time': startTime,
    'end_time': endTime,
    'default_fee': defaultFee,
  };
}

/// -- Timing rules for a library's shifts (same rules as public.shift_timing_error in the database).
/// Day and Night must not overlap; Morning and Evening lie inside Day and don't overlap each other;
/// Night Phase 1 and 2 lie inside Night and don't overlap each other. Only shifts that are on are checked.
class ShiftRules {
  ShiftRules._();

  static const _siblingPairs = [
    (ShiftType.morning, ShiftType.evening),
    (ShiftType.day, ShiftType.night),
    (ShiftType.nightPhase1, ShiftType.nightPhase2),
  ];

  /// First problem, or null when the timings are fine.
  static String? timingError(List<ShiftModel> shifts) {
    final byType = {for (final s in shifts) s.type: s};
    String label(ShiftModel s) => '${s.name} (${s.timeLabel})';
    for (final (a, b) in _siblingPairs) {
      final x = byType[a], y = byType[b];
      if (x != null && y != null && x.enabled && y.enabled && x.overlaps(y)) {
        return '${label(x)} overlaps ${label(y)}. Please fix the timings.';
      }
    }
    for (final child in shifts.where((s) => s.enabled && s.type.isChild)) {
      final parent = byType[child.type.parent];
      if (parent != null &&
          !XHelperFunctions.timeWithin(child.startTime, child.endTime, parent.startTime, parent.endTime)) {
        return '${label(child)} must lie inside ${label(parent)}. Please fix the timings.';
      }
    }
    return null;
  }
}

class SeatModel {
  const SeatModel({
    required this.id,
    required this.series,
    required this.number,
    required this.label,
    this.underMaintenance = false,
    this.deletedAt,
  });

  final String id, series, label;
  final int number;
  final bool underMaintenance;
  final DateTime? deletedAt;

  factory SeatModel.fromJson(Map<String, dynamic> json) {
    return SeatModel(
      id: json['id'] as String,
      series: json['series'] as String,
      number: json['number'] as int,
      label: json['label'] as String,
      underMaintenance: json['under_maintenance'] as bool? ?? false,
      deletedAt: json['deleted_at'] == null ? null : DateTime.parse(json['deleted_at'] as String),
    );
  }
}

class LockerModel {
  const LockerModel({required this.id, required this.label});

  final String id, label;

  factory LockerModel.fromJson(Map<String, dynamic> json) {
    return LockerModel(id: json['id'] as String, label: json['label'] as String);
  }
}

/// -- The member who has a locker, and since when.
class LockerHolder {
  const LockerHolder({required this.memberId, required this.name, required this.mobile, this.assignedAt});

  final String memberId, name, mobile;
  final DateTime? assignedAt;

  factory LockerHolder.fromJson(Map<String, dynamic> json) => LockerHolder(
    memberId: json['id'] as String,
    name: json['full_name'] as String,
    mobile: json['mobile'] as String? ?? '',
    assignedAt: json['locker_assigned_at'] == null ? null : DateTime.parse(json['locker_assigned_at'] as String),
  );
}

/// -- One member in one shift, with an optional seat and its own plan dates (a row of member_shifts).
class SeatAssignment {
  const SeatAssignment({
    required this.id,
    required this.memberId,
    required this.memberName,
    this.memberMobile,
    required this.shiftId,
    this.seatId,
    required this.startDate,
    required this.endDate,
  });

  final String id, memberId, memberName, shiftId;
  final String? seatId, memberMobile;
  final DateTime startDate, endDate;

  /// Occupies the seat today.
  bool isActiveOn(DateTime day) => !day.isBefore(startDate) && !day.isAfter(endDate);

  bool overlapsDates(DateTime from, DateTime to) => !startDate.isAfter(to) && !from.isAfter(endDate);

  factory SeatAssignment.fromJson(Map<String, dynamic> json) {
    return SeatAssignment(
      id: json['id'] as String,
      memberId: json['member_id'] as String,
      memberName: (json['member'] as Map?)?['full_name'] as String? ?? '',
      memberMobile: (json['member'] as Map?)?['mobile'] as String?,
      shiftId: json['shift_id'] as String,
      seatId: json['seat_id'] as String?,
      startDate: XHelperFunctions.parseDbDate(json['start_date'])!,
      endDate: XHelperFunctions.parseDbDate(json['end_date'])!,
    );
  }
}
