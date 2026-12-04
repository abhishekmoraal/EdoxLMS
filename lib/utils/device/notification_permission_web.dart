import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'notification_permission.dart';

XNotificationPermission createNotificationPermission() => _BrowserNotificationPermission();

/// -- The browser's Notification permission ("default", "granted" or "denied").
class _BrowserNotificationPermission implements XNotificationPermission {
  bool get _supported => globalContext.has('Notification');

  static XNotificationStatus _map(String value) => switch (value) {
    'granted' => XNotificationStatus.granted,
    'denied' => XNotificationStatus.blocked,
    _ => XNotificationStatus.notAsked,
  };

  @override
  Future<XNotificationStatus> status() async =>
      _supported ? _map(web.Notification.permission) : XNotificationStatus.unsupported;

  @override
  Future<XNotificationStatus> request() async {
    if (!_supported) return XNotificationStatus.unsupported;
    final result = await web.Notification.requestPermission().toDart;
    return _map(result.toDart);
  }

  /// Browsers have no page to open: the user allows notifications from the lock icon next to the address.
  @override
  Future<bool> openSettings() async => false;
}
