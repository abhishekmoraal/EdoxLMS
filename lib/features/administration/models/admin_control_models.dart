import '../../../utils/helpers/helper_function.dart';
import '../../authentication/models/user_roles.dart';
import 'admin_models.dart';

/// -- Groups of libraries, used by the library list filter and when messaging owners.
enum LibraryGroup {
  all('All'),
  trial('On trial'),
  paid('Paid'),
  endingSoon('Ending in 7 days'),
  trialEnding('Trials ending in 7 days'),
  expired('Expired'),
  suspended('Suspended');

  const LibraryGroup(this.label);

  final String label;

  bool matches(AdminLibraryModel l) => switch (this) {
    LibraryGroup.all => true,
    LibraryGroup.trial => l.statusLabel == 'On trial',
    LibraryGroup.paid => l.statusLabel == 'Paid',
    LibraryGroup.endingSoon => l.isExpiringSoon,
    LibraryGroup.trialEnding => l.isExpiringSoon && l.isTrial,
    LibraryGroup.expired => l.statusLabel == 'Expired' || l.statusLabel == 'Grace period',
    LibraryGroup.suspended => l.isSuspended,
  };

  List<AdminLibraryModel> filter(List<AdminLibraryModel> libraries) => libraries.where(matches).toList();

  static LibraryGroup fromName(String? name) => values.where((g) => g.name == name).firstOrNull ?? LibraryGroup.all;
}

/// -- One action done by a platform admin (written by the database, never by the app).
class AdminAuditEntry {
  const AdminAuditEntry({
    required this.id,
    this.adminName,
    required this.action,
    this.libraryId,
    this.libraryName,
    this.details = const {},
    this.before,
    this.after,
    required this.createdAt,
  });

  final String id, action;
  final String? adminName, libraryId, libraryName;
  final Map<String, dynamic> details;

  /// Values before and after the change (settings, plans, seats, permissions ...).
  final Map<String, dynamic>? before, after;

  /// "device_limit: 3 → 2" lines for every value that changed.
  List<String> get changes {
    if (before == null && after == null) return const [];
    final keys = {
      ...?before?.keys,
      ...?after?.keys,
    }.where((k) => !const {'id', 'updated_at', 'created_at'}.contains(k));
    return [
      for (final k in keys)
        if ('${before?[k]}' != '${after?[k]}') '$k: ${before?[k] ?? '-'} → ${after?[k] ?? '-'}',
    ];
  }

  final DateTime createdAt;

  factory AdminAuditEntry.fromJson(Map<String, dynamic> json) {
    return AdminAuditEntry(
      id: json['id'] as String,
      adminName: json['admin_name'] as String?,
      action: json['action'] as String,
      libraryId: json['library_id'] as String?,
      libraryName: (json['library'] as Map?)?['name'] as String?,
      details: ((json['details'] as Map?) ?? const {}).cast<String, dynamic>(),
      before: (json['before'] as Map?)?.cast<String, dynamic>(),
      after: (json['after'] as Map?)?.cast<String, dynamic>(),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  static const _titles = {
    'library_suspended': 'Suspended the library',
    'library_reactivated': 'Reactivated the library',
    'plan_changed': 'Changed plan and seat limit',
    'library_edited': 'Edited library details',
    'owners_messaged': 'Messaged owners',
    'subscription_extended': 'Extended the subscription',
    'admin_added': 'Added an admin',
    'admin_removed': 'Removed an admin',
    'announcement_sent': 'Sent an announcement',
    'plan_created': 'Created a plan',
    'plan_edited': 'Edited a plan',
    'plan_deleted': 'Deleted a plan',
    'setting_changed': 'Changed a setting',
    'extra_seats_added': 'Added extra seats',
    'offline_payment_recorded': 'Recorded an offline payment',
    'plan_change_cancelled': 'Cancelled a plan change',
    'library_deleted': 'Deleted a library permanently',
    'subscription_reduced': 'Reduced the plan',
    'offer_created': 'Created a plan offer',
    'offer_edited': 'Edited a plan offer',
    'offer_removed': 'Removed a plan offer',
    'drive_connected': 'Connected Google Drive for backups',
    'drive_disconnected': 'Disconnected Google Drive',
    'admin_permissions_changed': 'Changed admin permissions',
  };

  String get title => _titles[action] ?? action.replaceAll('_', ' ');

  AuditCategory get category => AuditCategory.of(action);

  /// One line about what changed.
  String get summary {
    final d = details;
    String? text(String key) => (d[key] as Object?)?.toString();
    switch (action) {
      case 'library_suspended':
        return 'Reason: ${text('reason') ?? '-'}';
      case 'library_reactivated':
        return d['was'] == null ? 'Access restored' : 'Was suspended: ${text('was')}';
      case 'plan_changed':
        if (d.containsKey('extra_seats')) return '${text('plan') ?? 'Plan kept'} · ${d['extra_seats']} extra seats';
        final limit = d['seat_limit'] == null ? 'no limit' : '${d['seat_limit']} seats';
        return '${text('plan') ?? 'Plan kept'} · $limit';
      case 'extra_seats_added':
        return '+${d['seats']} seat${d['seats'] == 1 ? '' : 's'}${(text('note') ?? '').isEmpty ? '' : ' · ${text('note')}'}';
      case 'offline_payment_recorded':
        final amount = (d['amount'] as num?)?.toDouble();
        return [
          text('plan'),
          if (amount != null) XHelperFunctions.formatRupees(amount),
          text('note'),
        ].whereType<String>().where((t) => t.isNotEmpty).join(' · ');
      case 'admin_permissions_changed':
        // Admins sign in with a mobile number; entries from before mobile login have only an email.
        final phone = text('phone');
        return phone != null ? XHelperFunctions.formatPhone(phone) : text('email') ?? '';
      case 'library_edited':
        final parts = <String>[
          if (d['name'] is List) 'Name: ${(d['name'] as List).join(' → ')}',
          if (d['address'] is List) 'Address changed',
          if (d['note'] != null) 'Note: ${text('note')}',
        ];
        return parts.isEmpty ? 'Note cleared' : parts.join(' · ');
      case 'owners_messaged':
      case 'announcement_sent':
        final owners = (d['owners'] as num?)?.toInt() ?? 0;
        return '"${text('title') ?? ''}" to $owners owner${owners == 1 ? '' : 's'}';
      case 'subscription_extended':
      case 'subscription_reduced':
        final until = d['until'] == null ? null : DateTime.tryParse(text('until')!);
        return [
          text('duration'),
          if (until != null) 'until ${XHelperFunctions.getFormattedDate(until, format: 'dd-MM-yyyy')}',
          if ((text('note') ?? '').isNotEmpty) text('note'),
        ].whereType<String>().join(' · ');
      case 'admin_added':
      case 'admin_removed':
        final phone = text('phone');
        return [
          if (phone != null) XHelperFunctions.formatPhone(phone) else if (text('email') != null) text('email')!,
          if ((text('name') ?? '').isNotEmpty) text('name'),
        ].whereType<String>().join(' · ');
      case 'library_deleted':
        return [
          text('library_name'),
          if (d['members'] != null) '${d['members']} members',
          text('owner_email'),
        ].whereType<String>().join(' · ');
      case 'drive_connected':
        return text('email') ?? '';
      case 'offer_created':
      case 'offer_edited':
      case 'offer_removed':
        return [text('plan'), text('label')].whereType<String>().where((t) => t.isNotEmpty).join(' · ');
      case 'plan_created':
      case 'plan_edited':
      case 'plan_deleted':
        return text('plan') ?? '';
      case 'setting_changed':
        final key = text('setting') ?? '';
        final value = after?[key] ?? text('value') ?? '';
        return '$key: ${before?[key] ?? '-'} → $value';
    }
    return '';
  }

  bool matchesSearch(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [title, summary, libraryName ?? '', adminName ?? ''].any((t) => t.toLowerCase().contains(q));
  }
}

/// -- Filter groups on the audit log.
enum AuditCategory {
  all('All'),
  libraries('Libraries'),
  subscriptions('Subscriptions'),
  messages('Messages'),
  plans('Plans'),
  team('Team'),
  settings('Settings');

  const AuditCategory(this.label);

  final String label;

  static AuditCategory of(String action) {
    if (action.startsWith('library_') || action == 'plan_changed') return AuditCategory.libraries;
    if (action.startsWith('subscription_') ||
        action == 'extra_seats_added' ||
        action == 'offline_payment_recorded' ||
        action == 'plan_change_cancelled') {
      return AuditCategory.subscriptions;
    }
    if (action == 'owners_messaged' || action == 'announcement_sent') return AuditCategory.messages;
    if (action.startsWith('plan_') || action.startsWith('offer_')) return AuditCategory.plans;
    if (action.startsWith('admin_')) return AuditCategory.team;
    if (action.startsWith('setting_') || action.startsWith('drive_')) return AuditCategory.settings;
    return AuditCategory.all;
  }
}

/// -- A platform admin (a mobile number allowed into the Administration app).
class AdminTeamMember {
  const AdminTeamMember({
    required this.id,
    this.mobile,
    this.email,
    this.name,
    required this.createdAt,
    required this.isMe,
    this.permissions = const AdminPermissions(),
  });

  final String id;

  /// The 10-digit mobile number that signs in to Administration (null for an old email admin who has not moved
  /// to mobile login yet).
  final String? mobile;

  /// The email of an admin added before mobile login.
  final String? email;

  /// "+91 98765 43210" (or the old email).
  String get login => mobile != null ? XHelperFunctions.formatPhone(mobile!) : email ?? '';
  final String? name;
  final DateTime createdAt;
  final bool isMe;
  final AdminPermissions permissions;

  factory AdminTeamMember.fromJson(Map<String, dynamic> json) {
    return AdminTeamMember(
      id: json['id'] as String,
      mobile: json['mobile'] as String?,
      email: json['email'] as String?,
      name: json['name'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      isMe: json['is_me'] as bool? ?? false,
      permissions: AdminPermissions.fromJson((json['permissions'] as Map?)?.cast<String, dynamic>()),
    );
  }
}

/// -- Platform revenue and library counts (public.admin_revenue_report).
class RevenueReport {
  const RevenueReport({
    required this.libraries,
    required this.paidActive,
    required this.trialActive,
    required this.expired,
    required this.suspended,
    required this.everPaid,
    required this.months,
    required this.byPlan,
    required this.payments,
    required this.expiring,
  });

  final int libraries, paidActive, trialActive, expired, suspended, everPaid;
  final List<RevenueMonth> months;
  final List<RevenuePlan> byPlan;
  final List<RevenuePayment> payments;
  final List<ExpiringLibrary> expiring;

  double get total => months.fold(0, (sum, m) => sum + m.amount);
  int get paymentCount => months.fold(0, (sum, m) => sum + m.payments);
  double get thisMonth => months.isEmpty ? 0 : months.last.amount;
  double get lastMonth => months.length < 2 ? 0 : months[months.length - 2].amount;

  /// Share of libraries that ever paid (trial → paid conversion), 0..100.
  double get conversion => libraries == 0 ? 0 : everPaid * 100 / libraries;

  /// "+12%", "−5%", "New" or null (this month against last month).
  String? get monthChange {
    if (lastMonth == 0) return thisMonth > 0 ? 'New' : null;
    final pct = ((thisMonth - lastMonth) * 100 / lastMonth).round();
    return pct >= 0 ? '+$pct%' : '−${pct.abs()}%';
  }

  /// Payments made in [month] ("YYYY-MM", India time).
  List<RevenuePayment> paymentsIn(String month) => payments.where((p) => p.month == month).toList();

  List<RevenuePayment> paymentsOf(String plan) => payments.where((p) => (p.plan ?? 'Plan') == plan).toList();

  factory RevenueReport.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> list(String key) => ((json[key] as List?) ?? const []).cast<Map<String, dynamic>>();
    int count(String key) => (json[key] as num?)?.toInt() ?? 0;
    return RevenueReport(
      libraries: count('libraries'),
      paidActive: count('paid_active'),
      trialActive: count('trial_active'),
      expired: count('expired'),
      suspended: count('suspended'),
      everPaid: count('ever_paid'),
      months: list('months').map(RevenueMonth.fromJson).toList(),
      byPlan: list('by_plan').map(RevenuePlan.fromJson).toList(),
      payments: list('payments').map(RevenuePayment.fromJson).toList(),
      expiring: list('expiring').map(ExpiringLibrary.fromJson).toList(),
    );
  }
}

class RevenueMonth {
  const RevenueMonth({required this.month, required this.amount, required this.payments});

  /// "YYYY-MM"
  final String month;
  final double amount;
  final int payments;

  /// "Nov" (and "Nov 26" when [withYear]).
  String label({bool withYear = false}) {
    final date = DateTime.parse('$month-01');
    return XHelperFunctions.getFormattedDate(date, format: withYear ? 'MMM yyyy' : 'MMM');
  }

  factory RevenueMonth.fromJson(Map<String, dynamic> json) => RevenueMonth(
    month: json['month'] as String,
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    payments: (json['payments'] as num?)?.toInt() ?? 0,
  );
}

class RevenuePlan {
  const RevenuePlan({required this.plan, required this.amount, required this.payments});

  final String plan;
  final double amount;
  final int payments;

  factory RevenuePlan.fromJson(Map<String, dynamic> json) => RevenuePlan(
    plan: json['plan'] as String? ?? 'Plan',
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    payments: (json['payments'] as num?)?.toInt() ?? 0,
  );
}

class RevenuePayment {
  const RevenuePayment({
    required this.libraryId,
    required this.libraryName,
    this.plan,
    this.months,
    required this.amount,
    required this.paidAt,
  });

  final String libraryId, libraryName;
  final String? plan;
  final int? months;
  final double amount;
  final DateTime paidAt;

  /// "YYYY-MM" of the payment in India time.
  String get month => XHelperFunctions.formatInIndia(paidAt, 'yyyy-MM');

  factory RevenuePayment.fromJson(Map<String, dynamic> json) => RevenuePayment(
    libraryId: json['library_id'] as String,
    libraryName: json['library_name'] as String? ?? 'Library',
    plan: json['plan'] as String?,
    months: (json['months'] as num?)?.toInt(),
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    paidAt: DateTime.parse(json['paid_at'] as String),
  );
}

class ExpiringLibrary {
  const ExpiringLibrary({
    required this.id,
    required this.name,
    required this.isTrial,
    required this.accessUntil,
    this.ownerPhone,
  });

  final String id, name;
  final bool isTrial;
  final DateTime accessUntil;
  final String? ownerPhone;

  factory ExpiringLibrary.fromJson(Map<String, dynamic> json) => ExpiringLibrary(
    id: json['id'] as String,
    name: json['name'] as String,
    isTrial: json['is_trial'] as bool? ?? false,
    accessUntil: DateTime.parse(json['access_until'] as String),
    ownerPhone: json['owner_phone'] as String?,
  );
}

/// -- Google Drive connection for the nightly backup.
class BackupStatus {
  const BackupStatus({this.driveConnected = false, this.driveEmail, this.connectedAt});

  final bool driveConnected;
  final String? driveEmail;
  final DateTime? connectedAt;

  factory BackupStatus.fromJson(Map<String, dynamic> json) => BackupStatus(
    driveConnected: json['drive_connected'] == true,
    driveEmail: json['drive_email'] as String?,
    connectedAt: json['drive_connected_at'] == null ? null : DateTime.parse(json['drive_connected_at'] as String),
  );
}

/// -- One backup run (manual download or nightly to Google Drive).
class BackupEntry {
  const BackupEntry({
    required this.id,
    required this.kind,
    required this.status,
    required this.createdAt,
    this.sizeBytes,
    this.rows,
    this.files,
    this.error,
  });

  final String id, kind, status;
  final DateTime createdAt;
  final int? sizeBytes, rows, files;
  final String? error;

  bool get isNightly => kind == 'nightly';

  /// Done, Failed, Skipped or Running.
  String get statusLabel => switch (status) {
    'done' => 'Done',
    'failed' => 'Failed',
    'skipped' => 'Skipped',
    _ => 'Running',
  };

  /// "2.4 MB", "820 KB".
  static String formatSize(int? bytes) {
    if (bytes == null) return '-';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory BackupEntry.fromJson(Map<String, dynamic> json) => BackupEntry(
    id: json['id'] as String,
    kind: json['kind'] as String,
    status: json['status'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
    sizeBytes: (json['size_bytes'] as num?)?.toInt(),
    rows: (json['rows'] as num?)?.toInt(),
    files: (json['files'] as num?)?.toInt(),
    error: json['error'] as String?,
  );
}
