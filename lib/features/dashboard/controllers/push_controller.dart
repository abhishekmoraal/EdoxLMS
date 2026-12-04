import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/notifications/notification_repository.dart';
import '../../../routes/app_router.dart';
import '../../../routes/routes.dart';
import '../../../utils/device/notification_permission.dart';
import '../../../utils/local_storage/storage_utility.dart';
import '../../../utils/logging/logger.dart';
import '../../../utils/notifications/push_messaging.dart';
import '../../../utils/popups/loaders.dart';
import '../../app_control/models/app_config.dart';
import '../../authentication/controllers/auth_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../models/notification_prompt.dart';
import 'dashboard_controller.dart';

/// -- The system notification permission right now (refreshed on resume and after asking).
final notificationStatusProvider = FutureProvider<XNotificationStatus>(
  (ref) => ref.watch(notificationPermissionProvider).status(),
);

/// -- Our "Allow notifications?" dialog on this device: how often it was shown and whether the user allowed.
final notificationPromptProvider = NotifierProvider<NotificationPromptController, NotificationPromptState>(
  NotificationPromptController.new,
);

class NotificationPromptController extends Notifier<NotificationPromptState> {
  @override
  NotificationPromptState build() =>
      NotificationPromptState.decode(ref.watch(localStorageProvider).getString(NotificationPromptState.storageKey));

  /// Whether to show the dialog now (after sign in / sign up, on Home or the role picker).
  Future<bool> shouldAsk() async {
    final status = await ref.read(notificationPermissionProvider).status();
    return state.shouldAsk(status, DateTime.now());
  }

  Future<void> record({required bool allowed}) async {
    state = state.asked(DateTime.now(), allowed: allowed);
    await ref.read(localStorageProvider).setString(NotificationPromptState.storageKey, state.encode());
  }
}

final pushControllerProvider = Provider<PushController>((ref) {
  final controller = PushController(ref);
  ref.onDispose(controller.dispose);
  return controller;
});

/// -- Push notifications on this device: once the permission is granted it saves the FCM token in Supabase
/// (device_tokens), keeps it fresh, shows messages that arrive while the app is open, opens the related screen on a
/// tap, and removes the token on logout. Without Firebase set up it does nothing.
class PushController {
  PushController(this._ref);

  final Ref _ref;
  final _subscriptions = <StreamSubscription<Object?>>[];
  bool _started = false;
  String? _token;

  /// The dialog is checked once per app run (Home and the role picker both ask for it).
  bool promptCheckedThisRun = false;

  XPushMessaging get _messaging => _ref.read(pushMessagingProvider);
  NotificationRepository get _repository => _ref.read(notificationRepositoryProvider);

  /// Starts push when signed in and allowed. Safe to call often; never throws (push is a bonus).
  Future<void> startIfAllowed() async {
    try {
      await _start();
    } catch (e) {
      XLoggerHelper.warning('Push not started: $e');
    }
  }

  Future<void> _start() async {
    if (_started || _ref.read(currentUserIdProvider) == null) return;
    final status = await _ref.read(notificationPermissionProvider).status();
    if (status != XNotificationStatus.granted || _started) return;
    _started = true;
    _subscriptions.add(_messaging.onOpened.listen(open));
    if (!await _messaging.init()) return;
    _subscriptions
      ..add(_messaging.onForeground.listen(_onForeground))
      ..add(_messaging.onTokenRefresh.listen(_save));
    try {
      final token = await _messaging.token();
      if (token != null) await _save(token);
    } catch (e) {
      XLoggerHelper.warning('Push token not saved: $e');
    }
    final initial = await _messaging.initialMessage();
    if (initial != null) open(initial);
  }

  Future<void> _save(String token) async {
    _token = token;
    try {
      await _repository.registerDeviceToken(token, XPlatform.current, _ref.read(currentLibraryIdProvider));
    } catch (e) {
      XLoggerHelper.warning('Push token not saved: $e');
    }
  }

  /// Another library was opened: the token now belongs to it.
  Future<void> libraryChanged() async {
    final token = _token;
    if (token != null) await _save(token);
  }

  Future<void> _onForeground(XPushMessage message) async {
    _ref.invalidate(notificationsProvider);
    final shown = await _messaging.showForeground(message);
    // The web has no system banner while the page is open: show ours.
    if (!shown && kIsWeb) {
      XLoaders.infoSnackBar(title: message.title ?? 'New notification', message: message.body ?? '');
    }
  }

  /// A tapped notification: the daily summary opens Home, the rest the notification list.
  void open(XPushMessage message) {
    _ref.invalidate(notificationsProvider);
    if (_ref.read(currentUserIdProvider) == null) return;
    final router = _ref.read(appRouterProvider);
    final target = message.target;
    if (target == XRoutes.home) {
      router.go(target);
    } else {
      router.push(target);
    }
  }

  /// Logout: this device stops getting this account's notifications.
  Future<void> stop() async {
    // Read everything first: the providers may be gone once the sign-out goes through.
    final repository = _repository;
    final messaging = _messaging;
    final token = _token;
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _subscriptions.clear();
    _started = false;
    _token = null;
    if (token != null) {
      try {
        await repository.unregisterDeviceToken(token);
      } catch (e) {
        XLoggerHelper.warning('Push token not removed: $e');
      }
    }
    try {
      await messaging.deleteToken();
    } catch (_) {
      // Firebase not set up, or offline: the server drops the token when Firebase reports it stale.
    }
  }

  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
  }
}
