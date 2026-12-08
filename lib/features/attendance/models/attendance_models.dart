import 'package:flutter/widgets.dart';
import 'package:iconsax/iconsax.dart';

import '../../../utils/helpers/helper_function.dart';

/// -- The ways attendance can be marked. New ways (e.g. a face scanner) are added here and get their own tab on the
/// Attendance screen.
enum AttendanceType {
  manual('manual', 'Today', Iconsax.user_tick),
  qr('qr', 'QR code', Iconsax.scan_barcode),
  biometric('biometric', 'Biometric', Iconsax.finger_scan);

  const AttendanceType(this.value, this.label, this.icon);
  final String value, label;
  final IconData icon;

  static AttendanceType fromValue(String? value) =>
      AttendanceType.values.firstWhere((t) => t.value == value, orElse: () => AttendanceType.manual);
}

/// -- One visit of a member on one day (India date): check-in, and check-out when it was marked.
class AttendanceRecord {
  const AttendanceRecord({
    required this.id,
    required this.memberId,
    required this.day,
    required this.checkInAt,
    this.checkOutAt,
    this.source = AttendanceType.manual,
    this.distanceM,
  });

  final String id, memberId;
  final DateTime day, checkInAt;
  final DateTime? checkOutAt;
  final AttendanceType source;
  final double? distanceM;

  bool get isInside => checkOutAt == null;

  /// Time spent, when the check-out was recorded.
  Duration? get duration => checkOutAt?.difference(checkInAt);

  factory AttendanceRecord.fromJson(Map<String, dynamic> json) => AttendanceRecord(
    id: json['id'] as String,
    memberId: json['member_id'] as String,
    day: XHelperFunctions.parseDbDate(json['day'])!,
    checkInAt: DateTime.parse(json['check_in_at'] as String),
    checkOutAt: json['check_out_at'] == null ? null : DateTime.parse(json['check_out_at'] as String),
    source: AttendanceType.fromValue(json['source'] as String?),
    distanceM: (json['distance_m'] as num?)?.toDouble(),
  );

  /// "2 h 15 min", "45 min".
  static String formatDuration(Duration d) {
    final hours = d.inHours, minutes = d.inMinutes % 60;
    if (hours == 0) return '$minutes min';
    return minutes == 0 ? '$hours h' : '$hours h $minutes min';
  }

  /// "9:05 AM" in India time.
  static String time(DateTime t) => XHelperFunctions.formatInIndia(t, 'h:mm a');
}

/// -- All visits of one member on one day.
class AttendanceDay {
  const AttendanceDay(this.day, this.visits);

  final DateTime day;
  final List<AttendanceRecord> visits;

  /// Total time of the visits whose check-out was recorded.
  Duration get total => visits.fold(Duration.zero, (sum, v) => sum + (v.duration ?? Duration.zero));

  bool get outMissing => visits.any((v) => v.checkOutAt == null);

  /// Groups records by day (records may come in any order).
  static Map<DateTime, AttendanceDay> group(List<AttendanceRecord> records) {
    final map = <DateTime, List<AttendanceRecord>>{};
    for (final r in records) {
      map.putIfAbsent(DateTime(r.day.year, r.day.month, r.day.day), () => []).add(r);
    }
    return {
      for (final e in map.entries)
        e.key: AttendanceDay(e.key, e.value..sort((a, b) => a.checkInAt.compareTo(b.checkInAt))),
    };
  }
}

/// -- The library's attendance QR (signed by the server; the old one stops working when it is regenerated).
class AttendanceQr {
  const AttendanceQr({required this.inCode, required this.outCode, required this.version, required this.createdAt});

  /// Scanned when arriving (check in): place it at the entrance.
  final String inCode;

  /// Scanned when leaving (check out): place it at the exit.
  final String outCode;
  final int version;
  final DateTime createdAt;

  factory AttendanceQr.fromJson(Map<String, dynamic> json) => AttendanceQr(
    inCode: (json['in_code'] ?? json['code']) as String,
    outCode: (json['out_code'] ?? '') as String,
    version: (json['version'] as num?)?.toInt() ?? 1,
    createdAt: DateTime.parse(json['created_at'] as String),
  );
}

/// -- The phone a member uses for QR attendance (one per member; the library can reset it).
class AttendanceDevice {
  const AttendanceDevice({required this.deviceId, required this.boundAt, this.model});

  final String deviceId;
  final DateTime boundAt;
  final String? model;

  factory AttendanceDevice.fromJson(Map<String, dynamic> json) {
    final info = (json['device_info'] as Map?)?.cast<String, dynamic>() ?? const {};
    final model = [info['brand'], info['model']].whereType<String>().join(' ').trim();
    return AttendanceDevice(
      deviceId: json['device_id'] as String,
      boundAt: DateTime.parse(json['bound_at'] as String),
      model: model.isEmpty ? (info['platform'] as String?) : model,
    );
  }
}
