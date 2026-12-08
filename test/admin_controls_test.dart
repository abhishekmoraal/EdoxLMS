import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/subscription/models/subscription_models.dart';
import 'package:edoxlms/data/repositories/administration/administration_repository.dart';
import 'package:edoxlms/features/administration/models/admin_control_models.dart';
import 'package:edoxlms/features/administration/models/admin_models.dart';
import 'package:edoxlms/features/administration/screens/audit/audit_log.dart';
import 'package:edoxlms/features/administration/screens/libraries/libraries.dart';
import 'package:edoxlms/features/administration/screens/libraries/library_detail.dart';
import 'package:edoxlms/features/administration/screens/messages/message_owners.dart';
import 'package:edoxlms/features/administration/screens/revenue/revenue.dart';
import 'package:edoxlms/features/administration/screens/team/admin_team.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/subscription/controllers/subscription_controller.dart';
import 'package:edoxlms/features/subscription/models/plan_models.dart';
import 'package:edoxlms/features/subscription/screens/reactivate/reactivate.dart';
import 'package:edoxlms/utils/constants/enums.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers/test_app.dart';

String inDays(int days) => DateTime.now().add(Duration(days: days)).toUtc().toIso8601String();

AdminLibraryModel lib(
  String id, {
  int days = 20,
  bool trial = false,
  bool suspended = false,
  String? note,
  int? seatLimit = 50,
}) => AdminLibraryModel.fromJson({
  'id': id,
  'name': 'Library $id',
  'address': 'Main Road',
  'owner_name': 'Owner $id',
  'owner_phone': '91990000000${id.length}',
  'plan_name': trial ? null : 'Basic plan',
  'plan_id': trial ? null : 'plan1',
  'is_trial': trial,
  'access_until': inDays(days),
  'seat_limit': seatLimit,
  'seat_count': 30,
  'member_count': 12,
  'created_at': '2026-10-01T05:00:00Z',
  'suspended_at': suspended ? '2026-11-20T06:00:00Z' : null,
  'suspended_reason': suspended ? 'Payment dispute' : null,
  'admin_note': note,
});

final libraries = [
  lib('paid'),
  lib('trial', trial: true, days: 3), // trial ending in 7 days
  lib('old', days: -5), // expired
  lib('stop', suspended: true), // suspended, time left
];

AdminAuditEntry entry(String action, Map<String, dynamic> details, {String? libraryId = 'paid'}) =>
    AdminAuditEntry.fromJson({
      'id': action,
      'admin_name': 'Admin Ravi',
      'action': action,
      'library_id': libraryId,
      'library': libraryId == null ? null : {'name': 'Library $libraryId'},
      'details': details,
      'created_at': '2026-11-21T06:30:00Z',
    });

final audit = [
  entry('library_suspended', {'reason': 'Payment dispute'}),
  entry('plan_changed', {'plan': 'Basic plan', 'seat_limit': 70}),
  entry('owners_messaged', {'title': 'Hello', 'owners': 3}, libraryId: null),
  entry('admin_added', {'email': 'asha@gmail.com', 'name': 'Second admin'}, libraryId: null),
];

RevenueReport revenue() {
  final now = DateTime.now();
  String month(int back) {
    final d = DateTime(now.year, now.month - back);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  return RevenueReport.fromJson({
    'libraries': 4,
    'paid_active': 1,
    'trial_active': 1,
    'expired': 1,
    'suspended': 1,
    'ever_paid': 2,
    'months': [
      for (var i = 11; i >= 0; i--)
        {'month': month(i), 'amount': i == 0 ? 600 : (i == 1 ? 400 : 0), 'payments': i <= 1 ? 1 : 0},
    ],
    'by_plan': [
      {'plan': 'Basic plan', 'amount': 1000, 'payments': 2},
    ],
    'payments': [
      {
        'library_id': 'paid',
        'library_name': 'Library paid',
        'plan': 'Basic plan',
        'months': 3,
        'amount': 600,
        'paid_at': DateTime.now().toUtc().toIso8601String(),
      },
      {
        'library_id': 'old',
        'library_name': 'Library old',
        'plan': 'Basic plan',
        'months': 1,
        'amount': 400,
        'paid_at': DateTime(now.year, now.month - 1, 15, 12).toUtc().toIso8601String(),
      },
    ],
    'expiring': [
      {
        'id': 'trial',
        'name': 'Library trial',
        'is_trial': true,
        'access_until': inDays(3),
        'owner_phone': '919900000005',
      },
    ],
  });
}

class FakeAdminRepository extends AdministrationRepository {
  FakeAdminRepository() : super(testSupabaseClient());

  final calls = <String>[];
  final team = [
    AdminTeamMember.fromJson({
      'id': 'a1',
      'mobile': '9876500001',
      'name': 'Admin Ravi',
      'created_at': '2026-11-01T05:00:00Z',
      'is_me': true,
    }),
    AdminTeamMember.fromJson({
      'id': 'a2',
      'email': 'asha@gmail.com',
      'name': 'Asha',
      'created_at': '2026-11-02T05:00:00Z',
      'is_me': false,
    }),
  ];

  @override
  Future<List<AdminLibraryModel>> fetchLibraries() async => libraries;

  @override
  Future<List<SubscriptionPlanModel>> fetchPlans() async => const [
    SubscriptionPlanModel(
      id: 'plan1',
      name: 'Basic plan',
      prices: {1: 149, 3: 399},
      includedSeats: 50,
      extraSeatFee: 2,
    ),
  ];

  @override
  Future<List<AdminAuditEntry>> fetchAuditLog({String? libraryId, int limit = 300}) async =>
      audit.where((e) => libraryId == null || e.libraryId == libraryId).toList();

  @override
  Future<RevenueReport> fetchRevenueReport() async => revenue();

  @override
  Future<List<AdminTeamMember>> fetchAdmins() async => team;

  @override
  Future<void> suspendLibrary(String libraryId, String reason) async => calls.add('suspend $libraryId $reason');

  @override
  Future<void> reactivateLibrary(String libraryId) async => calls.add('reactivate $libraryId');

  @override
  Future<void> setLibraryPlan(String libraryId, {String? planId, int? extraSeats}) async =>
      calls.add('plan $libraryId $planId $extraSeats');

  @override
  Future<void> addExtraSeats(String libraryId, int seats, String note) async =>
      calls.add('extra $libraryId $seats $note');

  @override
  Future<void> recordOfflinePayment(String libraryId, PaymentIntent intent, {double? amount, String? note}) async =>
      calls.add(
        'offline $libraryId ${intent.type.value} ${intent.planId} ${intent.months} ${intent.seats} $amount $note',
      );

  @override
  Future<void> setAdminPermissions(String adminId, AdminPermissions permissions) async =>
      calls.add('permissions $adminId ${permissions.toJson()}');

  @override
  Future<void> updateLibrary(String libraryId, {required String name, required String address, String? note}) async =>
      calls.add('edit $libraryId $name / $note');

  @override
  Future<int> messageOwners(List<String> libraryIds, String title, String body) async {
    calls.add('message ${libraryIds.join(',')} $title: $body');
    return libraryIds.length;
  }

  @override
  Future<String> addAdmin(String mobile, String name, {AdminPermissions? permissions}) async {
    calls.add('add $mobile $name');
    return 'a3';
  }

  @override
  Future<void> removeAdmin(String adminId) async => calls.add('remove $adminId');
}

/// Pumps [start] inside a router that records the admin pages it opens.
Future<(FakeAdminRepository, List<String>)> pumpAdmin(
  WidgetTester tester,
  Widget start, {
  ThemeMode mode = ThemeMode.light,
  double width = 400,
}) async {
  tester.view
    ..physicalSize = Size(width, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repository = FakeAdminRepository();
  final opened = <String>[];
  Widget record(GoRouterState state) {
    opened.add(state.uri.toString());
    return Scaffold(body: Text('Opened ${state.uri}'));
  }

  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => start),
      GoRoute(path: '/administration/libraries', builder: (context, state) => record(state)),
      GoRoute(path: '/administration/libraries/:id', builder: (context, state) => record(state)),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await baseOverrides(),
        administrationRepositoryProvider.overrideWithValue(repository),
        subscriptionHistoryProvider.overrideWith((ref, id) async => const <SubscriptionHistoryModel>[]),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        scaffoldMessengerKey: XLoaders.messengerKey,
        theme: XAppTheme.lightTheme,
        darkTheme: XAppTheme.darkTheme,
        themeMode: mode,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (repository, opened);
}

/// Lets a confirm dialog opened from an XAsyncButton appear (its spinner keeps turning, so it never settles).
Future<void> openDialog(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Taps the button in an open confirm dialog.
Future<void> confirm(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(label)));
  await tester.pumpAndSettle();
}

void main() {
  group('Library status and groups', () {
    test('a suspended library is not active even with time left', () {
      final s = libraries[3];
      expect(s.isSuspended, isTrue);
      expect(s.hasTimeLeft, isTrue);
      expect(s.isActive, isFalse);
      expect(s.statusLabel, 'Suspended');
      expect(libraries.map((l) => l.statusLabel), ['Paid', 'On trial', 'Expired', 'Suspended']);
    });

    test('groups used by the list filter and owner messages', () {
      List<String> ids(LibraryGroup g) => g.filter(libraries).map((l) => l.id).toList();
      expect(ids(LibraryGroup.all), ['paid', 'trial', 'old', 'stop']);
      expect(ids(LibraryGroup.endingSoon), ['trial']);
      expect(ids(LibraryGroup.trialEnding), ['trial']);
      expect(ids(LibraryGroup.expired), ['old']);
      expect(ids(LibraryGroup.suspended), ['stop']);
      expect(LibraryGroup.fromName('expired'), LibraryGroup.expired);
      expect(LibraryGroup.fromName(null), LibraryGroup.all);
    });

    test('owner app: a suspension reason makes the library inactive', () {
      Map<String, dynamic> row({String? reason, String? suspendedAt}) => {
        'id': 'l',
        'name': 'L',
        'is_trial': false,
        'access_until': inDays(30),
        'role': 'owner',
        'suspended_reason': reason,
        'suspended_at': suspendedAt,
      };
      expect(LibraryModel.fromJson(row()).isActive, isTrue);
      final suspended = LibraryModel.fromJson(row(reason: 'Payment dispute'));
      expect(suspended.isActive, isFalse);
      expect(suspended.hasTimeLeft, isTrue);
      expect(suspended.suspendedReason, 'Payment dispute');
      // Support view reads the table: suspended_at alone still counts.
      expect(LibraryModel.fromJson(row(suspendedAt: '2026-11-20T06:00:00Z')).suspendedReason, 'Suspended');
    });
  });

  group('Audit and revenue', () {
    test('audit entries have a title, a summary and a category', () {
      expect(audit.map((e) => e.title), [
        'Suspended the library',
        'Changed plan and seat limit',
        'Messaged owners',
        'Added an admin',
      ]);
      expect(audit.map((e) => e.summary), [
        'Reason: Payment dispute',
        'Basic plan · 70 seats',
        '"Hello" to 3 owners',
        'asha@gmail.com · Second admin',
      ]);
      expect(audit.map((e) => e.category), [
        AuditCategory.libraries,
        AuditCategory.libraries,
        AuditCategory.messages,
        AuditCategory.team,
      ]);
      expect(entry('plan_changed', {'plan': null, 'seat_limit': null}).summary, 'Plan kept · no limit');
    });

    test('revenue totals, this month against last, conversion', () {
      final r = revenue();
      expect(r.total, 1000);
      expect(r.paymentCount, 2);
      expect(r.thisMonth, 600);
      expect(r.monthChange, '+50%');
      expect(r.conversion, 50);
      expect(r.paymentsIn(r.months.last.month).map((p) => p.libraryId), ['paid']);
      expect(r.paymentsOf('Basic plan'), hasLength(2));
    });
  });

  group('Library page controls', () {
    Widget detail(String id) => AdminLibraryDetailScreen(libraryId: id);

    testWidgets('suspend: reason, confirm, saved', (tester) async {
      final (repository, _) = await pumpAdmin(tester, detail('paid'));
      await tester.scrollUntilVisible(find.text('Suspend library'), 200);
      await tester.tap(find.text('Suspend library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Payment pending'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspend library').last); // the sheet's button (the page's is behind it)
      await openDialog(tester);
      expect(find.text('Reason: Payment pending'), findsOneWidget);
      await confirm(tester, 'Suspend');
      expect(repository.calls, ['suspend paid Payment pending']);
    });

    testWidgets('a suspended library shows the reason and Reactivate', (tester) async {
      final (repository, _) = await pumpAdmin(tester, detail('stop'));
      expect(find.textContaining('Reason: Payment dispute'), findsOneWidget);
      expect(find.text('Suspended'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Reactivate library'), 200);
      await tester.tap(find.text('Reactivate library'));
      await openDialog(tester);
      await confirm(tester, 'Reactivate');
      expect(repository.calls, ['reactivate stop']);
    });

    testWidgets('plan and seats: the limit is included + extra seats', (tester) async {
      final (repository, _) = await pumpAdmin(tester, detail('paid'));
      await tester.scrollUntilVisible(find.text('Plan and seats'), 200);
      await tester.tap(find.text('Plan and seats'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Extra seats'), '12');
      await tester.pumpAndSettle();
      expect(find.textContaining('+ 12 extra = 62 seats'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['plan paid plan1 12']);
    });

    testWidgets('extra seats without payment and an offline payment', (tester) async {
      final (repository, _) = await pumpAdmin(tester, detail('paid'));
      await tester.scrollUntilVisible(find.text('Add extra seats'), 200);
      await tester.tap(find.text('Add extra seats'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Seats to add'), '3');
      await tester.enterText(find.widgetWithText(TextField, 'Reason / note (optional)'), 'Festival');
      await tester.tap(find.text('Add seats'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['extra paid 3 Festival']);

      await tester.tap(find.text('Offline payment'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Amount received'), '399');
      await tester.tap(find.text('Mark as paid'));
      await openDialog(tester);
      await confirm(tester, 'Mark as paid');
      expect(repository.calls.last, 'offline paid renewal plan1 1 null 399.0 ');
    });

    testWidgets('edit details saves the name and admin note; the note is shown', (tester) async {
      final (repository, _) = await pumpAdmin(tester, detail('paid'));
      await tester.scrollUntilVisible(find.text('Edit details and note'), 200);
      await tester.ensureVisible(find.text('Edit details and note'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit details and note'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Admin note (only admins see it)'), 'VIP customer');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['edit paid Library paid / VIP customer']);
    });

    testWidgets('message owner sends an in-app message to this library', (tester) async {
      final (repository, _) = await pumpAdmin(tester, detail('paid'));
      await tester.tap(find.text('Message owner'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Hello');
      await tester.enterText(find.widgetWithText(TextField, 'Message'), 'Your plan ends soon');
      await tester.pumpAndSettle();
      expect(find.text('Send on WhatsApp'), findsOneWidget);
      await tester.tap(find.text('Send in-app message'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['message paid Hello: Your plan ends soon']);
    });

    testWidgets('admin activity lists this library\'s actions', (tester) async {
      await pumpAdmin(tester, detail('paid'));
      await tester.scrollUntilVisible(find.text('Admin activity'), 300);
      await tester.pumpAndSettle();
      expect(find.text('Suspended the library'), findsOneWidget);
      expect(find.text('Changed plan and seat limit'), findsOneWidget);
      expect(find.text('Messaged owners'), findsNothing); // not about this library
    });
  });

  group('Administration screens', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final width in [320.0, 400.0]) {
        testWidgets('screens fit at ${width.toInt()} px (${mode.name})', (tester) async {
          for (final screen in <Widget>[
            const AdminRevenueScreen(),
            const AdminMessageOwnersScreen(),
            const AdminTeamScreen(),
            const AdminAuditLogScreen(),
            const AdminLibrariesScreen(),
            const AdminLibraryDetailScreen(libraryId: 'stop'),
          ]) {
            await pumpAdmin(tester, screen, mode: mode, width: width);
            expect(tester.takeException(), isNull, reason: '${screen.runtimeType}');
          }
        });
      }
    }

    testWidgets('revenue numbers open the libraries and payments behind them', (tester) async {
      final (_, opened) = await pumpAdmin(tester, const AdminRevenueScreen());
      expect(find.text('₹1,000'), findsOneWidget);
      expect(find.text('+50%'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);

      await tester.tap(find.text('Expired'));
      await tester.pumpAndSettle();
      expect(opened, ['/administration/libraries?group=expired']);
      GoRouter.of(tester.element(find.textContaining('Opened'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle();
      expect(find.text('1 payment · ₹600'), findsOneWidget);
      await tester.tap(find.text('Library paid'));
      await tester.pumpAndSettle();
      expect(opened.last, '/administration/libraries/paid');
    });

    testWidgets('a month bar opens that month\'s payments; a plan row its payments', (tester) async {
      await pumpAdmin(tester, const AdminRevenueScreen());
      await tester.tap(find.byKey(const ValueKey('bar_group_10')));
      await tester.pumpAndSettle();
      expect(find.text('1 payment · ₹400'), findsOneWidget);
      Navigator.of(tester.element(find.text('1 payment · ₹400'))).pop();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('2 paid  '), 200);
      await tester.tap(find.text('2 paid  '));
      await tester.pumpAndSettle();
      expect(find.text('2 payments · ₹1,000'), findsOneWidget);
    });

    testWidgets('library list opens filtered to a group', (tester) async {
      await pumpAdmin(tester, const AdminLibrariesScreen(group: LibraryGroup.suspended));
      expect(find.text('Library stop'), findsOneWidget);
      expect(find.text('Library paid'), findsNothing);
    });

    testWidgets('message owners: pick a group, confirm, sent to those libraries only', (tester) async {
      final (repository, _) = await pumpAdmin(tester, const AdminMessageOwnersScreen());
      expect(find.text('4 libraries · 3 owners'), findsOneWidget); // two libraries share an owner
      await tester.tap(find.text('Expired (1)'));
      await tester.pumpAndSettle();
      expect(find.text('1 library · 1 owner'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Come back');
      await tester.enterText(find.widgetWithText(TextField, 'Message'), 'Renew today');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send to 1 library'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['message old Come back: Renew today']);
    });

    testWidgets('message owners: a group of several libraries asks first', (tester) async {
      await pumpAdmin(tester, const AdminMessageOwnersScreen());
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Update');
      await tester.enterText(find.widgetWithText(TextField, 'Message'), 'New features');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Send to 4 libraries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send to 4 libraries'));
      await openDialog(tester);
      expect(find.text('Send to 4 libraries?'), findsOneWidget);
    });

    testWidgets('admin team: you cannot remove yourself; removing asks first; add validates', (tester) async {
      final (repository, _) = await pumpAdmin(tester, const AdminTeamScreen());
      expect(find.text('You'), findsOneWidget);
      expect(find.byTooltip('Remove'), findsOneWidget); // only the other admin
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      await confirm(tester, 'Remove');
      await tester.pumpAndSettle();
      expect(repository.calls, ['remove a2']);

      await tester.tap(find.text('Add admin'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add admin').last);
      await tester.pumpAndSettle();
      expect(repository.calls, hasLength(1)); // empty form refused
      await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Meena');
      expect(find.text('+91 98765 00001'), findsOneWidget); // admins are shown by mobile number
      await tester.enterText(find.byKey(const ValueKey('admin_mobile')), '12345');
      await tester.tap(find.text('Add admin').last);
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid 10-digit mobile number.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('admin_mobile')), '9123456789');
      await tester.tap(find.text('Add admin').last);
      await openDialog(tester);
      expect(find.textContaining('+91 9123456789'), findsOneWidget);
      await confirm(tester, 'Add');
      expect(repository.calls.last, 'add 9123456789 Meena');
    });

    testWidgets('audit log filters by group and opens the library', (tester) async {
      final (_, opened) = await pumpAdmin(tester, const AdminAuditLogScreen());
      expect(find.text('Suspended the library'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Team'),
        120,
        scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Team'));
      await tester.pumpAndSettle();
      expect(find.text('Added an admin'), findsOneWidget);
      expect(find.text('Suspended the library'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('All'),
        -120,
        scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspended the library'));
      await tester.pumpAndSettle();
      expect(opened, ['/administration/libraries/paid']);
    });
  });

  test('activity log keeps before and after values', () {
    final e = AdminAuditEntry.fromJson({
      'id': 'x',
      'admin_name': 'Admin Ravi',
      'action': 'setting_changed',
      'details': {'setting': 'device_limit'},
      'before': {'device_limit': '3'},
      'after': {'device_limit': '2'},
      'created_at': '2026-11-22T06:30:00Z',
    });
    expect(e.title, 'Changed a setting');
    expect(e.summary, 'device_limit: 3 → 2');
    expect(e.changes, ['device_limit: 3 → 2']);
    expect(AuditCategory.of('extra_seats_added'), AuditCategory.subscriptions);
  });

  testWidgets("team: each member's permissions can be changed", (tester) async {
    final (repository, _) = await pumpAdmin(tester, const AdminTeamScreen());
    final chips = find.byKey(const ValueKey('permissions_a2'));
    await tester.tap(find.descendant(of: chips, matching: find.text('Settings')));
    await tester.pumpAndSettle();
    expect(repository.calls.single, startsWith('permissions a2 '));
    expect(repository.calls.single, contains('settings: true'));
  });

  testWidgets('owner of a suspended library sees the reason, not the plans', (tester) async {
    final library = LibraryModel.fromJson({
      'id': 'l',
      'name': 'Shiv Library',
      'is_trial': false,
      'access_until': inDays(30),
      'role': LibraryRole.owner.value,
      'suspended_reason': 'Payment dispute',
    });
    await pumpScreen(tester, const ReactivateScreen(), [
      ...await baseOverrides(),
      currentLibraryProvider.overrideWithValue(library),
      myLibrariesProvider.overrideWith((ref) async => [library]),
    ]);
    expect(find.text('This library is suspended. Contact support.'), findsOneWidget);
    expect(find.text('Reason: Payment dispute'), findsOneWidget);
    expect(find.text('Reactivate'), findsNothing);
    expect(find.text('Check again'), findsOneWidget);
  });
}
