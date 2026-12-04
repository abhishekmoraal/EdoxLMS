import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'notification_permission.dart';

XNotificationPermission createNotificationPermission() => _MobileNotificationPermission();

/// -- Android and iOS, through permission_handler (POST_NOTIFICATIONS on Android 13+).
class _MobileNotificationPermission implements XNotificationPermission {
  bool get _supported => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  static XNotificationStatus _map(PermissionStatus status) {
    if (status.isGranted || status.isLimited || status.isProvisional) return XNotificationStatus.granted;
    if (status.isPermanentlyDenied || status.isRestricted) return XNotificationStatus.blocked;
    return XNotificationStatus.notAsked;
  }

  @override
  Future<XNotificationStatus> status() async =>
      _supported ? _map(await Permission.notification.status) : XNotificationStatus.unsupported;

  @override
  Future<XNotificationStatus> request() async =>
      _supported ? _map(await Permission.notification.request()) : XNotificationStatus.unsupported;

  @override
  Future<bool> openSettings() => _supported ? openAppSettings() : Future.value(false);
}
