import 'package:edoxlms/data/repositories/biometric/biometric_repository.dart';
import 'package:edoxlms/features/attendance/controllers/attendance_controller.dart';
import 'package:edoxlms/features/attendance/screens/attendance/attendance.dart';
import 'package:edoxlms/features/biometric/models/biometric_device_model.dart';
import 'package:edoxlms/features/biometric/screens/biometric/biometric.dart';
import 'package:edoxlms/features/biometric/screens/widgets/member_biometric_card.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/manage/screens/manage/manage.dart';
import 'package:edoxlms/features/members/controllers/member_controller.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

LibraryModel library({String role = 'owner', Map<String, bool>? permissions}) => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Shiv Library',
  'address': 'Main Road',
  'is_trial': true,
  'access_until': DateTime.now().add(const Duration(days: 10)).toUtc().toIso8601String(),
  'role': role,
  'permissions': permissions ?? (role == 'staff' ? {'add_members': true} : const {}),
});

BiometricDeviceModel savedDevice({
  BiometricStatus status = BiometricStatus.notConnected,
  List<String> unknownIds = const [],
  String? lastError,
  String? serverAddress = 'adms.example.com',
}) => BiometricDeviceModel(
  libraryId: 'lib1',
  enabled: true,
  brand: 'eSSL',
  serialNumber: 'CQZ7232460123',
  graceDays: 2,
  status: status,
  lastSeenAt: status == BiometricStatus.notConnected ? null : DateTime.now().subtract(const Duration(minutes: 1)),
  linkedMembers: 12,
  membersOnMachine: 10,
  fingerprintsSaved: 9,
  punchesToday: 31,
  unknownIds: unknownIds,
  lastError: lastError,
  failedChanges: lastError == null ? 0 : 1,
  nextFreeId: 13,
  serverAddress: serverAddress,
  serverPort: '80',
  updatedAt: DateTime(2026, 11, 28),
);

class FakeBiometricRepository extends BiometricRepository {
  FakeBiometricRepository({this.allowed = true, this.device, this.member = const MemberBiometric()})
    : super(testSupabaseClient());

  final bool allowed;
  BiometricDeviceModel? device;
  MemberBiometric member;
  final calls = <String>[];
  final saved = <Map<String, dynamic>>[];

  @override
  Future<bool> fetchSetupAllowed() async => allowed;

  @override
  Future<BiometricDeviceModel?> fetchDevice(String libraryId) async => device;

  @override
  Future<BiometricDeviceModel> saveDevice(String libraryId, BiometricInput input) async {
    saved.add(input.toParams(libraryId));
    return device = BiometricDeviceModel(
      libraryId: libraryId,
      enabled: input.enabled,
      brand: input.brand,
      serialNumber: input.serialNumber?.toUpperCase(),
      blockOnExpiry: input.blockOnExpiry,
      graceDays: input.graceDays,
      recordAttendance: input.recordAttendance,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<int> assignIds(String libraryId) async {
    calls.add('assign');
    return 3;
  }

  @override
  Future<int> resync(String libraryId) async {
    calls.add('resync');
    return 10;
  }

  @override
  Future<MemberBiometric> fetchMember(String memberId) async => member;

  @override
  Future<MemberBiometric> setMemberId(String memberId, String? id) async {
    calls.add('set $memberId $id');
    return member = MemberBiometric(machineEnabled: true, id: id, onMachine: id != null, pending: id == null ? 0 : 1);
  }
}

Future<void> pump(
  WidgetTester tester,
  Widget screen,
  LibraryModel lib,
  BiometricRepository repository, {
  List<Override> extra = const [],
  bool dark = false,
  double width = 420,
}) async {
  tester.view
    ..physicalSize = Size(width, 2600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await baseOverrides(),
        currentLibraryProvider.overrideWithValue(lib),
        currentLibraryIdProvider.overrideWithValue(lib.id),
        biometricRepositoryProvider.overrideWithValue(repository),
        ...extra,
      ],
      child: MaterialApp(
        scaffoldMessengerKey: XLoaders.messengerKey,
        theme: dark ? XAppTheme.darkTheme : XAppTheme.lightTheme,
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Models', () {
    test('device from the server: status, counts, unknown IDs, server address', () {
      final d = BiometricDeviceModel.fromJson({
        'library_id': 'lib1',
        'enabled': true,
        'brand': 'ZKTeco',
        'serial_number': 'ABC123',
        'block_on_expiry': false,
        'grace_days': 3,
        'record_attendance': true,
        'status': 'online',
        'last_seen_at': DateTime.now().toUtc().toIso8601String(),
        'pending_changes': 2,
        'unknown_ids': ['7', 12],
        'next_free_id': 40,
        'server_address': ' ',
        'server_port': '80',
      });
      expect(d.status, BiometricStatus.online);
      expect(d.blockOnExpiry, isFalse);
      expect(d.graceDays, 3);
      expect(d.pendingChanges, 2);
      expect(d.unknownIds, ['7', '12']);
      expect(d.nextFreeId, 40);
      expect(d.serverAddress, isNull); // blank = not set by Administration
      expect(d.lastContactLabel, 'Last contact just now');
      expect(BiometricStatus.fromValue('offline'), BiometricStatus.offline);
      expect(BiometricStatus.fromValue(null), BiometricStatus.notConnected);
    });

    test('member link: what the owner reads', () {
      expect(const MemberBiometric().stateLabel, 'Not linked to the machine');
      expect(
        MemberBiometric(id: '5', onMachine: true, accessUntil: DateTime(2026, 12, 30)).stateLabel,
        startsWith('On the machine until '),
      );
      expect(const MemberBiometric(id: '5').stateLabel, 'Not on the machine (plan ended or in the Bin)');
      expect(const MemberBiometric(id: '5', onMachine: true, pending: 1).stateLabel, 'Being added to the machine…');
      expect(const MemberBiometric(id: '5', pending: 1).stateLabel, 'Being removed from the machine…');
      final m = MemberBiometric.fromJson({
        'machine_enabled': true,
        'id': '5',
        'on_machine': true,
        'access_until': '2026-12-30',
        'fingerprints': 2,
        'pending': 0,
        'last_punch': '2026-11-28T03:30:00Z',
      });
      expect(m.fingerprints, 2);
      expect(m.accessUntil, DateTime(2026, 12, 30));
    });

    test('the rules are saved', () {
      final params = const BiometricInput(
        enabled: true,
        brand: 'eSSL',
        serialNumber: 'SN1234',
        blockOnExpiry: false,
        graceDays: 3,
        recordAttendance: false,
      ).toParams('lib1');
      expect(params['p_serial_number'], 'SN1234');
      expect(params['p_block_on_expiry'], isFalse);
      expect(params['p_grace_days'], 3);
      expect(params['p_record_attendance'], isFalse);
    });
  });

  group('Manage > Biometric', () {
    testWidgets('off by default; turning it on shows the machine and the rules', (tester) async {
      await pump(tester, const BiometricScreen(), library(), FakeBiometricRepository());
      expect(find.textContaining('Coming soon'), findsNothing);
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('biometric_enabled'))).value, isFalse);
      expect(find.text('Serial number *'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('biometric_enabled')));
      await tester.pumpAndSettle();
      expect(find.text('Serial number *'), findsOneWidget);
      expect(find.text('Record attendance from punches'), findsOneWidget);
      expect(find.text('Block access when the plan ends'), findsOneWidget);
      expect(find.byKey(const ValueKey('biometric_grace')), findsOneWidget);

      // Grace days only matter when blocking.
      await tester.tap(find.byKey(const ValueKey('biometric_block')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('biometric_grace')), findsNothing);
    });

    testWidgets('serial number required; the rules are saved', (tester) async {
      final repository = FakeBiometricRepository();
      await pump(tester, const BiometricScreen(), library(), repository);
      await tester.tap(find.byKey(const ValueKey('biometric_enabled')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Serial number is required.'), findsOneWidget);
      expect(repository.saved, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('biometric_serial')), 'cqz7232460123');
      await tester.enterText(find.byKey(const ValueKey('biometric_grace')), '45');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repository.saved, isEmpty); // grace days 0 to 30

      await tester.enterText(find.byKey(const ValueKey('biometric_grace')), '2');
      await tester.tap(find.byKey(const ValueKey('biometric_attendance')));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final p = repository.saved.single;
      expect(p['p_serial_number'], 'cqz7232460123');
      expect(p['p_brand'], 'eSSL');
      expect(p['p_grace_days'], 2);
      expect(p['p_block_on_expiry'], isTrue);
      expect(p['p_record_attendance'], isFalse);
      expect(find.text('Biometric machine saved'), findsOneWidget);
    });

    for (final dark in [false, true]) {
      for (final width in [320.0, 420.0]) {
        testWidgets(
          'saved machine: status, setup steps and actions (${width.round()} px, ${dark ? 'dark' : 'light'})',
          (tester) async {
            await pump(
              tester,
              const BiometricScreen(),
              library(),
              FakeBiometricRepository(device: savedDevice()),
              dark: dark,
              width: width,
            );
            expect(find.text('Not connected yet'), findsOneWidget);
            expect(find.text('The machine has not called EDOX yet'), findsOneWidget);
            expect(find.text('12 members linked'), findsOneWidget);
            expect(find.text('9 with fingerprints saved'), findsOneWidget);
            expect(find.text('Set up the machine'), findsOneWidget);
            expect(find.textContaining('Server address: adms.example.com'), findsOneWidget);
            expect(find.byKey(const ValueKey('biometric_assign_ids')), findsOneWidget);
            expect(find.byKey(const ValueKey('biometric_resync')), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('online, with IDs nobody has and a refused change', (tester) async {
      await pump(
        tester,
        const BiometricScreen(),
        library(),
        FakeBiometricRepository(
          device: savedDevice(
            status: BiometricStatus.online,
            unknownIds: ['7', '21'],
            lastError: 'The machine refused a change (code -1002).',
          ),
        ),
      );
      expect(find.text('Online'), findsOneWidget);
      expect(find.text('Last contact 1 min ago'), findsOneWidget);
      expect(find.textContaining('belong to no member: 7, 21'), findsOneWidget);
      expect(find.text('The machine refused a change (code -1002).'), findsOneWidget);
    });

    testWidgets('no server address yet: says to ask support', (tester) async {
      await pump(
        tester,
        const BiometricScreen(),
        library(),
        FakeBiometricRepository(device: savedDevice(serverAddress: null)),
      );
      expect(find.textContaining('ask EDOX support'), findsOneWidget);
    });

    testWidgets('give IDs and send again ask first', (tester) async {
      final repository = FakeBiometricRepository(device: savedDevice());
      await pump(tester, const BiometricScreen(), library(), repository);
      await tester.ensureVisible(find.byKey(const ValueKey('biometric_assign_ids')));
      await tester.tap(find.byKey(const ValueKey('biometric_assign_ids')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('starting at 13'), findsOneWidget);
      await tester.tap(find.text('Give IDs'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['assign']);
      expect(find.text('3 members got a machine ID'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('biometric_resync')));
      await tester.tap(find.byKey(const ValueKey('biometric_resync')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['assign']);
    });

    testWidgets('staff cannot see the screen', (tester) async {
      await pump(tester, const BiometricScreen(), library(role: 'staff'), FakeBiometricRepository());
      expect(find.text('Owner only'), findsOneWidget);
      expect(find.byKey(const ValueKey('biometric_enabled')), findsNothing);
    });
  });

  group('Member details > Biometric', () {
    Widget card({bool canEdit = true}) => Scaffold(
      body: SingleChildScrollView(
        child: XMemberBiometricCard(memberId: 'm1', canEdit: canEdit),
      ),
    );

    testWidgets('hidden when the library has no machine', (tester) async {
      await pump(tester, card(), library(), FakeBiometricRepository());
      expect(find.byKey(const ValueKey('member_biometric')), findsNothing);
    });

    testWidgets('linked member: ID, until when, fingerprints', (tester) async {
      await pump(
        tester,
        card(),
        library(),
        FakeBiometricRepository(
          member: MemberBiometric(
            machineEnabled: true,
            id: '5',
            onMachine: true,
            accessUntil: DateTime(2026, 12, 30),
            fingerprints: 2,
          ),
        ),
      );
      expect(find.text('Machine ID 5'), findsOneWidget);
      expect(find.text('Allowed'), findsOneWidget);
      expect(find.textContaining('On the machine until'), findsOneWidget);
      expect(find.text('2 fingerprints saved in EDOX'), findsOneWidget);
    });

    testWidgets('blocked member (plan ended)', (tester) async {
      await pump(
        tester,
        card(),
        library(),
        FakeBiometricRepository(member: const MemberBiometric(machineEnabled: true, id: '5')),
      );
      expect(find.text('Blocked'), findsOneWidget);
      expect(find.textContaining('No fingerprint saved yet'), findsOneWidget);
    });

    testWidgets('set the ID from the details', (tester) async {
      final repository = FakeBiometricRepository(member: const MemberBiometric(machineEnabled: true));
      await pump(tester, card(), library(), repository);
      expect(find.text('No machine ID'), findsOneWidget);
      await tester.tap(find.text('Set ID'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('member_biometric_id')), '0');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter 1 or more.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('member_biometric_id')), '42');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['set m1 42']);
      expect(find.text('Machine ID 42 saved'), findsOneWidget);
    });

    testWidgets('without "Edit member details" there is no Set ID', (tester) async {
      await pump(
        tester,
        card(canEdit: false),
        library(),
        FakeBiometricRepository(member: const MemberBiometric(machineEnabled: true, id: '5')),
      );
      expect(find.text('Machine ID 5'), findsOneWidget);
      expect(find.text('Change ID'), findsNothing);
    });
  });

  group('Manage > Attendance', () {
    final noData = <Override>[
      attendanceTodayProvider.overrideWith((ref) async => const []),
      membersProvider.overrideWith((ref) async => const []),
      attendanceQrProvider.overrideWith((ref) async => null),
    ];

    testWidgets('the Manage menu has Attendance; Biometric is inside it', (tester) async {
      await pump(tester, const ManageScreen(), library(), FakeBiometricRepository());
      expect(find.text('Attendance'), findsOneWidget);
      expect(find.text('Biometric'), findsNothing);
    });

    testWidgets('owner sees the Biometric tab while Administration allows it', (tester) async {
      await pump(tester, const AttendanceScreen(), library(), FakeBiometricRepository(), extra: noData);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('QR code'), findsOneWidget);
      expect(find.text('Biometric'), findsOneWidget);
      await tester.tap(find.text('Biometric'));
      await tester.pumpAndSettle();
      expect(find.text('Use a biometric machine'), findsOneWidget);
    });

    testWidgets('no Biometric tab when Administration turned it off', (tester) async {
      await pump(tester, const AttendanceScreen(), library(), FakeBiometricRepository(allowed: false), extra: noData);
      expect(find.text('Biometric'), findsNothing);
    });

    testWidgets('no Biometric tab for staff', (tester) async {
      await pump(tester, const AttendanceScreen(), library(role: 'staff'), FakeBiometricRepository(), extra: noData);
      expect(find.text('Biometric'), findsNothing);
      expect(find.text('QR code'), findsOneWidget);
    });
  });
}
