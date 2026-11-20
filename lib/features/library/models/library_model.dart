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
    this.reminderDaysBefore = 3,
    required this.role,
    this.permissions = const {},
  });

  final String id, name, address;
  final String? location, planName;
  final bool isTrial;
  final DateTime accessUntil;
  final int? seatLimit;
  final int reminderDaysBefore;
  final LibraryRole role;
  final Set<StaffPermission> permissions;

  bool get isActive => accessUntil.isAfter(DateTime.now());
  bool get isOwner => role == LibraryRole.owner;
  bool get isReadOnly => role == LibraryRole.support;

  /// Days of access left (0 on the last day, negative once expired).
  int get daysLeft => accessUntil.difference(DateTime.now()).inDays;

  /// Owner can do everything; staff only what they were given; the support view nothing.
  bool can(StaffPermission permission) => !isReadOnly && (isOwner || permissions.contains(permission));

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
      reminderDaysBefore: json['reminder_days_before'] as int? ?? 3,
      role: LibraryRole.fromValue(json['role'] as String?),
      permissions: {
        for (final permission in StaffPermission.values)
          if (perms[permission.value] == true) permission,
      },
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
      reminderDaysBefore: reminderDaysBefore ?? this.reminderDaysBefore,
      role: role ?? this.role,
      permissions: role == LibraryRole.support ? const {} : permissions,
    );
  }
}
