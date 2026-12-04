import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:edoxlms/data/repositories/administration/administration_repository.dart';
import 'package:edoxlms/data/repositories/library/library_repository.dart';
import 'package:edoxlms/features/administration/models/admin_control_models.dart';
import 'package:edoxlms/features/administration/models/admin_models.dart';
import 'package:edoxlms/features/administration/screens/backup/admin_backup.dart';
import 'package:edoxlms/features/administration/screens/libraries/widgets/delete_library_sheet.dart';
import 'package:edoxlms/features/authentication/controllers/auth_controller.dart';
import 'package:edoxlms/features/authentication/models/user_roles.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/library/screens/onboarding/onboarding.dart';
import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/utils/device/location_helper.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';

import 'helpers/test_app.dart';

LibraryModel newLibrary() => LibraryModel.fromJson({
  'id': 'new1',
  'name': 'Shiv Library',
  'address': 'Main Road, Patna',
  'is_trial': true,
  'access_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
  'role': 'owner',
});

class FakeLibraryRepository extends LibraryRepository {
  FakeLibraryRepository() : super(testSupabaseClient());

  final created = <Map<String, Object?>>[];
  final libraries = <LibraryModel>[];

  @override
  Future<List<LibraryModel>> fetchMyLibraries() async => List.of(libraries);

  @override
  Future<String> createLibrary({
    required String ownerName,
    required String name,
    required String address,
    String? location,
    double? latitude,
    double? longitude,
  }) async {
    created.add({'name': name, 'owner': ownerName, 'lat': latitude, 'lng': longitude});
    libraries.add(newLibrary());
    return 'new1';
  }

  final updated = <Map<String, Object?>>[];

  @override
  Future<void> updateLibrary(
    String libraryId, {
    required String name,
    required String address,
    String? location,
    int? reminderDaysBefore,
    double? latitude,
    double? longitude,
  }) async {
    updated.add({'id': libraryId, 'name': name, 'address': address, 'lat': latitude, 'lng': longitude});
  }
}

class FakeBackupRepository extends AdministrationRepository {
  FakeBackupRepository() : super(testSupabaseClient());

  final calls = <String>[];

  @override
  Future<BackupStatus> fetchBackupStatus() async => const BackupStatus();

  @override
  Future<List<BackupEntry>> fetchBackups({int limit = 60}) async => [
    BackupEntry.fromJson({
      'id': 'b1',
      'kind': 'nightly',
      'status': 'done',
      'size_bytes': 2516582,
      'created_at': '2026-11-26T21:30:00Z',
    }),
    BackupEntry.fromJson({
      'id': 'b2',
      'kind': 'nightly',
      'status': 'skipped',
      'error': 'Google Drive is not connected',
      'created_at': '2026-11-25T21:30:00Z',
    }),
  ];

  @override
  Future<Uint8List> downloadBackup() async => Uint8List(0);

  @override
  Future<String> driveConnectUrl() async {
    calls.add('connect');
    return 'https://accounts.google.com/o/oauth2/v2/auth?x=1';
  }

  @override
  Future<Map<String, dynamic>> deleteLibrary(String libraryId, String confirmName) async {
    calls.add('delete $libraryId $confirmName');
    return {'deleted': true, 'members': 12, 'payments': 30};
  }
}

void main() {
  group('Library setup steps', () {
    const here = XGpsPoint(25.6, 85.1, accuracyM: 8);

    /// [reader]: the device location (default: [here] at once).
    Future<(FakeLibraryRepository, ProviderContainer, GoRouter)> pumpSetup(
      WidgetTester tester, {
      Future<XGpsPoint> Function()? reader,
      Map<String, Object> storage = const {},
    }) async {
      tester.view
        ..physicalSize = const Size(420, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeLibraryRepository();
      final router = GoRouter(
        initialLocation: '/onboarding',
        routes: [
          GoRoute(path: '/onboarding', builder: (context, state) => const OnboardingScreen()),
          GoRoute(
            path: '/home',
            builder: (context, state) => const Scaffold(body: Text('HOME')),
          ),
          GoRoute(
            path: '/other',
            builder: (context, state) => const Scaffold(body: Text('OTHER')),
          ),
        ],
      );
      addTearDown(router.dispose);
      final List<Override> overrides = [
        ...await baseOverrides(),
        currentUserIdProvider.overrideWithValue('u1'),
        myRolesProvider.overrideWith((ref) async => UserRoles.none),
        libraryRepositoryProvider.overrideWithValue(repository),
        locationReaderProvider.overrideWithValue(reader ?? () async => here),
        allShiftsProvider.overrideWith(
          (ref) async => [
            ShiftModel.fromJson({
              'id': 's1',
              'type': 'morning',
              'name': 'Morning',
              'start_time': '07:00:00',
              'end_time': '14:00:00',
              'default_fee': 500,
              'enabled': true,
            }),
          ],
        ),
      ];
      // A saved draft (from an earlier visit) on this device.
      if (storage.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        for (final e in storage.entries) {
          await prefs.setString(e.key, e.value as String);
        }
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp.router(scaffoldMessengerKey: XLoaders.messengerKey, routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return (repository, ProviderScope.containerOf(tester.element(find.byType(OnboardingScreen))), router);
    }

    Future<void> fillDetails(WidgetTester tester) async {
      await tester.enterText(find.byKey(const ValueKey('onboarding_owner')), 'Priya');
      await tester.enterText(find.byKey(const ValueKey('onboarding_name')), 'Shiv Library');
      await tester.enterText(find.byKey(const ValueKey('onboarding_address')), 'Main Road, Patna');
      await tester.enterText(find.byKey(const ValueKey('onboarding_location')), 'Boring Road');
      await tester.pump();
    }

    String text(WidgetTester tester, String key) =>
        tester.widget<TextFormField>(find.byKey(ValueKey(key))).controller!.text;

    ElevatedButton nextButton(WidgetTester tester) => tester.widget<ElevatedButton>(
      find.descendant(of: find.byKey(const ValueKey('onboarding_next')), matching: find.byType(ElevatedButton)),
    );

    testWidgets('Next only with a captured location; it is shown read-only with accuracy and Recapture', (
      tester,
    ) async {
      await pumpSetup(tester);
      await fillDetails(tester);
      expect(nextButton(tester).onPressed, isNull);
      expect(find.text('Capture the library location to continue.'), findsOneWidget);
      // No typing coordinates by hand.
      expect(find.widgetWithText(TextFormField, 'Latitude'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('use_current_location')));
      await tester.pumpAndSettle();
      expect(find.text('Location captured'), findsOneWidget);
      expect(find.text('25.600000'), findsOneWidget);
      expect(find.text('85.100000'), findsOneWidget);
      expect(find.text('±8 m'), findsOneWidget);
      expect(find.byKey(const ValueKey('recapture_location')), findsOneWidget);
      expect(nextButton(tester).onPressed, isNotNull);
    });

    testWidgets('Step 1 → Next → Back: every field and the location are still there; Next again edits, Finish', (
      tester,
    ) async {
      final (repository, container, _) = await pumpSetup(tester);
      await fillDetails(tester);
      await tester.tap(find.byKey(const ValueKey('use_current_location')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('onboarding_next')));
      await tester.pumpAndSettle();
      expect(repository.created.single, {'name': 'Shiv Library', 'owner': 'Priya', 'lat': 25.6, 'lng': 85.1});
      expect(find.byKey(const ValueKey('onboarding_finish')), findsOneWidget);
      expect(find.text('Morning'), findsWidgets);

      // Back (button) → details still filled, location still captured.
      await tester.ensureVisible(find.byKey(const ValueKey('onboarding_back')));
      await tester.tap(find.byKey(const ValueKey('onboarding_back')));
      await tester.pumpAndSettle();
      expect(text(tester, 'onboarding_name'), 'Shiv Library');
      expect(text(tester, 'onboarding_address'), 'Main Road, Patna');
      expect(text(tester, 'onboarding_location'), 'Boring Road');
      expect(find.text('25.600000'), findsOneWidget);

      // Change the name, Next again: the library is updated, not created twice; the shifts are still there.
      await tester.enterText(find.byKey(const ValueKey('onboarding_name')), 'Shiv Library Patna');
      await tester.tap(find.byKey(const ValueKey('onboarding_next')));
      await tester.pumpAndSettle();
      expect(repository.created, hasLength(1));
      expect(repository.updated.single['name'], 'Shiv Library Patna');
      expect(find.text('Morning'), findsWidgets);

      // System back on the Shifts step returns to the details (it does not leave the setup).
      final popped = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(popped, isTrue);
      expect(find.byKey(const ValueKey('onboarding_name')), findsOneWidget);
      expect(container.read(onboardingProvider).step, 0);
      await tester.tap(find.byKey(const ValueKey('onboarding_next')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('onboarding_finish')));
      await tester.tap(find.byKey(const ValueKey('onboarding_finish')));
      await tester.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
      expect(container.read(onboardingLibraryProvider), isNull);
      expect(container.read(onboardingProvider).libraryName, isEmpty);
    });

    testWidgets('leaving the screen and coming back keeps everything (the data is not in the screen)', (tester) async {
      final (_, container, router) = await pumpSetup(tester);
      await fillDetails(tester);
      await tester.tap(find.byKey(const ValueKey('use_current_location')));
      await tester.pumpAndSettle();
      router.go('/other');
      await tester.pumpAndSettle();
      expect(find.text('OTHER'), findsOneWidget);
      router.go('/onboarding');
      await tester.pumpAndSettle();
      expect(text(tester, 'onboarding_name'), 'Shiv Library');
      expect(text(tester, 'onboarding_owner'), 'Priya');
      expect(find.text('25.600000'), findsOneWidget);
      expect(container.read(onboardingProvider).point, here);
    });

    testWidgets('a saved draft on this device comes back after closing the app (same account only)', (tester) async {
      await pumpSetup(
        tester,
        storage: {
          OnboardingController.storageKey: jsonEncode({
            'user': 'u1',
            'draft': {
              'owner': 'Priya',
              'name': 'Draft Library',
              'address': 'Station Road',
              'location': 'Patna',
              'point': {'lat': 25.5, 'lng': 85.2, 'acc': 12},
            },
          }),
        },
      );
      expect(text(tester, 'onboarding_name'), 'Draft Library');
      expect(text(tester, 'onboarding_address'), 'Station Road');
      expect(find.text('25.500000'), findsOneWidget);
      expect(nextButton(tester).onPressed, isNotNull);
    });

    testWidgets('a draft of another account is not shown', (tester) async {
      await pumpSetup(
        tester,
        storage: {
          OnboardingController.storageKey: jsonEncode({
            'user': 'someone-else',
            'draft': {'name': 'Not mine'},
          }),
        },
      );
      expect(text(tester, 'onboarding_name'), isEmpty);
    });

    testWidgets('permission refused, then allowed: Retry works; clear messages for each problem', (tester) async {
      var calls = 0;
      final problems = [XLocationProblem.denied, XLocationProblem.deniedForever, XLocationProblem.serviceOff];
      await pumpSetup(
        tester,
        reader: () async {
          if (calls < problems.length) throw XLocationException(problems[calls++]);
          calls++;
          return here;
        },
      );
      await tester.tap(find.byKey(const ValueKey('use_current_location')));
      await tester.pumpAndSettle();
      expect(find.text(const XLocationException(XLocationProblem.denied).message), findsOneWidget);
      expect(find.byKey(const ValueKey('location_retry')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('location_retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('location_open_settings')), findsOneWidget); // blocked: Open settings

      await tester.tap(find.byKey(const ValueKey('location_retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('location_turn_on')), findsOneWidget); // GPS off: Turn on location

      await tester.tap(find.byKey(const ValueKey('location_retry')));
      await tester.pumpAndSettle();
      expect(find.text('Location captured'), findsOneWidget);
      expect(find.byKey(const ValueKey('location_problem_serviceOff')), findsNothing);
    });

    testWidgets('while fetching, a loading message; low accuracy is flagged', (tester) async {
      final done = Completer<XGpsPoint>();
      await pumpSetup(tester, reader: () => done.future);
      await tester.tap(find.byKey(const ValueKey('use_current_location')));
      await tester.pump();
      expect(find.byKey(const ValueKey('location_busy')), findsOneWidget);
      done.complete(const XGpsPoint(25.6, 85.1, accuracyM: 350));
      await tester.pumpAndSettle();
      expect(find.text('±350 m'), findsOneWidget);
      expect(find.textContaining('Accuracy is low'), findsOneWidget);
    });

    test('coordinates are numbers in range', () {
      expect(const XGpsPoint(25.6, 85.1).isValid, isTrue);
      expect(const XGpsPoint(91, 0).isValid, isFalse);
      expect(const XGpsPoint(0, -181).isValid, isFalse);
      expect(const XGpsPoint(double.nan, 0).isValid, isFalse);
      expect(XGpsPoint.fromJson({'lat': '25.6', 'lng': 85.1}), isNull);
      expect(XGpsPoint.fromJson({'lat': 25.6, 'lng': 85.1})?.latitude, 25.6);
    });
  });

  group('Administration backup', () {
    Future<FakeBackupRepository> pumpBackup(WidgetTester tester, {bool settings = true}) async {
      tester.view
        ..physicalSize = const Size(360, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeBackupRepository();
      await pumpScreen(tester, const AdminBackupScreen(), [
        ...await baseOverrides(),
        currentUserIdProvider.overrideWithValue('u1'),
        myRolesProvider.overrideWith(
          (ref) async => UserRoles(isAdmin: true, permissions: AdminPermissions(settings: settings)),
        ),
        administrationRepositoryProvider.overrideWithValue(repository),
      ]);
      return repository;
    }

    testWidgets('download, connect Google Drive once, and the history with size and status', (tester) async {
      final opened = <String>[];
      final original = AdminBackupScreen.openUrl;
      AdminBackupScreen.openUrl = (url) async => opened.add(url);
      addTearDown(() => AdminBackupScreen.openUrl = original);

      final repository = await pumpBackup(tester);
      expect(find.text('Download backup'), findsOneWidget);
      expect(find.text('Not connected'), findsOneWidget);
      expect(find.textContaining('Nightly (Google Drive) · 2.4 MB'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.textContaining('Google Drive is not connected'), findsOneWidget);

      await tester.tap(find.text('Connect Google Drive'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['connect']);
      expect(opened.single, startsWith('https://accounts.google.com/'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('without the Settings permission nothing can be started', (tester) async {
      await pumpBackup(tester, settings: false);
      expect(find.text('Only admins with the Settings permission can back up the app.'), findsOneWidget);
      final download = tester.widget<ElevatedButton>(
        find.descendant(of: find.byKey(const ValueKey('download_backup')), matching: find.byType(ElevatedButton)),
      );
      expect(download.onPressed, isNull);
    });
  });

  group('Permanent library delete', () {
    testWidgets('offers the data download first, then needs the exact name', (tester) async {
      final repository = FakeBackupRepository();
      final library = AdminLibraryModel.fromJson({
        'id': 'lib9',
        'name': 'Shiv Library',
        'address': 'Main Road',
        'is_trial': false,
        'access_until': '2026-12-30T00:00:00Z',
        'created_at': '2026-01-01T00:00:00Z',
        'seat_count': 40,
        'member_count': 12,
      });
      final router = GoRouter(
        initialLocation: '/administration/libraries/lib9',
        routes: [
          GoRoute(
            path: '/administration/libraries',
            builder: (context, state) => const Scaffold(body: Text('LIST')),
          ),
          GoRoute(
            path: '/administration/libraries/lib9',
            builder: (context, state) => Scaffold(
              body: Builder(
                builder: (context) =>
                    TextButton(onPressed: () => XDeleteLibrary.start(context, library), child: const Text('Delete it')),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [...await baseOverrides(), administrationRepositoryProvider.overrideWithValue(repository)],
          child: MaterialApp.router(scaffoldMessengerKey: XLoaders.messengerKey, routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete it'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Shiv Library permanently?'), findsOneWidget);
      expect(find.text('Download data'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      final button = find.descendant(
        of: find.byKey(const ValueKey('delete_library_confirm')),
        matching: find.byType(ElevatedButton),
      );
      expect(tester.widget<ElevatedButton>(button).onPressed, isNull);
      await tester.enterText(find.byKey(const ValueKey('delete_library_name')), 'shiv library');
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(button).onPressed, isNull); // must match exactly

      await tester.enterText(find.byKey(const ValueKey('delete_library_name')), 'Shiv Library');
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(repository.calls, ['delete lib9 Shiv Library']);
      expect(find.text('LIST'), findsOneWidget);
      expect(find.text('Shiv Library deleted'), findsOneWidget);
    });
  });
}
