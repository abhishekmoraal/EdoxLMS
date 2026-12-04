import 'dart:convert';

import '../../../utils/device/notification_permission.dart';

/// -- Our "Allow notifications?" dialog on this device (kept in local storage, so per device / browser).
class NotificationPromptState {
  const NotificationPromptState({this.timesAsked = 0, this.lastAskedAt, this.allowed = false});

  /// "Not now" is asked again after this wait, at most [maxAsks] times in all.
  static const waitBetweenAsks = Duration(days: 3);
  static const maxAsks = 3;
  static const storageKey = 'notification_prompt';

  final int timesAsked;
  final DateTime? lastAskedAt;

  /// The user tapped Allow (the system popup was shown). Our dialog is never shown again; if the system refused,
  /// Settings > Notifications shows Off.
  final bool allowed;

  /// Whether to show the dialog now, given the system [status].
  bool shouldAsk(XNotificationStatus status, DateTime now) {
    if (status != XNotificationStatus.notAsked) return false; // already on, blocked for good, or not supported
    if (allowed || timesAsked >= maxAsks) return false;
    final last = lastAskedAt;
    return last == null || now.difference(last) >= waitBetweenAsks;
  }

  NotificationPromptState asked(DateTime now, {required bool allowed}) =>
      NotificationPromptState(timesAsked: timesAsked + 1, lastAskedAt: now, allowed: this.allowed || allowed);

  String encode() => jsonEncode({
    'times_asked': timesAsked,
    'last_asked_at': lastAskedAt?.toUtc().toIso8601String(),
    'allowed': allowed,
  });

  factory NotificationPromptState.decode(String? value) {
    if (value == null || value.isEmpty) return const NotificationPromptState();
    try {
      final json = (jsonDecode(value) as Map).cast<String, dynamic>();
      return NotificationPromptState(
        timesAsked: (json['times_asked'] as num?)?.toInt() ?? 0,
        lastAskedAt: json['last_asked_at'] == null
            ? null
            : DateTime.tryParse(json['last_asked_at'] as String)?.toLocal(),
        allowed: json['allowed'] == true,
      );
    } catch (_) {
      return const NotificationPromptState();
    }
  }
}

/// -- A push message's data, and the screen a tap opens (same rule as `routeFor` in the send_push Edge Function).
class XPushMessage {
  const XPushMessage({this.title, this.body, this.kind, this.notificationId, this.route});

  final String? title, body, kind, notificationId, route;

  factory XPushMessage.fromData(Map<String, dynamic> data, {String? title, String? body}) => XPushMessage(
    title: title,
    body: body,
    kind: data['kind'] as String?,
    notificationId: data['notification_id'] as String?,
    route: data['route'] as String?,
  );

  /// The route sent by the server when it is one of ours, otherwise by kind: the daily summary opens Home, the
  /// rest the notification list.
  String get target {
    const allowed = {'/home', '/notifications'};
    if (route != null && allowed.contains(route)) return route!;
    return kind == 'daily_summary' ? '/home' : '/notifications';
  }

  Map<String, String> toPayload() => {'kind': ?kind, 'notification_id': ?notificationId, 'route': ?route};
}
