/// -- A library in the role list (owned, or where the account's email is staff).
class RoleLibrary {
  const RoleLibrary({required this.id, required this.name, this.suspended = false});

  final String id, name;
  final bool suspended;

  factory RoleLibrary.fromJson(Map<String, dynamic> json) => RoleLibrary(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Library',
    suspended: json['suspended'] == true,
  );
}

/// -- Permissions of an Administration team member.
class AdminPermissions {
  const AdminPermissions({
    this.plans = false,
    this.libraries = false,
    this.payments = false,
    this.settings = false,
    this.announcements = false,
    this.team = false,
  });

  final bool plans, libraries, payments, settings, announcements, team;

  static const all = AdminPermissions(
    plans: true,
    libraries: true,
    payments: true,
    settings: true,
    announcements: true,
    team: true,
  );

  /// Names and labels in the order the Team screen shows them.
  static const labels = {
    'plans': 'Plans',
    'libraries': 'Libraries',
    'payments': 'Payments',
    'settings': 'Settings',
    'announcements': 'Announcements',
    'team': 'Team',
  };

  bool operator [](String key) => toJson()[key] ?? false;

  AdminPermissions copyWith(String key, bool value) => AdminPermissions.fromJson({...toJson(), key: value});

  Map<String, bool> toJson() => {
    'plans': plans,
    'libraries': libraries,
    'payments': payments,
    'settings': settings,
    'announcements': announcements,
    'team': team,
  };

  factory AdminPermissions.fromJson(Map<String, dynamic>? json) => AdminPermissions(
    plans: json?['plans'] == true,
    libraries: json?['libraries'] == true,
    payments: json?['payments'] == true,
    settings: json?['settings'] == true,
    announcements: json?['announcements'] == true,
    team: json?['team'] == true,
  );
}

/// -- What the signed-in Google account can open (public.get_my_roles).
class UserRoles {
  const UserRoles({
    this.isAdmin = false,
    this.permissions = const AdminPermissions(),
    this.owned = const [],
    this.staff = const [],
    this.needsMobile = false,
    this.needsPhoneLogin = false,
    this.email,
    this.mobile,
  });

  final bool isAdmin;

  /// A new account has not added its mobile number yet ("Create your ID").
  final bool needsMobile;

  /// An old email / Google account that has not moved to phone login yet: it adds a mobile number and a password
  /// first ("Move to mobile login").
  final bool needsPhoneLogin;

  /// The email of an old email / Google account (null for phone accounts).
  final String? email;

  /// The 10-digit mobile number the account signs in with (or the profile's mobile for old accounts).
  final String? mobile;
  final AdminPermissions permissions;
  final List<RoleLibrary> owned, staff;

  static const none = UserRoles();

  /// Every role, in the order of the role picker: Administration, owned libraries, staff libraries.
  List<AppRole> get all => [
    if (isAdmin) const AppRole.administration(),
    for (final l in owned) AppRole.library(l.id, l.name, owner: true, suspended: l.suspended),
    for (final l in staff) AppRole.library(l.id, l.name, owner: false, suspended: l.suspended),
  ];

  bool get isEmpty => all.isEmpty;

  /// The Guest mode roles (the demo library).
  bool get isDemo => owned.any((l) => l.id.startsWith('demo-'));

  AppRole? find(String? key) => key == null ? null : all.where((r) => r.key == key).firstOrNull;

  factory UserRoles.fromJson(Map<String, dynamic> json) {
    List<RoleLibrary> list(String key) =>
        ((json[key] as List?) ?? const []).cast<Map<String, dynamic>>().map(RoleLibrary.fromJson).toList();
    return UserRoles(
      isAdmin: json['is_admin'] == true,
      permissions: AdminPermissions.fromJson((json['permissions'] as Map?)?.cast<String, dynamic>()),
      owned: list('owned'),
      staff: list('staff'),
      needsMobile: json['needs_mobile'] == true,
      needsPhoneLogin: json['needs_phone_login'] == true,
      email: json['email'] as String?,
      mobile: json['mobile'] as String?,
    );
  }
}

/// -- One role: Administration, or a library as its owner ("Admin") or as staff.
class AppRole {
  const AppRole.administration() : libraryId = null, libraryName = null, isOwner = false, suspended = false;

  const AppRole.library(String id, String name, {required bool owner, this.suspended = false})
    : libraryId = id,
      libraryName = name,
      isOwner = owner;

  static const administrationKey = 'administration';

  final String? libraryId, libraryName;
  final bool isOwner, suspended;

  bool get isAdministration => libraryId == null;

  /// Saved on the device to open the same role next time.
  String get key => isAdministration ? administrationKey : 'library:$libraryId';

  /// "Enter into Administration", "Shiv Library – Admin", "You are staff of Shiv Library".
  String get label => isAdministration
      ? 'Enter into Administration'
      : isOwner
      ? '$libraryName – Admin'
      : 'You are staff of $libraryName';

  /// The library id in a saved key (`library:<id>`), or null for Administration.
  static String? libraryIdOf(String? key) =>
      key != null && key.startsWith('library:') ? key.substring('library:'.length) : null;
}
