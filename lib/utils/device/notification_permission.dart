import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'notification_permission_io.dart' if (dart.library.js_interop) 'notification_permission_web.dart' as platform;

/// -- Whether this device may show notifications.
enum XNotificationStatus {
  /// Allowed.
  granted,

  /// Not allowed yet, and the system popup can still be shown.
  notAsked,

  /// Refused for good (iOS after one "Don't Allow", Android after two, or blocked in the browser): only the phone's
  /// or browser's settings can turn it on.
  blocked,

  /// This platform has no notification permission (e.g. an old browser).
  unsupported;

  bool get isOn => this == granted;
}

/// -- The system notification permission: Android 13+ (POST_NOTIFICATIONS), iOS (alert, badge, sound) and the
/// browser. Android 12 and below need no prompt and always report [XNotificationStatus.granted].
abstract class XNotificationPermission {
  Future<XNotificationStatus> status();

  /// Shows the system popup. On the web this must run from a tap (browsers block it otherwise).
  Future<XNotificationStatus> request();

  /// Opens the phone's settings for this app. False when there is no such page (the web).
  Future<bool> openSettings();
}

final notificationPermissionProvider = Provider<XNotificationPermission>(
  (ref) => platform.createNotificationPermission(),
);
