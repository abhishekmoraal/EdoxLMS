import 'package:edoxlms/data/repositories/administration/administration_repository.dart';
import 'package:edoxlms/features/administration/models/admin_models.dart';
import 'package:edoxlms/features/administration/screens/libraries/widgets/plan_dates_sheet.dart';
import 'package:edoxlms/features/administration/screens/settings/admin_settings.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/subscription/controllers/subscription_controller.dart';
import 'package:edoxlms/features/subscription/models/plan_models.dart';
import 'package:edoxlms/features/subscription/screens/widgets/subscription_history.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

/// IST wall-clock time as a real instant.
DateTime ist(int y, int m, int d, [int h = 12]) =>
    DateTime.utc(y, m, d, h).subtract(const Duration(hours: 5, minutes: 30));

AdminLibraryModel library({required DateTime accessUntil}) => AdminLibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Shiv Library',
  'is_trial': true,
  'access_until': accessUntil.toUtc().toIso8601String(),
  'created_at': '2026-11-01T05:00:00Z',
});

class FakeAdministrationRepository extends AdministrationRepository {
  FakeAdministrationRepository() : super(testSupabaseClient());

  final saved = <Map<String, Object?>>[];
  final settings = {'daily_summary_template': 'Today: {today_earning}', 'free_trial_days': '30'};

  @override
  Future<Map<String, dynamic>> setPlanDates(
    String libraryId, {
    required DateTime start,
    required DateTime end,
    String? note,
  }) async {
    saved.add({'start': XPlanDates.format(start), 'end': XPlanDates.format(end), 'note': note});
    return {'end_date': end.toIso8601String()};
  }

  @override
  Future<String> fetchSetting(String key) async => settings[key] ?? '';

  @override
  Future<void> setTrialDays(int days) async => settings['free_trial_days'] = '$days';

  final savedSettings = <Map<String, String>>[];

  @override
  Future<Map<String, String>> fetchSettings() async => Map.of(settings);

  @override
  Future<void> saveSettings(Map<String, String> values) async {
    savedSettings.add(values);
    settings.addAll(values);
  }
}

final history = [
  SubscriptionHistoryModel.fromJson({
    'type': 'manual',
    'duration_label': '+1 month',
    'start_date': '2026-12-21T05:00:00Z',
    'end_date': '2027-01-21T05:00:00Z',
    'amount': 0,
    'note': 'Festival offer',
    'done_by': 'Admin Asha',
    'created_at': '2026-11-21T06:30:00Z',
  }),
  SubscriptionHistoryModel.fromJson({
    'type': 'paid',
    'duration_label': '+1 month',
    'start_date': '2026-11-21T05:00:00Z',
    'end_date': '2026-12-21T05:00:00Z',
    'amount': 189,
    'done_by': 'Razorpay',
    'created_at': '2026-11-21T05:00:00Z',
  }),
  SubscriptionHistoryModel.fromJson({
    'type': 'trial',
    'duration_label': '+30 days',
    'start_date': '2026-11-01T05:00:00Z',
    'end_date': '2026-12-01T05:00:00Z',
    'amount': 0,
    'created_at': '2026-11-01T05:00:00Z',
  }),
];

void main() {
  group('Extension rule (same as the server)', () {
    test('plan dates: months clamp like the database, days, labels', () {
      expect(XPlanDates.format(XPlanDates.addMonths(DateTime(2026, 12, 21), 1)), '21-01-2027');
      expect(XPlanDates.format(XPlanDates.addMonths(DateTime(2027, 1, 31), 1)), '28-02-2027');
      expect(XPlanDates.format(XPlanDates.addMonths(DateTime(2027, 3, 31), -1)), '28-02-2027');
      expect(XPlanDates.format(XPlanDates.addDays(DateTime(2026, 12, 28), 7)), '04-01-2027');
      expect(XPlanDates.format(XPlanDates.addDays(DateTime(2027, 1, 4), -7)), '28-12-2026');
      expect(XPlanDates.daysBetween(DateTime(2026, 12, 21), DateTime(2027, 1, 21)), 31);
      expect(XPlanDates.change(7), '+7 days');
      expect(XPlanDates.change(-1), '−1 day');
      expect(XPlanDates.change(0), 'No change');
      expect(XPlanDates.istDay(ist(2026, 12, 21, 23)), DateTime(2026, 12, 21));
    });

    test('history labels: Trial / Paid / Manual Extension, ₹ or Free', () {
      expect(history.map((h) => h.typeLabel), ['Manual Extension', 'Paid', 'Trial']);
      expect(history.map((h) => h.amountLabel), ['Free', '₹189', 'Free']);
    });
  });

  group('Screens', () {
    testWidgets('Subscription History lists every entry, newest first, with dd-MM-yyyy dates', (tester) async {
      tester.view
        ..physicalSize = const Size(500, 1600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpScreen(
        tester,
        const Scaffold(
          body: SingleChildScrollView(child: XSubscriptionHistory(libraryId: 'lib1')),
        ),
        [...await baseOverrides(), subscriptionHistoryProvider('lib1').overrideWith((ref) async => history)],
      );
      final labels = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).whereType<String>().toList();
      expect(labels.indexOf('Manual Extension'), lessThan(labels.indexOf('Paid')));
      expect(labels.indexOf('Paid'), lessThan(labels.indexOf('Trial')));
      expect(find.text('Start: 21-12-2026 → End: 21-01-2027'), findsOneWidget);
      expect(find.text('Note: Festival offer'), findsOneWidget);
      expect(find.text('By Admin Asha · 21-11-2026, 12:00 PM'), findsOneWidget);
      expect(find.text('By Razorpay · 21-11-2026, 10:30 AM'), findsOneWidget);
      expect(find.text('₹189'), findsOneWidget);
      expect(find.text('Free'), findsNWidgets(2));
    });

    Future<FakeAdministrationRepository> openPlanDates(WidgetTester tester, DateTime end) async {
      tester.view
        ..physicalSize = const Size(500, 1800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeAdministrationRepository();
      await pumpScreen(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => XPlanDatesSheet.show(context, library(accessUntil: end)),
              child: const Text('open'),
            ),
          ),
        ),
        [...await baseOverrides(), administrationRepositoryProvider.overrideWithValue(repository)],
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return repository;
    }

    testWidgets('Change plan dates: current plan, extend +1 month with preview, then save', (tester) async {
      final end = DateTime.now().add(const Duration(days: 20));
      final repository = await openPlanDates(tester, end);
      final oldEnd = XPlanDates.istDay(end);

      expect(find.text('Free trial'), findsOneWidget);
      expect(find.text('20'), findsOneWidget); // days left
      for (final option in ['+7 days', '+1 month', '+2 months', '−7 days', '−1 month']) {
        expect(find.text(option), findsOneWidget, reason: option);
      }
      ElevatedButton save() => tester.widget<ElevatedButton>(
        find.descendant(of: find.byKey(const ValueKey('plan_dates_save')), matching: find.byType(ElevatedButton)),
      );
      expect(save().onPressed, isNull); // nothing changed yet

      await tester.tap(find.text('+1 month'));
      await tester.pump();
      final newEnd = XPlanDates.addMonths(oldEnd, 1);
      final days = XPlanDates.daysBetween(oldEnd, newEnd);
      expect(
        find.text('End: ${XPlanDates.format(oldEnd)} → ${XPlanDates.format(newEnd)} (+$days days)'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), 'Festival offer');
      await tester.tap(find.byKey(const ValueKey('plan_dates_save')));
      await tester.pumpAndSettle();
      expect(repository.saved.single['end'], XPlanDates.format(newEnd));
      expect(repository.saved.single['note'], 'Festival offer');
    });

    testWidgets('reduce by custom days into the past warns first', (tester) async {
      final end = DateTime.now().add(const Duration(days: 3));
      final repository = await openPlanDates(tester, end);
      await tester.tap(find.byKey(const ValueKey('plan_reduce_days')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('custom_days')), '10');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('(−10 days)'), findsOneWidget);
      expect(find.text('This end date is in the past: the library loses normal access at once.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('plan_dates_save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('End date is in the past'), findsOneWidget);
      await tester.tap(find.text('Save anyway'));
      await tester.pumpAndSettle();
      expect(repository.saved.single['end'], XPlanDates.format(XPlanDates.addDays(XPlanDates.istDay(end), -10)));
    });

    testWidgets('Administration Settings: Authentication toggles ask before saving', (tester) async {
      tester.view
        ..physicalSize = const Size(500, 5000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeAdministrationRepository();
      await pumpScreen(tester, const AdminSettingsScreen(), [
        ...await baseOverrides(),
        administrationRepositoryProvider.overrideWithValue(repository),
        myRolesProvider.overrideWith(
          (ref) async => const UserRoles(isAdmin: true, permissions: AdminPermissions(settings: true)),
        ),
      ]);
      expect(find.text('Authentication'), findsOneWidget);
      expect(find.text('Require email verification on sign up'), findsOneWidget);
      expect(find.text('Show Google Sign-In'), findsOneWidget);
      SwitchListTile toggle(String key) => tester.widget<SwitchListTile>(find.byKey(ValueKey('setting_$key')));
      expect(toggle('auth_require_email_verification').value, isTrue); // defaults
      expect(toggle('auth_show_google').value, isFalse);

      await tester.tap(find.byKey(const ValueKey('setting_auth_show_google')));
      await tester.pump();
      await tester.tap(find.text('Save settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Change sign-in settings?'), findsOneWidget);
      expect(find.textContaining('Show Google Sign-In: On'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repository.savedSettings, isEmpty);

      await tester.tap(find.text('Save settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Save')));
      await tester.pumpAndSettle();
      expect(repository.savedSettings.single, {'auth_show_google': 'true'});
    });

    testWidgets('Administration Settings > Login: OTP switches (off by default) need MSG91 and ask before saving', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(500, 5000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeAdministrationRepository();
      final auth = FakeAuthenticationRepository()..otpReady = false;
      await pumpScreen(tester, const AdminSettingsScreen(), [
        ...await baseOverrides(auth: auth),
        administrationRepositoryProvider.overrideWithValue(repository),
        myRolesProvider.overrideWith(
          (ref) async => const UserRoles(isAdmin: true, permissions: AdminPermissions(settings: true)),
        ),
      ]);
      expect(find.text('Login'), findsOneWidget);
      SwitchListTile toggle(String key) => tester.widget<SwitchListTile>(find.byKey(ValueKey('setting_$key')));
      expect(toggle('auth_otp_signup').value, isFalse);
      expect(toggle('auth_otp_signin').value, isFalse);

      // MSG91 is not set up: refused, nothing saved.
      await tester.tap(find.byKey(const ValueKey('setting_auth_otp_signin')));
      await tester.pump();
      await tester.tap(find.text('Save settings'));
      await tester.pumpAndSettle();
      expect(find.text('Change sign-in settings?'), findsNothing);
      expect(repository.savedSettings, isEmpty);

      // Set up: confirm, then saved.
      auth.otpReady = true;
      await tester.tap(find.text('Save settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Require OTP on sign in: On'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Save')));
      await tester.pumpAndSettle();
      expect(repository.savedSettings.single, {'auth_otp_signin': 'true'});
    });

    testWidgets('Administration Settings: only changed values are saved (trial days, Android payment mode)', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(500, 5000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeAdministrationRepository();
      await pumpScreen(tester, const AdminSettingsScreen(), [
        ...await baseOverrides(),
        administrationRepositoryProvider.overrideWithValue(repository),
        myRolesProvider.overrideWith((ref) async => const UserRoles(isAdmin: true, permissions: AdminPermissions.all)),
      ]);
      expect(find.byKey(const ValueKey('setting_free_trial_days')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('setting_free_trial_days')), '14');
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('setting_payment_mode_android')),
          matching: find.text('Payment on web'),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Save settings'));
      await tester.pumpAndSettle();
      expect(repository.savedSettings.single, {'free_trial_days': '14', 'payment_mode_android': 'web'});
    });

    testWidgets('Administration Settings: without the Settings permission nothing can be saved (fits 320 px)', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(320, 5000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpScreen(tester, const AdminSettingsScreen(), [
        ...await baseOverrides(),
        administrationRepositoryProvider.overrideWithValue(FakeAdministrationRepository()),
        myRolesProvider.overrideWith((ref) async => const UserRoles(isAdmin: true)),
      ]);
      expect(find.textContaining('no "Settings" permission'), findsOneWidget);
      final save = tester.widget<ElevatedButton>(
        find.ancestor(of: find.text('Save settings'), matching: find.byType(ElevatedButton)),
      );
      expect(save.onPressed, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
