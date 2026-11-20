import '../../../utils/constants/enums.dart';

/// -- A staff login of a library (Settings > Team members).
class StaffMemberModel {
  const StaffMemberModel({required this.id, required this.phone, required this.name, required this.permissions});

  final String id, phone, name;
  final Set<StaffPermission> permissions;

  /// The 10-digit mobile number (stored with the 91 country code).
  String get mobile => phone.length > 10 ? phone.substring(phone.length - 10) : phone;

  factory StaffMemberModel.fromJson(Map<String, dynamic> json) {
    return StaffMemberModel(
      id: json['id'] as String,
      phone: json['phone'] as String,
      name: json['name'] as String,
      permissions: {
        for (final permission in StaffPermission.values)
          if (json[permission.column] == true) permission,
      },
    );
  }

  /// Columns for insert / update.
  static Map<String, dynamic> toColumns(String name, String mobile, Set<StaffPermission> permissions) {
    return {
      'name': name.trim(),
      'phone': '91$mobile',
      for (final permission in StaffPermission.values) permission.column: permissions.contains(permission),
    };
  }
}
