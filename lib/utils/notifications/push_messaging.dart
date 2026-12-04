import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/dashboard/models/notification_prompt.dart';
import 'firebase_push_messaging.dart';

/// -- Push messaging (Firebase Cloud Messaging). Behind an interface so tests can use a fake.
abstract class XPushMessaging {
  /// Starts Firebase. False when it is not configured (no firebase_options) or fails: push stays off.
  Future<bool> init();

  /// This device's FCM token, or null (web without a VAPID key, iOS without APNs yet ...).
  Future<String?> token();

  Stream<String> get onTokenRefresh;

  /// Messages that arrive while the app is open.
  Stream<XPushMessage> get onForeground;

  /// The user tapped a notification (app in the background, or one shown while it was open).
  Stream<XPushMessage> get onOpened;

  /// The notification that opened the app from closed, if any.
  Future<XPushMessage?> initialMessage();

  /// Shows a message that arrived while the app is open (Android: the edox_general channel). Returns false when
  /// the platform shows it itself or cannot (iOS shows it; the web shows an in-app banner instead).
  Future<bool> showForeground(XPushMessage message);

  Future<void> deleteToken();
}

final pushMessagingProvider = Provider<XPushMessaging>((ref) => FirebasePushMessaging());
