import 'package:edoxlms/data/repositories/members/member_repository.dart';
import 'package:edoxlms/data/repositories/seats/seat_repository.dart';
import 'package:edoxlms/features/attendance/controllers/attendance_controller.dart';
import 'package:edoxlms/features/members/controllers/member_controller.dart';
import 'package:edoxlms/features/members/models/member_model.dart';
import 'package:edoxlms/features/members/screens/members/members.dart';
import 'package:edoxlms/features/members/screens/members/widgets/member_card.dart';
import 'package:edoxlms/features/personalization/screens/bin/bin.dart';
import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/features/seats/screens/seats/seats.dart';
import 'package:edoxlms/utils/constants/enums.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_seats_test.dart' show seat;
import 'helpers/test_app.dart';
import 'screens_test.dart' show library, member, overrides;

class FakeGroupRepository extends SeatRepository {
  FakeGroupRepository() : super(testSupabaseClient());

  final calls = <String>[];

  @override
  Future<int> renameSeatGroup(String libraryId, String oldName, String newName) async {
    calls.add('rename $oldName $newName');
    return 5;
  }

  @override
  Future<({int seats, int unassigned})> deleteSeatGroup(String libraryId, String name) async {
    calls.add('delete $name');
    return (seats: 5, unassigned: 1);
  }
}

class FakeMemberRepository extends MemberRepository {
  FakeMemberRepository() : super(testSupabaseClient());

  final calls = <String>[];
  Object? deleteError;

  @override
  Future<({int seatsFreed, bool lockerFreed})> deleteMember(String memberId) async {
    calls.add('delete $memberId');
    if (deleteError != null) throw deleteError!;
    return (seatsFreed: 1, lockerFreed: false);
  }

  @override
  Future<MemberRestoreResult> restoreMember(String memberId) async {
    calls.add('restore $memberId');
    return const MemberRestoreResult(seatsBack: 0, seatsTaken: 1, lockerBack: true, lockerTaken: false);
  }
}

final groupSeats = [for (var n = 1; n <= 5; n++) seat('Boys', n), seat('B', 1), seat('B', 2)];

Future<void> pumpApp(WidgetTester tester, Widget home, List<Override> overrides, {bool dark = false}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        scaffoldMessengerKey: XLoaders.messengerKey,
        theme: dark ? XAppTheme.darkTheme : XAppTheme.lightTheme,
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Seat groups', () {
    Future<FakeGroupRepository> pumpGroups(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(400, 1600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeGroupRepository();
      final today = DateTime.now();
      await pumpApp(
        tester,
        const SeatsScreen(),
        await overrides(
          library(),
          extra: [
            seatRepositoryProvider.overrideWithValue(repository),
            seatsProvider.overrideWith((ref) async => groupSeats),
            allShiftsProvider.overrideWith((ref) async => const []),
            assignmentsProvider.overrideWith(
              (ref) async => [
                SeatAssignment(
                  id: 'x',
                  memberId: 'm1',
                  memberName: 'Arnav',
                  shiftId: 'm',
                  seatId: 'Boys3',
                  startDate: today,
                  endDate: today.add(const Duration(days: 20)),
                ),
              ],
            ),
          ],
        ),
      );
      return repository;
    }

    testWidgets('one card per prefix, with its numbers, and Add seats outside', (tester) async {
      await pumpGroups(tester);
      expect(find.byKey(const ValueKey('seat_group_B')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat_group_Boys')), findsOneWidget);
      expect(find.text('Seats 1–5'), findsOneWidget);
      expect(find.text('All'), findsNothing); // no "All" card
      expect(find.byKey(const ValueKey('add_seats')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rename: a name in use is refused, a new one is saved', (tester) async {
      final repository = await pumpGroups(tester);
      await tester.tap(find.byKey(const ValueKey('seat_group_menu_Boys')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('rename_group')), 'Boy');
      await tester.pump();
      expect(find.text('Seats become Boy-1, ...'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('rename_group')), 'b');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Rename'));
      await tester.pumpAndSettle();
      expect(find.text('B already exists. Choose another name.'), findsOneWidget);
      expect(repository.calls, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('rename_group')), 'Boy');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Rename'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['rename Boys Boy']);
    });

    testWidgets('delete asks first with the seat and student counts', (tester) async {
      final repository = await pumpGroups(tester);
      await tester.tap(find.byKey(const ValueKey('seat_group_menu_Boys')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete group'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Boys?'), findsOneWidget);
      expect(find.textContaining('Boys has 5 seats and 1 assigned student'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Delete group'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['delete Boys']);
      expect(find.text('Boys deleted'), findsOneWidget);
    });
  });

  group('Members grid', () {
    final members = [
      member('1', 'Arnav Kumar', 20, seat: 'Boys-12'),
      member('2', 'Bina Rai', 3),
      member('3', 'Chitra Das', -5, seat: 'A3'),
    ];

    Future<FakeMemberRepository> pumpMembers(
      WidgetTester tester, {
      String role = 'owner',
      Map<String, bool> permissions = const {},
      double width = 360,
      bool dark = false,
    }) async {
      tester.view
        ..physicalSize = Size(width, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeMemberRepository();
      await pumpApp(
        tester,
        const MembersScreen(initialFilter: MemberFilter.all),
        await overrides(
          library(role: role, permissions: permissions),
          extra: [
            memberRepositoryProvider.overrideWithValue(repository),
            membersProvider.overrideWith((ref) async => members),
            presentTodayProvider.overrideWithValue(const {}),
          ],
        ),
        dark: dark,
      );
      return repository;
    }

    for (final dark in [false, true]) {
      for (final width in [320.0, 412.0, 1000.0]) {
        testWidgets('cards with seat, shift, status and end date (${width.round()} px, ${dark ? 'dark' : 'light'})', (
          tester,
        ) async {
          await pumpMembers(tester, width: width, dark: dark);
          expect(find.byType(XMemberCard), findsNWidgets(3));
          expect(find.text('Boys-12'), findsOneWidget);
          expect(find.text('Morning'), findsNWidgets(3));
          expect(find.textContaining('Till '), findsNWidgets(2));
          expect(find.textContaining('Ended '), findsOneWidget);
          final a = tester.getTopLeft(find.byKey(const ValueKey('member_card_1')));
          final b = tester.getTopLeft(find.byKey(const ValueKey('member_card_2')));
          expect(b.dy, a.dy); // at least two in a row
          if (width >= 1000) {
            expect(tester.getTopLeft(find.byKey(const ValueKey('member_card_3'))).dy, a.dy); // more on wide screens
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('delete asks, then the card disappears at once', (tester) async {
      final repository = await pumpMembers(tester);
      await tester.tap(find.byKey(const ValueKey('member_delete_1')));
      await tester.pumpAndSettle();
      expect(find.text('Move Arnav Kumar to Bin?'), findsOneWidget);
      expect(find.textContaining('Their seat will be freed'), findsOneWidget);
      await tester.tap(find.text('Move to Bin'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['delete 1']);
      expect(find.byKey(const ValueKey('member_card_1')), findsNothing);
      expect(find.text('Arnav Kumar moved to Bin'), findsOneWidget);
    });

    testWidgets('cancel keeps the member', (tester) async {
      final repository = await pumpMembers(tester);
      await tester.tap(find.byKey(const ValueKey('member_delete_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repository.calls, isEmpty);
      expect(find.byKey(const ValueKey('member_card_1')), findsOneWidget);
    });

    testWidgets('a refused delete brings the card back', (tester) async {
      final repository = await pumpMembers(tester);
      repository.deleteError = Exception('You do not have permission to delete members.');
      await tester.tap(find.byKey(const ValueKey('member_delete_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Bin'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('member_card_1')), findsOneWidget);
      expect(find.text('Could not delete'), findsOneWidget);
    });

    testWidgets('staff see the delete button only with "Delete members"', (tester) async {
      await pumpMembers(tester, role: 'staff', permissions: {'add_members': true});
      expect(find.byKey(const ValueKey('member_delete_1')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pumpMembers(tester, role: 'staff', permissions: {'delete_members': true});
      expect(find.byKey(const ValueKey('member_delete_1')), findsOneWidget);
    });

    testWidgets('search and filters still work on the grid', (tester) async {
      await pumpMembers(tester);
      await tester.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, 'Expired'),
        80,
        scrollable: find.ancestor(of: find.widgetWithText(ChoiceChip, 'All'), matching: find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Expired'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('member_card_3')), findsOneWidget);
      expect(find.byKey(const ValueKey('member_card_1')), findsNothing);
      await tester.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, 'All'),
        -80,
        scrollable: find
            .ancestor(of: find.widgetWithText(ChoiceChip, 'Expired'), matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.enterText(find.byType(TextField), 'boys-12');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('member_card_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('member_card_2')), findsNothing);
    });
  });

  group('Bin', () {
    testWidgets('deleted members and seats, restore says what came back', (tester) async {
      tester.view
        ..physicalSize = const Size(360, 1200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeMemberRepository();
      final deleted = MemberModel.fromJson({
        'id': '1',
        'full_name': 'Arnav Kumar',
        'mobile': '9876500001',
        'gender': 'male',
        'created_at': '2026-10-01T00:00:00Z',
        'deleted_at': DateTime.now().subtract(const Duration(days: 2)).toUtc().toIso8601String(),
      });
      await pumpApp(
        tester,
        const BinScreen(),
        await overrides(
          library(),
          extra: [
            memberRepositoryProvider.overrideWithValue(repository),
            deletedMembersProvider.overrideWith((ref) async => [deleted]),
            deletedSeatsProvider.overrideWith(
              (ref) async => [SeatModel(id: 's', series: 'A', number: 9, label: 'A9', deletedAt: DateTime.now())],
            ),
          ],
        ),
      );
      expect(find.text('Members'), findsOneWidget);
      expect(find.text('Arnav Kumar'), findsOneWidget);
      expect(find.text('Seat A9'), findsOneWidget);
      expect(find.textContaining('days left to restore'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('bin_restore_1')));
      await tester.pumpAndSettle();
      expect(repository.calls, ['restore 1']);
      expect(find.text('Arnav Kumar restored'), findsOneWidget);
      expect(find.text('Locker given back, the seat was taken meanwhile, assign a new one.'), findsOneWidget);
    });

    testWidgets('empty Bin', (tester) async {
      await pumpApp(
        tester,
        const BinScreen(),
        await overrides(
          library(),
          extra: [
            deletedMembersProvider.overrideWith((ref) async => const []),
            deletedSeatsProvider.overrideWith((ref) async => const []),
          ],
        ),
      );
      expect(find.text('The Bin is empty'), findsOneWidget);
    });
  });

  test('member query names the seat and locker foreign keys (the Bin added second ones)', () {
    expect(MemberModel.selectColumns, contains('lockers!members_locker_id_fkey('));
    expect(MemberModel.selectColumns, contains('seats!member_shifts_seat_id_fkey('));
  });

  test('"Delete members" is a staff permission', () {
    expect(StaffPermission.deleteMembers.column, 'can_delete_members');
    expect(library(role: 'staff', permissions: {'delete_members': true}).can(StaffPermission.deleteMembers), isTrue);
    expect(library(role: 'staff').can(StaffPermission.deleteMembers), isFalse);
    expect(library().can(StaffPermission.deleteMembers), isTrue); // the owner
  });
}
