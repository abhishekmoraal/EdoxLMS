import '../../../utils/constants/enums.dart';

/// -- A library the signed-in user can open (as owner, staff, or Administration support view).
class LibraryModel {
  const LibraryModel({
    required this.id,
    required this.name,
    required this.address,
    this.location,
    required this.isTrial,
    required this.accessUntil,
    this.seatLimit,
    this.planName,
    this.suspendedReason,
    this.reminderDaysBefore = 3,
    required this.role,
    this.permissions = const {},
    this.latitude,
    this.longitude,
    this.attendanceRadiusM = 50,
  });

  final String id, name, address;
  final String? location, planName;

  /// Set while EDOX Administration has suspended the library (nothing can be changed).
  final String? suspendedReason;
  final bool isTrial;
  final DateTime accessUntil;
  final int? seatLimit;
  final int reminderDaysBefore;
  final LibraryRole role;
  final Set<StaffPermission> permissions;

  /// The library's GPS point (QR attendance checks the student is within [attendanceRadiusM] of it).
  final double? latitude, longitude;
  final int attendanceRadiusM;

  bool get hasGpsLocation => latitude != null && longitude != null;

  bool get isSuspended => suspendedReason != null;

  /// Has time left on the trial or plan.
  bool get hasTimeLeft => accessUntil.isAfter(DateTime.now());

  /// Can be used: time left and not suspended.
  bool get isActive => hasTimeLeft && !isSuspended;
  bool get isOwner => role == LibraryRole.owner;
  bool get isReadOnly => role == LibraryRole.support;

  /// Days of access left (0 on the last day, negative once expired).
  int get daysLeft => accessUntil.difference(DateTime.now()).inDays;

  /// Owner can do everything; staff only what they were given; the support view nothing.
  /// Nothing can be changed in the read-only support view, during the grace period, after expiry or while suspended.
  bool can(StaffPermission permission) => !isReadOnly && isActive && (isOwner || permissions.contains(permission));

  /// Whether a tab, screen or menu item for [permission] is shown at all. Staff never see what they were not given
  /// (it is hidden, not just disabled); the owner and the read-only support view see everything.
  bool canSee(StaffPermission permission) => isOwner || isReadOnly || permissions.contains(permission);

  bool get isStaff => role == LibraryRole.staff;

  /// Owner-only changes (seats, shifts, lockers, team ...): not in the read-only view, grace period or expiry.
  bool get canManage => isOwner && !isReadOnly && isActive;

  /// The plan or trial ended less than [graceDays] ago: the library opens read-only and can still pay.
  bool inGrace(int graceDays, {DateTime? now}) {
    final t = now ?? DateTime.now();
    return !isSuspended && !accessUntil.isAfter(t) && accessUntil.add(Duration(days: graceDays)).isAfter(t);
  }

  /// After the grace period only the Reactivate screen (with the plans) opens.
  bool isLocked(int graceDays, {DateTime? now}) => !isActive && !inGrace(graceDays, now: now);

  /// Last day the library can still be opened read-only.
  DateTime graceEndsAt(int graceDays) => accessUntil.add(Duration(days: graceDays));

  factory LibraryModel.fromJson(Map<String, dynamic> json) {
    final perms = (json['permissions'] as Map?) ?? const {};
    return LibraryModel(
      id: json['id'] as String,
      name: json['name'] as String,
      address: json['address'] as String? ?? '',
      location: json['location'] as String?,
      isTrial: json['is_trial'] as bool? ?? false,
      accessUntil: DateTime.parse(json['access_until'] as String),
      seatLimit: json['seat_limit'] as int?,
      planName: json['plan_name'] as String?,
      suspendedReason: json['suspended_reason'] as String? ?? (json['suspended_at'] != null ? 'Suspended' : null),
      reminderDaysBefore: json['reminder_days_before'] as int? ?? 3,
      role: LibraryRole.fromValue(json['role'] as String?),
      permissions: {
        for (final permission in StaffPermission.values)
          if (perms[permission.value] == true) permission,
      },
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      attendanceRadiusM: (json['attendance_radius_m'] as num?)?.toInt() ?? 50,
    );
  }

  LibraryModel copyWith({String? name, String? address, String? location, int? reminderDaysBefore, LibraryRole? role}) {
    return LibraryModel(
      id: id,
      name: name ?? this.name,
      address: address ?? this.address,
      location: location ?? this.location,
      isTrial: isTrial,
      accessUntil: accessUntil,
      seatLimit: seatLimit,
      planName: planName,
      suspendedReason: suspendedReason,
      reminderDaysBefore: reminderDaysBefore ?? this.reminderDaysBefore,
      role: role ?? this.role,
      permissions: role == LibraryRole.support ? const {} : permissions,
      latitude: latitude,
      longitude: longitude,
      attendanceRadiusM: attendanceRadiusM,
    );
  }
}
