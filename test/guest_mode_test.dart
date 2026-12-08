import 'package:edoxlms/app.dart';
import 'package:edoxlms/data/repositories/guest/demo_data.dart';
import 'package:edoxlms/data/repositories/guest/guest_backend.dart';
import 'package:edoxlms/data/repositories/guest/guest_mode.dart';
import 'package:edoxlms/features/attendance/models/attendance_models.dart';
import 'package:edoxlms/features/dashboard/models/dashboard_models.dart';
import 'package:edoxlms/features/expenses/models/expense_models.dart';
import 'package:edoxlms/features/insights/models/insights_report.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/library/models/staff_member_model.dart';
import 'package:edoxlms/features/members/models/member_model.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/features/subscription/models/plan_models.dart';
import 'package:edoxlms/features/subscription/models/subscription_models.dart';
import 'package:edoxlms/utils/constants/enums.dart';
import 'package:edoxlms/utils/exceptions/exception_handler.dart';
import 'package:edoxlms/utils/guest/guest.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/test_app.dart';

SupabaseClient guestClient(XDemoData data) => SupabaseClient(
  'http://localhost:54321',
  'test-publishable-key',
  httpClient: XGuestBackend(data),
  authOptions: const AuthClientOptions(autoRefreshToken: false),
);

/// The real Supabase client's network, recorded (every request fails, like being offline).
class RecordingClient extends http.BaseClient {
  final requests = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add('${request.method} ${request.url.path}');
    return http.StreamedResponse(Stream.value('{}'.codeUnits), 503, request: request);
  }
}

Future<void> pumpGuestApp(WidgetTester tester, {double width = 420, RecordingClient? network}) async {
  tester.view
    ..physicalSize = Size(width, 2000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final supabase = network == null
      ? null
      : SupabaseClient(
          'http://localhost:54321',
          'test-publishable-key',
          httpClient: network,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
  await tester.pumpWidget(
    ProviderScope(
      overrides: await baseOverrides(supabase: supabase),
      child: const App(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final today = DateTime(2026, 12, 4);
  final data = XDemoData.build(today: today);

  group('Demo data', () {
    test('every row parses with the app models', () {
      final members = data.tables['members']!.map(MemberModel.fromJson).toList();
      expect(members, hasLength(12));
      expect(members.first.placeLabel, contains('A1'));
      expect(members.map((m) => m.status).toSet(), containsAll(MemberStatus.values)); // active, expiring, expired
      data.tables['shifts']!.map(ShiftModel.fromJson).toList();
      data.tables['seats']!.map(SeatModel.fromJson).toList();
      data.tables['member_shifts']!.map(SeatAssignment.fromJson).toList();
      data.tables['payments']!.map(PaymentModel.fromJson).toList();
      data.tables['attendance']!.map(AttendanceRecord.fromJson).toList();
      data.tables['expenses']!.map(ExpenseModel.fromJson).toList();
      data.tables['salary_staff']!.map(SalaryStaffModel.fromJson).toList();
      data.tables['library_staff']!.map(StaffMemberModel.fromJson).toList();
      data.tables['subscription_plans']!.map(SubscriptionPlanModel.fromJson).toList();
      LibrarySubscriptionModel.fromJson(data.tables['library_subscriptions']!.single);
      final library = LibraryModel.fromJson(XDemoData.libraryJson(today));
      expect(library.name, 'Demo Library');
      expect(library.isOwner, isTrue);
      final dashboard = DashboardSummary.fromJson((data.rpc('library_dashboard', {}) as Map).cast<String, dynamic>());
      expect(dashboard.totalMembers, 12);
      expect(dashboard.totalSeats, 30);
      final report = InsightsReport.fromJson((data.rpc('library_insights_report', {}) as Map).cast<String, dynamic>());
      expect(report.current.income, greaterThan(0));
    });

    test('every demo id is marked as demo (never a real id)', () {
      for (final rows in data.tables.values) {
        for (final row in rows) {
          final id = (row['id'] ?? row['library_id'] ?? row['member_id']) as String;
          expect(XDemoData.isDemoId(id), isTrue, reason: id);
        }
      }
    });
  });

  group('Guest backend (nothing leaves the device)', () {
    final client = guestClient(data);

    test('reads come from the demo data, with the filters the app uses', () async {
      final members = await client
          .from('members')
          .select()
          .eq('library_id', XDemoData.libraryId)
          .isFilter('deleted_at', null);
      expect(members, hasLength(12));
      final one = await client.from('members').select().eq('id', 'demo-member-3').single();
      expect(one['full_name'], 'Rohan Kumar');
      final none = await client.from('library_subscriptions').select().eq('library_id', 'other').maybeSingle();
      expect(none, isNull);
      final withLocker = await client.from('members').select().not('locker_id', 'is', null);
      expect(withLocker, hasLength(4));
      final girls = await client
          .from('seats')
          .select()
          .eq('series', 'Girls')
          .order('number', ascending: false)
          .limit(2);
      expect(girls.map((s) => s['label']), ['Girls-10', 'Girls-9']);
      final unknown = await client.from('backups').select();
      expect(unknown, isEmpty);
      final libraries = await client.rpc('my_libraries') as List;
      expect((libraries.single as Map)['name'], 'Demo Library');
    });

    test('anything that saves or changes data is refused with GUEST_MODE', () async {
      Future<Object?> caught(Future<Object?> Function() call) async {
        try {
          await call();
          return null;
        } catch (e) {
          return e;
        }
      }

      final attempts = [
        await caught(() => client.from('lockers').insert({'label': 'L9'})),
        await caught(() => client.from('members').update({'notes': 'x'}).eq('id', 'demo-member-1')),
        await caught(() => client.from('expenses').delete().eq('id', 'demo-exp-1')),
        await caught(() => client.rpc('add_member', params: {'p_library': XDemoData.libraryId})),
        await caught(() => client.rpc('library_report')), // export
        await caught(() => client.functions.invoke('create_order')),
      ];
      for (final e in attempts) {
        expect(e, isNotNull);
        expect(XGuest.isGuestError(e!), isTrue, reason: '$e');
      }
    });

    test('the refusal becomes "Create your account to do this" (and asks for the sheet)', () async {
      var asked = 0;
      XGuest.onAccountNeeded = () => asked++;
      addTearDown(() => XGuest.onAccountNeeded = null);
      try {
        await client.rpc('add_seats');
      } catch (e) {
        expect(XExceptionHandler.message(e), XGuest.message);
      }
      await Future<void>.delayed(Duration.zero);
      expect(asked, 1);
    });
  });

  test('the screen to come back to after sign in never keeps a demo id', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final back = container.read(guestReturnProvider.notifier);
    back.remember('/manage/members/demo-member-3/edit');
    expect(container.read(guestReturnProvider), '/manage/members');
    back.remember('/manage/seats');
    expect(container.read(guestReturnProvider), '/manage/seats');
  });

  group('The app in Guest mode', () {
    testWidgets('opens straight on Home with the demo library and the banner', (tester) async {
      await pumpGuestApp(tester);
      expect(find.byKey(const ValueKey('guest_banner')), findsOneWidget);
      expect(find.text('Demo Library'), findsWidgets);
      expect(find.text('Welcome to EDOX Library'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every tab opens with sample data', (tester) async {
      await pumpGuestApp(tester, width: 1000);
      final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig! as dynamic;
      for (final (page, sample) in [
        ('/manage/members', 'Aarav Sharma'),
        ('/manage/seats', 'Girls'),
        ('/insights', 'Insights'),
        ('/expenses', 'Expenses'),
        ('/notifications', 'Daily summary'),
        ('/settings', 'You are in Guest mode'),
      ]) {
        router.go(page);
        await tester.pumpAndSettle();
        expect(find.textContaining(sample), findsWidgets, reason: page);
        // The banner is on the main tabs (Notifications is a page of its own, with a back arrow).
        if (page != '/notifications') {
          expect(find.byKey(const ValueKey('guest_banner')), findsOneWidget, reason: page);
        }
        expect(tester.takeException(), isNull, reason: page);
      }
    });

    testWidgets('a save asks to create an account; Sign up opens Create your ID', (tester) async {
      await pumpGuestApp(tester);
      final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig! as dynamic;
      router.go('/manage/members');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('member_delete_demo-member-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Bin'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('guest_sheet')), findsOneWidget);
      expect(find.text('Create your account to do this'), findsOneWidget);
      expect(find.text('Could not delete'), findsNothing); // no error, the sheet instead
      expect(find.byKey(const ValueKey('member_card_demo-member-1')), findsOneWidget); // nothing was removed

      await tester.tap(find.byKey(const ValueKey('guest_sign_up')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mobile_sign_up')), findsOneWidget);
    });

    testWidgets('Settings: Create account / Sign in, no Switch and no Sign out', (tester) async {
      await pumpGuestApp(tester);
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('guest_settings')), findsOneWidget);
      expect(find.byKey(const ValueKey('switch_role')), findsNothing);
      expect(find.byKey(const ValueKey('change_password')), findsNothing);
      expect(find.text('Sign out'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('guest_create_account')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mobile_sign_up')), findsOneWidget);
    });
  });

  testWidgets('nothing is sent to Supabase in Guest mode, except reading the public app settings', (tester) async {
    final network = RecordingClient();
    await pumpGuestApp(tester, width: 1000, network: network);
    final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig! as dynamic;
    for (final page in ['/manage/members', '/manage/seats', '/manage/lockers', '/insights', '/expenses', '/settings']) {
      router.go(page);
      await tester.pumpAndSettle();
    }
    // A save: refused on the device.
    router.go('/manage/members');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('member_delete_demo-member-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to Bin'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('guest_sheet')), findsOneWidget);

    expect(network.requests, isNotEmpty); // the settings (Google button, email verification) are read
    expect(network.requests.toSet(), {'POST /rest/v1/rpc/get_app_config'});
  });
}
