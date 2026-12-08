import 'package:edoxlms/data/repositories/notifications/notification_repository.dart';
import 'package:edoxlms/features/members/controllers/member_controller.dart';
import 'package:edoxlms/features/messaging/screens/announcements/announcements.dart';
import 'package:edoxlms/features/personalization/controllers/support_controller.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';
import 'screens_test.dart' show library, member, overrides;

/// Records what the screen saves (the announcements table).
class FakeAnnouncementRepository extends NotificationRepository {
  FakeAnnouncementRepository() : super(testSupabaseClient());

  final saved = <String>[];

  @override
  Future<void> logAnnouncement(String libraryId, String message) async => saved.add(message);
}

Future<FakeAnnouncementRepository> pumpAnnouncements(
  WidgetTester tester, {
  Map<String, bool> permissions = const {},
  String role = 'owner',
}) async {
  tester.view
    ..physicalSize = const Size(420, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repository = FakeAnnouncementRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: await overrides(
        library(role: role, permissions: permissions),
        extra: [
          notificationRepositoryProvider.overrideWithValue(repository),
          membersProvider.overrideWith((ref) async => [member('1', 'Asha Verma', 20), member('2', 'Bina Rai', -3)]),
          announcementsProvider.overrideWith(
            (ref) async => [
              {'message': 'Newest: closed on Sunday', 'created_at': '2026-12-03T10:00:00Z'},
              {'message': 'Older: new AC installed', 'created_at': '2026-11-20T10:00:00Z'},
            ],
          ),
        ],
      ),
      child: MaterialApp(scaffoldMessengerKey: XLoaders.messengerKey, home: const AnnouncementsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  testWidgets('Send to Member App saves it once and says so', (tester) async {
    final repository = await pumpAnnouncements(tester);
    final send = find.byKey(const ValueKey('send_member_app'));
    expect(
      tester.widget<ElevatedButton>(find.descendant(of: send, matching: find.byType(ElevatedButton))).onPressed,
      isNull,
    ); // nothing typed yet

    await tester.enterText(find.byKey(const ValueKey('announcement_message')), 'Library closed on Sunday');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(repository.saved, ['Library closed on Sunday']);
    expect(find.text('Sent to Member App'), findsWidgets); // snackbar and the button
    // The same text is not sent twice.
    expect(
      tester.widget<ElevatedButton>(find.descendant(of: send, matching: find.byType(ElevatedButton))).onPressed,
      isNull,
    );
  });

  testWidgets('Also send on WhatsApp is optional and saves nothing', (tester) async {
    final repository = await pumpAnnouncements(tester);
    await tester.enterText(find.byKey(const ValueKey('announcement_message')), 'Fees due on the 5th');
    await tester.pump();
    expect(find.text('Also send on WhatsApp (1)'), findsOneWidget); // active members only by default
    await tester.tap(find.byKey(const ValueKey('send_whatsapp')));
    await tester.pumpAndSettle();
    expect(find.text('Tap each member to open WhatsApp, then tap Send.'), findsOneWidget);
    expect(find.text('Asha Verma'), findsOneWidget);
    expect(repository.saved, isEmpty);
  });

  testWidgets('past announcements are listed, newest first', (tester) async {
    await pumpAnnouncements(tester);
    expect(find.text('Past announcements'), findsOneWidget);
    final newest = tester.getTopLeft(find.text('Newest: closed on Sunday'));
    final older = tester.getTopLeft(find.text('Older: new AC installed'));
    expect(newest.dy, lessThan(older.dy));
  });

  testWidgets('staff without the announcement permission cannot send', (tester) async {
    await pumpAnnouncements(tester, role: 'staff', permissions: const {'add_members': true});
    expect(find.text('You do not have permission to send announcements.'), findsOneWidget);
    expect(find.byKey(const ValueKey('send_member_app')), findsNothing);
  });

  testWidgets('staff with the announcement permission can send', (tester) async {
    final repository = await pumpAnnouncements(tester, role: 'staff', permissions: const {'send_announcements': true});
    await tester.enterText(find.byKey(const ValueKey('announcement_message')), 'Wi-Fi password changed');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send_member_app')));
    await tester.pumpAndSettle();
    expect(repository.saved, ['Wi-Fi password changed']);
  });
}
