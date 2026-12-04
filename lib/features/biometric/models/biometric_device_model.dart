import '../../../utils/helpers/helper_function.dart';

/// -- Supported machines: eSSL and ZKTeco with the ADMS ("Cloud server") setting.
const biometricBrands = ['eSSL', 'ZKTeco'];

/// -- Whether the machine is talking to EDOX.
enum BiometricStatus {
  online('Online'),
  offline('Offline'),
  notConnected('Not connected yet');

  const BiometricStatus(this.label);
  final String label;

  static BiometricStatus fromValue(String? value) => switch (value) {
    'online' || 'connected' => BiometricStatus.online,
    'offline' => BiometricStatus.offline,
    _ => BiometricStatus.notConnected,
  };
}

/// -- A library's biometric machine (owner and Administration).
class BiometricDeviceModel {
  const BiometricDeviceModel({
    required this.libraryId,
    this.enabled = false,
    this.brand,
    this.model,
    this.serialNumber,
    this.location,
    this.notes,
    this.blockOnExpiry = true,
    this.graceDays = 0,
    this.recordAttendance = true,
    this.status = BiometricStatus.notConnected,
    this.lastSeenAt,
    this.firmware,
    this.lastError,
    this.pendingChanges = 0,
    this.failedChanges = 0,
    this.linkedMembers = 0,
    this.membersOnMachine = 0,
    this.fingerprintsSaved = 0,
    this.punchesToday = 0,
    this.unknownIds = const [],
    this.nextFreeId = 1,
    this.serverAddress,
    this.serverPort,
    this.updatedAt,
  });

  final String libraryId;
  final bool enabled;
  final String? brand, model, serialNumber, location, notes;

  /// Take members off the machine when their plan ends (after [graceDays]).
  final bool blockOnExpiry;
  final int graceDays;

  /// Punches become check-ins / check-outs.
  final bool recordAttendance;

  final BiometricStatus status;
  final DateTime? lastSeenAt;
  final String? firmware, lastError;
  final int pendingChanges, failedChanges, linkedMembers, membersOnMachine, fingerprintsSaved, punchesToday;

  /// Machine IDs that punched in the last 7 days but belong to no member.
  final List<String> unknownIds;
  final int nextFreeId;

  /// What the owner types on the machine (set by Administration).
  final String? serverAddress, serverPort;
  final DateTime? updatedAt;

  String get statusLabel => status.label;

  /// "Last contact 5 minutes ago" / "Never connected".
  String get lastContactLabel {
    final at = lastSeenAt;
    if (at == null) return 'The machine has not called EDOX yet';
    final ago = DateTime.now().difference(at);
    final text = ago.inMinutes < 1
        ? 'just now'
        : ago.inMinutes < 60
        ? '${ago.inMinutes} min ago'
        : ago.inHours < 24
        ? '${ago.inHours} h ago'
        : 'on ${XHelperFunctions.formatDateTime(at)}';
    return 'Last contact $text';
  }

  factory BiometricDeviceModel.fromJson(Map<String, dynamic> json) => BiometricDeviceModel(
    libraryId: json['library_id'] as String,
    enabled: json['enabled'] as bool? ?? false,
    brand: json['brand'] as String?,
    model: json['model'] as String?,
    serialNumber: json['serial_number'] as String?,
    location: json['location'] as String?,
    notes: json['notes'] as String?,
    blockOnExpiry: json['block_on_expiry'] as bool? ?? true,
    graceDays: (json['grace_days'] as num?)?.toInt() ?? 0,
    recordAttendance: json['record_attendance'] as bool? ?? true,
    status: BiometricStatus.fromValue(json['status'] as String?),
    lastSeenAt: json['last_seen_at'] == null ? null : DateTime.parse(json['last_seen_at'] as String),
    firmware: json['firmware'] as String?,
    lastError: json['last_error'] as String?,
    pendingChanges: (json['pending_changes'] as num?)?.toInt() ?? 0,
    failedChanges: (json['failed_changes'] as num?)?.toInt() ?? 0,
    linkedMembers: (json['linked_members'] as num?)?.toInt() ?? 0,
    membersOnMachine: (json['members_on_machine'] as num?)?.toInt() ?? 0,
    fingerprintsSaved: (json['fingerprints_saved'] as num?)?.toInt() ?? 0,
    punchesToday: (json['punches_today'] as num?)?.toInt() ?? 0,
    unknownIds: [for (final id in (json['unknown_ids'] as List?) ?? const []) '$id'],
    nextFreeId: (json['next_free_id'] as num?)?.toInt() ?? 1,
    serverAddress: (json['server_address'] as String?)?.trim().isEmpty ?? true
        ? null
        : json['server_address'] as String,
    serverPort: json['server_port'] as String?,
    updatedAt: json['updated_at'] == null ? null : DateTime.parse(json['updated_at'] as String),
  );
}

/// -- One row of the Administration list (every library, with or without a machine).
class AdminBiometricRow {
  const AdminBiometricRow({
    required this.libraryId,
    required this.libraryName,
    required this.enabled,
    this.brand,
    this.serialNumber,
    this.status = BiometricStatus.notConnected,
    this.updatedAt,
  });

  final String libraryId, libraryName;
  final bool enabled;
  final String? brand, serialNumber;
  final BiometricStatus status;
  final DateTime? updatedAt;

  String get statusLabel => status.label;

  factory AdminBiometricRow.fromJson(Map<String, dynamic> json) => AdminBiometricRow(
    libraryId: json['library_id'] as String,
    libraryName: json['library_name'] as String? ?? '',
    enabled: json['enabled'] as bool? ?? false,
    brand: json['brand'] as String?,
    serialNumber: json['serial_number'] as String?,
    status: BiometricStatus.fromValue(json['status'] as String?),
    updatedAt: json['updated_at'] == null ? null : DateTime.parse(json['updated_at'] as String),
  );
}

/// -- What the owner saves.
class BiometricInput {
  const BiometricInput({
    required this.enabled,
    this.brand,
    this.model,
    this.serialNumber,
    this.location,
    this.notes,
    this.blockOnExpiry = true,
    this.graceDays = 0,
    this.recordAttendance = true,
  });

  final bool enabled;
  final String? brand, model, serialNumber, location, notes;
  final bool blockOnExpiry, recordAttendance;
  final int graceDays;

  Map<String, dynamic> toParams(String libraryId) => {
    'p_library': libraryId,
    'p_enabled': enabled,
    'p_brand': brand,
    'p_model': model,
    'p_serial_number': serialNumber,
    'p_location': location,
    'p_notes': notes,
    'p_block_on_expiry': blockOnExpiry,
    'p_grace_days': graceDays,
    'p_record_attendance': recordAttendance,
  };
}

/// -- A member's link to the machine (member details).
class MemberBiometric {
  const MemberBiometric({
    this.machineEnabled = false,
    this.id,
    this.onMachine = false,
    this.accessUntil,
    this.fingerprints = 0,
    this.pending = 0,
    this.lastPunch,
  });

  final bool machineEnabled;

  /// The member's ID on the machine (the number shown there), or null when not linked.
  final String? id;
  final bool onMachine;

  /// The last day the machine lets the member in (plan end + grace days).
  final DateTime? accessUntil;
  final int fingerprints, pending;
  final DateTime? lastPunch;

  /// "On the machine until 30 Dec 2026", "Waiting for the machine", "Removed from the machine (plan ended)".
  String get stateLabel {
    if (id == null) return 'Not linked to the machine';
    if (pending > 0) return onMachine ? 'Being added to the machine…' : 'Being removed from the machine…';
    if (!onMachine) return 'Not on the machine (plan ended or in the Bin)';
    final until = accessUntil;
    return until == null ? 'On the machine' : 'On the machine until ${XHelperFunctions.getFormattedDate(until)}';
  }

  factory MemberBiometric.fromJson(Map<String, dynamic> json) => MemberBiometric(
    machineEnabled: json['machine_enabled'] as bool? ?? false,
    id: json['id'] as String?,
    onMachine: json['on_machine'] as bool? ?? false,
    accessUntil: json['access_until'] == null ? null : DateTime.parse(json['access_until'] as String),
    fingerprints: (json['fingerprints'] as num?)?.toInt() ?? 0,
    pending: (json['pending'] as num?)?.toInt() ?? 0,
    lastPunch: json['last_punch'] == null ? null : DateTime.parse(json['last_punch'] as String),
  );
}
