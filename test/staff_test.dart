import 'package:edoxlms/app.dart';
import 'package:edoxlms/data/repositories/library/library_repository.dart';
import 'package:edoxlms/features/app_control/controllers/app_config_controller.dart';
import 'package:edoxlms/features/app_control/models/app_config.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/dashboard/controllers/dashboard_controller.dart';
import 'package:edoxlms/features/dashboard/models/dashboard_models.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/library/models/staff_member_model.dart';
import 'package:edoxlms/features/personalization/screens/team/team.dart';
import 'package:edoxlms/routes/app_router.dart';
import 'package:edoxlms/routes/routes.dart';
import 'package:edoxlms/utils/constants/enums.dart';
import 'package:edoxlms/utils/exceptions/exception_handler.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/test_app.dart';

LibraryModel staffLibrary(Map<String, bool> permissions, {String role = 'staff'}) => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Shiv Library',
  'address': 'Main Road',
  'is_trial': true,
  'access_until': DateTime.now().add(const Duration(days: 5)).toUtc().toIso8601String(),
  'role': role,
  'permissions': permissions,
});

class FakeStaffRepository extends LibraryRepository {
  FakeStaffRepository() : super(testSupabaseClient());

  final saved = <Map<String, Object?>>[];

  @override
  Future<void> saveStaff(
    String libraryId, {
    String? id,
    required String name,
    required String email,
    required String mobile,
    required Set<StaffPermission> permissions,
  }) async {
    saved.add({'name': name, ...StaffMemberModel.toColumns(name, email, mobile, permissions)});
  }
}

void main() {
  group('Model and messages', () {
    test('columns: email lowercase and trimmed, mobile for contact, Mark attendance included', () {
      final columns = StaffMemberModel.toColumns(' Ravi ', '  Ravi.Staff@Gmail.COM ', '9876543210', {
        StaffPermission.collectFees,
        StaffPermission.markAttendance,
      });
      expect(columns['email'], 'ravi.staff@gmail.com');
      expect(columns['phone'], '919876543210');
      expect(columns['can_collect_fees'], isTrue);
      expect(columns['can_mark_attendance'], isTrue);
      expect(columns['can_manage_expenses'], isFalse);
    });

    test('role picker: "You are staff of <Library>"', () {
      const roles = UserRoles(
        staff: [RoleLibrary(id: 'a', name: 'Shiv Library')],
      );
      expect(roles.all.single.label, 'You are staff of Shiv Library');
    });

    test('a duplicate staff email gets a clear message', () {
      const error = PostgrestException(
        message: 'duplicate key value violates unique constraint "library_staff_email_unique"',
        code: '23505',
      );
      expect(XExceptionHandler.message(error), 'This email is already a team member of this library.');
    });
  });

  group('Add team member', () {
    Future<FakeStaffRepository> pumpTeam(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(420, 2200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeStaffRepository();
      final owner = staffLibrary(const {}, role: 'owner');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await baseOverrides(),
            libraryRepositoryProvider.overrideWithValue(repository),
            currentLibraryProvider.overrideWithValue(owner),
            currentLibraryIdProvider.overrideWithValue(owner.id),
            staffProvider.overrideWith(
              (ref) async => [
                StaffMemberModel.fromJson({
                  'id': 's1',
                  'name': 'Asha',
                  'phone': '919000000001',
                  'email': 'asha@gmail.com',
                  'linked_at': '2026-11-20T05:00:00Z',
                }),
                StaffMemberModel.fromJson({'id': 's2', 'name': 'Old staff', 'phone': '919000000002'}),
              ],
            ),
          ],
          child: MaterialApp(scaffoldMessengerKey: XLoaders.messengerKey, home: const TeamScreen()),
        ),
      );
      await tester.pumpAndSettle();
      return repository;
    }

    testWidgets('list shows email, sign-in state, and old phone-only staff need an email', (tester) async {
      await pumpTeam(tester);
      expect(find.text('asha@gmail.com'), findsOneWidget);
      expect(find.text('Signed in'), findsOneWidget);
      expect(find.text('Add their email so they can sign in'), findsOneWidget);
    });

    testWidgets('form: name, email (sign in) and mobile (contact) are required; Mark attendance is offered', (
      tester,
    ) async {
      final repository = await pumpTeam(tester);
      await tester.tap(find.text('Add staff'));
      await tester.pumpAndSettle();
      expect(find.text('Mobile number (used to log in)'), findsNothing);
      expect(find.text('Email / Gmail (used to sign in)'), findsOneWidget);
      expect(find.text('Mobile number (contact)'), findsOneWidget);
      expect(find.text('Mark attendance'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('staff_save')));
      await tester.pumpAndSettle();
      expect(find.text('Name is required.'), findsOneWidget);
      expect(find.text('Email is required.'), findsOneWidget);
      expect(find.text('Mobile number is required.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('staff_name')), 'Ravi');
      await tester.enterText(find.byKey(const ValueKey('staff_email')), ' ASHA@gmail.com');
      await tester.enterText(find.byKey(const ValueKey('staff_mobile')), '9876543210');
      await tester.tap(find.byKey(const ValueKey('staff_save')));
      await tester.pumpAndSettle();
      expect(find.text('This email is already a team member of this library.'), findsOneWidget);
      expect(repository.saved, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('staff_email')), ' Ravi.Staff@Gmail.com ');
      await tester.ensureVisible(find.byKey(const ValueKey('perm_collect_fees')));
      await tester.tap(find.byKey(const ValueKey('perm_collect_fees')));
      await tester.ensureVisible(find.byKey(const ValueKey('perm_mark_attendance')));
      await tester.tap(find.byKey(const ValueKey('perm_mark_attendance')));
      await tester.ensureVisible(find.byKey(const ValueKey('staff_save')));
      await tester.tap(find.byKey(const ValueKey('staff_save')));
      await tester.pumpAndSettle();
      expect(repository.saved.single['email'], 'ravi.staff@gmail.com');
      expect(repository.saved.single['phone'], '919876543210');
      expect(repository.saved.single['can_collect_fees'], isTrue);
      expect(repository.saved.single['can_mark_attendance'], isTrue);
      expect(repository.saved.single['can_manage_expenses'], isFalse);
    });
  });

  group('Staff see only what they were given', () {
    final refProbe = Provider<Ref>((ref) => ref);
    const role = UserRoles(
      staff: [RoleLibrary(id: 'lib1', name: 'Shiv Library')],
    );

    Future<ProviderContainer> container(LibraryModel library) async {
      final c = ProviderContainer(
        overrides: [
          ...await baseOverrides(),
          currentUserIdProvider.overrideWithValue('u1'),
          myRolesProvider.overrideWith((ref) async => role),
          myLibrariesProvider.overrideWith((ref) async => [library]),
          appConfigProvider.overrideWith((ref) async => const AppConfig()),
          updateRequiredProvider.overrideWithValue(false),
        ],
      );
      addTearDown(c.dispose);
      await c.read(myRolesProvider.future);
      await c.read(myLibrariesProvider.future);
      await c.read(appConfigProvider.future);
      return c;
    }

    test('only staff role opens that library; owner-only and unpermitted pages send them Home', () async {
      final c = await container(staffLibrary({'collect_fees': true}));
      String? go(String location) => appRedirect(c.read(refProbe), location);
      expect(go(XRoutes.loading), XRoutes.home);
      expect(go(XRoutes.members), isNull);
      for (final blocked in [
        XRoutes.expenses,
        XRoutes.insights,
        XRoutes.team,
        XRoutes.subscription,
        XRoutes.libraryProfile,
        XRoutes.shifts,
        XRoutes.bin,
        XRoutes.reminders,
        XRoutes.announcements,
        XRoutes.memberNew,
      ]) {
        expect(go(blocked), XRoutes.home, reason: blocked);
      }
      expect(go(XRoutes.changePassword), isNull);
    });

    test('the owner keeps every page', () async {
      final c = ProviderContainer(
        overrides: [
          ...await baseOverrides(),
          currentUserIdProvider.overrideWithValue('u1'),
          myRolesProvider.overrideWith(
            (ref) async => const UserRoles(
              owned: [RoleLibrary(id: 'lib1', name: 'Shiv Library')],
            ),
          ),
          myLibrariesProvider.overrideWith((ref) async => [staffLibrary(const {}, role: 'owner')]),
          appConfigProvider.overrideWith((ref) async => const AppConfig()),
          updateRequiredProvider.overrideWithValue(false),
        ],
      );
      addTearDown(c.dispose);
      await c.read(myRolesProvider.future);
      await c.read(myLibrariesProvider.future);
      for (final page in [XRoutes.expenses, XRoutes.insights, XRoutes.team, XRoutes.subscription]) {
        expect(appRedirect(c.read(refProbe), page), isNull, reason: page);
      }
    });

    testWidgets('tabs, Manage and Settings hide what staff lack; no plan details', (tester) async {
      tester.view
        ..physicalSize = const Size(420, 1600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = staffLibrary({'collect_fees': true});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await baseOverrides(),
            currentUserIdProvider.overrideWithValue('u1'),
            myRolesProvider.overrideWith((ref) async => role),
            myLibrariesProvider.overrideWith((ref) async => [library]),
            appConfigProvider.overrideWith((ref) async => const AppConfig()),
            dashboardProvider.overrideWith(
              (ref) async => DashboardSummary.fromJson({
                'can_see_money': false,
                'total_members': 3,
                'active_members': 3,
                'total_seats': 10,
                'expired_plans': 0,
              }),
            ),
            notificationsProvider.overrideWith((ref) async => const []),
          ],
          child: const App(),
        ),
      );
      await tester.pumpAndSettle();

      // Bottom navigation: no Insights or Expenses.
      expect(find.text('Home'), findsWidgets);
      expect(find.text('Insights'), findsNothing);
      expect(find.text('Expenses'), findsNothing);
      // Home: the fee actions only, no subscription banner.
      expect(find.text('Collect Fee'), findsOneWidget);
      expect(find.text('Add Member'), findsNothing);
      expect(find.textContaining('Free trial'), findsNothing);

      // Manage: no Reminders or Announcements.
      await tester.tap(find.text('Manage'));
      await tester.pumpAndSettle();
      expect(find.text('Members'), findsOneWidget);
      expect(find.text('Reminders'), findsNothing);
      expect(find.text('Announcements'), findsNothing);

      // Settings: no team, subscription or library setup.
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('You are staff of this library'), findsOneWidget);
      for (final hidden in ['Team members', 'Subscription', 'Library profile', 'Shifts', 'Bin', 'Download Report']) {
        expect(find.text(hidden), findsNothing, reason: hidden);
      }
      expect(find.text('Change password'), findsOneWidget);
    });
  });
}
