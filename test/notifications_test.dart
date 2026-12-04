import 'package:edoxlms/data/repositories/notifications/notification_repository.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/dashboard/controllers/push_controller.dart';
import 'package:edoxlms/features/dashboard/models/notification_prompt.dart';
import 'package:edoxlms/features/dashboard/screens/notifications/widgets/notification_prompt.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/personalization/screens/settings/widgets/notification_settings_tile.dart';
import 'package:edoxlms/routes/app_router.dart';
import 'package:edoxlms/routes/routes.dart';
import 'package:edoxlms/utils/device/notification_permission.dart';
import 'package:edoxlms/utils/local_storage/storage_utility.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers/test_app.dart';

class FakeTokenRepository extends NotificationRepository {
  FakeTokenRepository() : super(testSupabaseClient());

  final calls = <String>[];

  @override
  Future<void> registerDeviceToken(String token, String platform, String? libraryId) async =>
      calls.add('save $token $platform $libraryId');

  @override
  Future<void> unregisterDeviceToken(String token) async => calls.add('remove $token');
}

class Setup {
  Setup(this.container, this.permission, this.messaging, this.tokens, this.router);

  final ProviderContainer container;
  final FakeNotificationPermission permission;
  final FakePushMessaging messaging;
  final FakeTokenRepository tokens;
  final GoRouter router;

  NotificationPromptState get prompt => container.read(notificationPromptProvider);
}

/// A signed-in user on a screen wrapped in the gate (as Home is). [stored] is this device's earlier prompt state.
Future<Setup> pumpGate(
  WidgetTester tester, {
  XNotificationStatus status = XNotificationStatus.notAsked,
  XNotificationStatus answer = XNotificationStatus.granted,
  NotificationPromptState? stored,
  bool firebase = true,
}) async {
  final permission = FakeNotificationPermission(status, answer: answer);
  final messaging = FakePushMessaging(configured: firebase);
  final tokens = FakeTokenRepository();
  final router = GoRouter(
    initialLocation: XRoutes.home,
    routes: [
      GoRoute(
        path: XRoutes.home,
        builder: (context, state) => const XNotificationGate(child: Scaffold(body: Text('Home screen'))),
      ),
      GoRoute(
        path: XRoutes.notifications,
        builder: (context, state) => const Scaffold(body: Text('Notification list')),
      ),
    ],
  );
  final base = await baseOverrides(notificationPermission: permission, pushMessaging: messaging);
  final container = ProviderContainer(
    overrides: [
      ...base,
      notificationRepositoryProvider.overrideWithValue(tokens),
      currentUserIdProvider.overrideWithValue('user1'),
      currentLibraryIdProvider.overrideWithValue('lib1'),
      appRouterProvider.overrideWithValue(router),
    ],
  );
  addTearDown(container.dispose);
  if (stored != null) {
    await container.read(localStorageProvider).setString(NotificationPromptState.storageKey, stored.encode());
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router, scaffoldMessengerKey: XLoaders.messengerKey),
    ),
  );
  await tester.pumpAndSettle();
  return Setup(container, permission, messaging, tokens, router);
}

void main() {
  group('When to ask', () {
    final now = DateTime(2026, 11, 28, 10);
    const notAsked = XNotificationStatus.notAsked;

    test('first time: ask; never when already on, blocked or unsupported', () {
      const fresh = NotificationPromptState();
      expect(fresh.shouldAsk(notAsked, now), isTrue);
      expect(fresh.shouldAsk(XNotificationStatus.granted, now), isFalse);
      expect(fresh.shouldAsk(XNotificationStatus.blocked, now), isFalse);
      expect(fresh.shouldAsk(XNotificationStatus.unsupported, now), isFalse);
    });

    test('"Not now": again after 3 days, at most 3 times; never after Allow', () {
      final once = const NotificationPromptState().asked(now, allowed: false);
      expect(once.shouldAsk(notAsked, now.add(const Duration(days: 2))), isFalse);
      expect(once.shouldAsk(notAsked, now.add(const Duration(days: 3))), isTrue);
      final thrice = once.asked(now, allowed: false).asked(now, allowed: false);
      expect(thrice.timesAsked, 3);
      expect(thrice.shouldAsk(notAsked, now.add(const Duration(days: 30))), isFalse);
      final allowed = const NotificationPromptState().asked(now, allowed: true);
      expect(allowed.shouldAsk(notAsked, now.add(const Duration(days: 30))), isFalse);
    });

    test('kept on the device', () {
      final state = const NotificationPromptState().asked(now, allowed: false);
      final back = NotificationPromptState.decode(state.encode());
      expect(back.timesAsked, 1);
      expect(back.lastAskedAt, now);
      expect(back.allowed, isFalse);
      expect(NotificationPromptState.decode('not json').timesAsked, 0);
      expect(NotificationPromptState.decode(null).timesAsked, 0);
    });

    test('a tap opens Home for the daily summary, otherwise the notification list', () {
      expect(const XPushMessage(kind: 'daily_summary').target, XRoutes.home);
      expect(const XPushMessage(kind: 'platform').target, XRoutes.notifications);
      expect(const XPushMessage(kind: 'system', route: '/home').target, XRoutes.home);
      expect(const XPushMessage(route: '/settings/team').target, XRoutes.notifications); // only our two screens
    });
  });

  group('After sign in', () {
    testWidgets('first time: our dialog, Allow shows the system popup and saves the token', (tester) async {
      final s = await pumpGate(tester);
      expect(find.text('Allow notifications?'), findsOneWidget);
      expect(
        find.text('Get alerts for fee payments, expiring plans, daily summary and announcements.'),
        findsOneWidget,
      );
      expect(s.permission.requests, 0); // nothing before the user decides

      await tester.tap(find.byKey(const ValueKey('notification_allow')));
      await tester.pumpAndSettle();
      expect(s.permission.requests, 1);
      expect(find.text('Allow notifications?'), findsNothing);
      expect(s.prompt.allowed, isTrue);
      expect(s.tokens.calls, ['save fcm-token-0123456789abcdef android lib1']);
    });

    testWidgets('"Not now": no system popup, and not asked again in this run', (tester) async {
      final s = await pumpGate(tester);
      await tester.tap(find.byKey(const ValueKey('notification_not_now')));
      await tester.pumpAndSettle();
      expect(s.permission.requests, 0);
      expect(s.prompt.timesAsked, 1);
      expect(s.prompt.allowed, isFalse);
      expect(s.tokens.calls, isEmpty);

      s.router.go(XRoutes.notifications);
      await tester.pumpAndSettle();
      s.router.go(XRoutes.home);
      await tester.pumpAndSettle();
      expect(find.text('Allow notifications?'), findsNothing);
    });

    testWidgets('a later login within 3 days: not asked', (tester) async {
      await pumpGate(
        tester,
        stored: NotificationPromptState(timesAsked: 1, lastAskedAt: DateTime.now().subtract(const Duration(days: 1))),
      );
      expect(find.text('Allow notifications?'), findsNothing);
    });

    testWidgets('a later login after 3 days: asked again', (tester) async {
      await pumpGate(
        tester,
        stored: NotificationPromptState(timesAsked: 1, lastAskedAt: DateTime.now().subtract(const Duration(days: 4))),
      );
      expect(find.text('Allow notifications?'), findsOneWidget);
    });

    testWidgets('after 3 "Not now": never again', (tester) async {
      await pumpGate(
        tester,
        stored: NotificationPromptState(timesAsked: 3, lastAskedAt: DateTime.now().subtract(const Duration(days: 40))),
      );
      expect(find.text('Allow notifications?'), findsNothing);
    });

    testWidgets('already allowed: no dialog, push starts and saves the token', (tester) async {
      final s = await pumpGate(tester, status: XNotificationStatus.granted);
      expect(find.text('Allow notifications?'), findsNothing);
      expect(s.tokens.calls, ['save fcm-token-0123456789abcdef android lib1']);
    });

    testWidgets('blocked in the phone settings: no dialog', (tester) async {
      final s = await pumpGate(tester, status: XNotificationStatus.blocked);
      expect(find.text('Allow notifications?'), findsNothing);
      expect(s.permission.requests, 0);
    });

    testWidgets('Allow, then "Don\'t allow" in the system popup: says where to turn it on', (tester) async {
      final s = await pumpGate(tester, answer: XNotificationStatus.blocked);
      await tester.tap(find.byKey(const ValueKey('notification_allow')));
      await tester.pumpAndSettle();
      expect(find.text('Notifications are off'), findsOneWidget);
      expect(s.tokens.calls, isEmpty);
      expect(s.prompt.allowed, isTrue); // our dialog is not shown again
    });

    testWidgets('Firebase not set up yet: permission works, no token', (tester) async {
      final s = await pumpGate(tester, firebase: false);
      await tester.tap(find.byKey(const ValueKey('notification_allow')));
      await tester.pumpAndSettle();
      expect(s.permission.requests, 1);
      expect(s.tokens.calls, isEmpty);
    });
  });

  group('Push messages', () {
    testWidgets('foreground: shown on the phone and the list refreshes; refreshed token saved', (tester) async {
      final s = await pumpGate(tester, status: XNotificationStatus.granted);
      s.messaging.foreground.add(
        const XPushMessage(title: 'Daily summary', body: '₹1,500 today', kind: 'daily_summary'),
      );
      await tester.pumpAndSettle();
      expect(s.messaging.shown.single.title, 'Daily summary');

      s.messaging.refresh.add('fcm-token-new-0123456789');
      await tester.pumpAndSettle();
      expect(s.tokens.calls.last, 'save fcm-token-new-0123456789 android lib1');
    });

    testWidgets('a tap opens the related screen', (tester) async {
      final s = await pumpGate(tester, status: XNotificationStatus.granted);
      s.messaging.opened.add(const XPushMessage(kind: 'platform', title: 'New offer'));
      await tester.pumpAndSettle();
      expect(find.text('Notification list'), findsOneWidget);

      s.messaging.opened.add(const XPushMessage(kind: 'daily_summary'));
      await tester.pumpAndSettle();
      expect(find.text('Home screen'), findsOneWidget);
    });

    testWidgets('opened from a closed app by a notification: goes to its screen', (tester) async {
      final permission = FakeNotificationPermission(XNotificationStatus.granted);
      final messaging = FakePushMessaging()..initial = const XPushMessage(kind: 'system');
      final router = GoRouter(
        initialLocation: XRoutes.home,
        routes: [
          GoRoute(
            path: XRoutes.home,
            builder: (_, _) => const XNotificationGate(child: Text('Home screen')),
          ),
          GoRoute(path: XRoutes.notifications, builder: (_, _) => const Text('Notification list')),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          ...await baseOverrides(notificationPermission: permission, pushMessaging: messaging),
          notificationRepositoryProvider.overrideWithValue(FakeTokenRepository()),
          currentUserIdProvider.overrideWithValue('user1'),
          appRouterProvider.overrideWithValue(router),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Notification list'), findsOneWidget);
    });

    testWidgets('logout: the token is removed from Supabase and Firebase', (tester) async {
      final s = await pumpGate(tester, status: XNotificationStatus.granted);
      var done = false;
      s.container.read(pushControllerProvider).stop().then((_) => done = true);
      await tester.pumpAndSettle();
      expect(done, isTrue);
      expect(s.tokens.calls.last, 'remove fcm-token-0123456789abcdef');
      expect(s.messaging.deleted, 1);
    });
  });

  group('Settings > Notifications', () {
    Future<FakeNotificationPermission> pumpTile(WidgetTester tester, XNotificationStatus status) async {
      final permission = FakeNotificationPermission(status);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await baseOverrides(notificationPermission: permission),
            notificationRepositoryProvider.overrideWithValue(FakeTokenRepository()),
          ],
          child: const MaterialApp(home: Scaffold(body: XNotificationSettingsTile())),
        ),
      );
      await tester.pumpAndSettle();
      return permission;
    }

    testWidgets('allowed: On', (tester) async {
      await pumpTile(tester, XNotificationStatus.granted);
      expect(find.text('On'), findsOneWidget);
      expect(find.byKey(const ValueKey('notifications_turn_on')), findsNothing);
      expect(find.byKey(const ValueKey('notifications_open_settings')), findsNothing);
    });

    testWidgets('not asked yet: Off with Turn on (system popup)', (tester) async {
      final permission = await pumpTile(tester, XNotificationStatus.notAsked);
      expect(find.text('Off'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('notifications_turn_on')));
      await tester.pumpAndSettle();
      expect(permission.requests, 1);
      expect(find.text('On'), findsOneWidget);
    });

    testWidgets('denied for good: Off with Open settings', (tester) async {
      final permission = await pumpTile(tester, XNotificationStatus.blocked);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Turned off in your phone settings'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('notifications_open_settings')));
      await tester.pumpAndSettle();
      expect(permission.settingsOpened, 1);
      expect(permission.requests, 0);
    });
  });
}
