import '../../../utils/constants/enums.dart';

/// -- A team member (staff) of a library (Settings > Team members). They sign in with [email] (Google or email +
/// password); [phone] is only for contact.
class StaffMemberModel {
  const StaffMemberModel({
    required this.id,
    required this.phone,
    required this.name,
    required this.permissions,
    this.email,
    this.linkedAt,
  });

  final String id, phone, name;

  /// The login email (lowercase). Null for staff added before email login (the owner must add it).
  final String? email;

  /// When the staff member first signed in with [email] (null = not signed in yet).
  final DateTime? linkedAt;
  final Set<StaffPermission> permissions;

  /// The 10-digit mobile number (stored with the 91 country code).
  String get mobile => phone.length > 10 ? phone.substring(phone.length - 10) : phone;

  bool get hasSignedIn => linkedAt != null;

  factory StaffMemberModel.fromJson(Map<String, dynamic> json) {
    return StaffMemberModel(
      id: json['id'] as String,
      phone: json['phone'] as String? ?? '',
      name: json['name'] as String,
      email: json['email'] as String?,
      linkedAt: json['linked_at'] == null ? null : DateTime.parse(json['linked_at'] as String),
      permissions: {
        for (final permission in StaffPermission.values)
          if (json[permission.column] == true) permission,
      },
    );
  }

  /// Columns for insert / update. The email is stored lowercase and trimmed (the database does it too).
  static Map<String, dynamic> toColumns(String name, String email, String mobile, Set<StaffPermission> permissions) {
    return {
      'name': name.trim(),
      'email': email.trim().toLowerCase(),
      'phone': '91${mobile.trim()}',
      for (final permission in StaffPermission.values) permission.column: permissions.contains(permission),
    };
  }
}
