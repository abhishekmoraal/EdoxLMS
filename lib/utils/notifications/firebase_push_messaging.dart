import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../features/dashboard/models/notification_prompt.dart';
import '../../firebase_options.dart';
import '../constants/api_constants.dart';
import '../logging/logger.dart';
import 'push_messaging.dart';

/// -- Firebase Cloud Messaging (free tier) plus flutter_local_notifications for messages that arrive while the app
/// is open on Android.
class FirebasePushMessaging implements XPushMessaging {
  /// The Android channel every EDOX notification uses (the server sends channel_id "edox_general"; the manifest makes
  /// it the default for notifications shown while the app is closed).
  static const channel = AndroidNotificationChannel(
    'edox_general',
    'EDOX Library',
    description: 'Fee payments, expiring plans, daily summary and announcements',
    importance: Importance.high,
  );

  final _local = FlutterLocalNotificationsPlugin();
  final _opened = StreamController<XPushMessage>.broadcast();
  Future<bool>? _ready;

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static XPushMessage _fromRemote(RemoteMessage m) =>
      XPushMessage.fromData(m.data, title: m.notification?.title, body: m.notification?.body);

  @override
  Future<bool> init() => _ready ??= _init();

  Future<bool> _init() async {
    final FirebaseOptions options;
    try {
      options = DefaultFirebaseOptions.currentPlatform;
    } on UnsupportedError catch (e) {
      XLoggerHelper.info('Push is off: ${e.message}');
      return false;
    }
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
      if (_android) {
        await _local.initialize(
          settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notification')),
          onDidReceiveNotificationResponse: (response) {
            try {
              final data = (jsonDecode(response.payload ?? '{}') as Map).cast<String, dynamic>();
              _opened.add(XPushMessage.fromData(data));
            } catch (_) {
              _opened.add(const XPushMessage());
            }
          },
        );
        await _local
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.createNotificationChannel(channel);
      }
      // iOS shows messages itself while the app is open.
      if (_ios) {
        await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      }
      FirebaseMessaging.onMessageOpenedApp.listen((m) => _opened.add(_fromRemote(m)));
      return true;
    } catch (e) {
      XLoggerHelper.warning('Push could not start: $e');
      return false;
    }
  }

  @override
  Future<String?> token() async {
    if (kIsWeb && XApiConstants.firebaseWebVapidKey.isEmpty) {
      XLoggerHelper.info('Web push is off: FIREBASE_WEB_VAPID_KEY is not set.');
      return null;
    }
    // iOS needs the APNs token first; it can take a moment after permission is granted.
    if (_ios) {
      for (var i = 0; i < 5 && await FirebaseMessaging.instance.getAPNSToken() == null; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    // The registration token is what the FCM HTTP v1 API (send_push) sends to. The newer register() API returns an
    // installation ID instead, so the token API is kept on purpose.
    // ignore: deprecated_member_use
    return FirebaseMessaging.instance.getToken(vapidKey: kIsWeb ? XApiConstants.firebaseWebVapidKey : null);
  }

  @override
  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => FirebaseMessaging.instance.onTokenRefresh;

  @override
  Stream<XPushMessage> get onForeground => FirebaseMessaging.onMessage.map(_fromRemote);

  @override
  Stream<XPushMessage> get onOpened => _opened.stream;

  @override
  Future<XPushMessage?> initialMessage() async {
    final message = await FirebaseMessaging.instance.getInitialMessage();
    return message == null ? null : _fromRemote(message);
  }

  @override
  Future<bool> showForeground(XPushMessage message) async {
    if (!_android) return false;
    await _local.show(
      id: (message.notificationId ?? '${DateTime.now().microsecondsSinceEpoch}').hashCode & 0x7fffffff,
      title: message.title,
      body: message.body,
      payload: jsonEncode(message.toPayload()),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_notification',
        ),
      ),
    );
    return true;
  }

  @override
  Future<void> deleteToken() async {
    if (Firebase.apps.isEmpty) return;
    // ignore: deprecated_member_use
    await FirebaseMessaging.instance.deleteToken();
  }
}
