import 'package:edoxlms/data/repositories/attendance/attendance_repository.dart';
import 'package:edoxlms/features/attendance/controllers/attendance_controller.dart';
import 'package:edoxlms/features/attendance/models/attendance_models.dart';
import 'package:edoxlms/features/attendance/screens/attendance/attendance.dart';
import 'package:edoxlms/features/attendance/screens/widgets/attendance_calendar.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/members/controllers/member_controller.dart';
import 'package:edoxlms/features/members/models/member_model.dart';
import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/common/widgets/form/form_fields.dart';
import 'package:edoxlms/features/seats/screens/lockers/lockers.dart';
import 'package:iconsax/iconsax.dart';
import 'package:edoxlms/utils/constants/enums.dart';
import 'package:edoxlms/utils/exceptions/exception_handler.dart';
import 'package:edoxlms/utils/helpers/helper_function.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:edoxlms/utils/validators/validation.dart';
import 'package:edoxlms/features/attendance/screens/widgets/attendance_qr_pdf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/test_app.dart';

LibraryModel library({
  String role = 'owner',
  Map<String, bool> permissions = const {},
  double? latitude = 25.6,
  int radius = 50,
}) => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Shiv Library',
  'address': 'Main Road',
  'is_trial': true,
  'access_until': DateTime.now().add(const Duration(days: 12)).toUtc().toIso8601String(),
  'role': role,
  'permissions': permissions,
  'latitude': latitude,
  'longitude': latitude == null ? null : 85.1,
  'attendance_radius_m': radius,
});

MemberModel member(String id, String name) => MemberModel.fromJson({
  'id': id,
  'full_name': name,
  'mobile': '98765000${id.padLeft(2, '0')}',
  'email': '$id@gmail.com',
  'gender': 'female',
  'member_shifts': [
    {
      'id': 'ms-$id',
      'shift_id': 'm',
      'start_date': XHelperFunctions.toDbDate(XHelperFunctions.todayInIndia().subtract(const Duration(days: 3))),
      'end_date': XHelperFunctions.toDbDate(XHelperFunctions.todayInIndia().add(const Duration(days: 20))),
      'shift': {
        'type': 'morning',
        'name': 'Morning',
        'start_time': '07:00:00',
        'end_time': '14:00:00',
        'default_fee': 500,
        'enabled': true,
      },
    },
  ],
  'created_at': '2026-11-01T10:00:00Z',
});

AttendanceRecord visit(String memberId, DateTime day, {required DateTime inAt, DateTime? outAt}) => AttendanceRecord(
  id: 'a-$memberId-${inAt.millisecondsSinceEpoch}',
  memberId: memberId,
  day: day,
  checkInAt: inAt,
  checkOutAt: outAt,
);

/// India time 9:05 AM on [day] (as UTC).
DateTime at(DateTime day, int hour, int minute) =>
    DateTime.utc(day.year, day.month, day.day, hour, minute).subtract(const Duration(hours: 5, minutes: 30));

class FakeAttendanceRepository extends AttendanceRepository {
  FakeAttendanceRepository() : super(testSupabaseClient());

  final calls = <String>[];

  @override
  Future<String> markManual(String memberId) async {
    calls.add('mark $memberId');
    return 'check_in';
  }

  @override
  Future<void> resetDevice(String memberId) async => calls.add('reset $memberId');

  @override
  Future<AttendanceQr> regenerateQr(String libraryId) async {
    calls.add('regenerate $libraryId');
    return AttendanceQr(
      inCode: 'EDOXATT1.newin.sig',
      outCode: 'EDOXATT1.newout.sig',
      version: 2,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> setRadius(String libraryId, int metres) async => calls.add('radius $libraryId $metres');
}

Future<FakeAttendanceRepository> pump(
  WidgetTester tester,
  Widget screen, {
  LibraryModel? lib,
  List<Override> extra = const [],
  ThemeData? theme,
  Size size = const Size(420, 1400),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repository = FakeAttendanceRepository();
  final l = lib ?? library();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await baseOverrides(),
        currentLibraryProvider.overrideWithValue(l),
        currentLibraryIdProvider.overrideWithValue(l.id),
        myLibrariesProvider.overrideWith((ref) async => [l]),
        attendanceRepositoryProvider.overrideWithValue(repository),
        ...extra,
      ],
      child: MaterialApp(scaffoldMessengerKey: XLoaders.messengerKey, theme: theme, home: screen),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  final today = XHelperFunctions.todayInIndia();

  group('Models and rules', () {
    test('visits are grouped by day; time spent only when the check-out was recorded', () {
      final day = DateTime(2026, 11, 20);
      final days = AttendanceDay.group([
        visit('m1', day, inAt: at(day, 9, 5), outAt: at(day, 13, 20)),
        visit('m1', day, inAt: at(day, 15, 0)),
      ]);
      expect(days.keys, [day]);
      expect(days[day]!.total, const Duration(hours: 4, minutes: 15));
      expect(days[day]!.outMissing, isTrue);
      expect(AttendanceRecord.formatDuration(const Duration(hours: 4, minutes: 15)), '4 h 15 min');
      expect(AttendanceRecord.formatDuration(const Duration(minutes: 45)), '45 min');
      expect(AttendanceRecord.time(at(day, 9, 5)), '9:05 AM');
    });

    test('member email is required, and unique in the library (any case)', () {
      expect(XValidator.validateEmail(''), 'Email is required.');
      expect(XValidator.validateEmail('asha@'), 'Invalid email address.');
      expect(XValidator.validateEmail('asha@gmail.com'), isNull);
      final list = [member('1', 'Asha'), member('2', 'Bina')];
      expect(MemberModel.withEmail(list, ' 1@GMAIL.com ')?.fullName, 'Asha');
      expect(MemberModel.withEmail(list, '1@gmail.com', exceptId: '1'), isNull);
    });

    test('a duplicate email from the database gets a clear message', () {
      const error = PostgrestException(
        message: 'duplicate key value violates unique constraint "members_email_unique"',
        code: '23505',
      );
      expect(XExceptionHandler.message(error), 'Another member of this library already uses this email.');
      const required = PostgrestException(message: "EMAIL_REQUIRED: Enter the member's email (Gmail).", code: 'P0001');
      expect(XExceptionHandler.message(required), "Enter the member's email (Gmail).");
    });

    test('member filters: Present first (the default), then Active and All', () {
      expect(MemberFilter.values.take(3), [MemberFilter.present, MemberFilter.active, MemberFilter.all]);
      final m = member('1', 'Asha');
      expect(m.matches(MemberFilter.present), isFalse);
      expect(m.matches(MemberFilter.present, present: {'1'}), isTrue);
    });

    test('"Mark attendance" is a staff permission', () {
      expect(StaffPermission.markAttendance.value, 'mark_attendance');
      expect(StaffPermission.markAttendance.column, 'can_mark_attendance');
      final staff = library(role: 'staff', permissions: {'mark_attendance': true});
      expect(staff.can(StaffPermission.markAttendance), isTrue);
      expect(library(role: 'staff').can(StaffPermission.markAttendance), isFalse);
    });

    test('library GPS point and radius come from my_libraries', () {
      final l = library(radius: 100);
      expect(l.hasGpsLocation, isTrue);
      expect(l.attendanceRadiusM, 100);
      expect(library(latitude: null).hasGpsLocation, isFalse);
    });
  });

  group('Attendance calendar', () {
    testWidgets('present days are green; tapping shows in / out / time or "out time not recorded"', (tester) async {
      final first = DateTime(today.year, today.month, 1);
      final records = [
        visit('m1', first, inAt: at(first, 9, 5), outAt: at(first, 13, 20)),
        visit('m1', today, inAt: at(today, 8, 0)),
      ];
      await pump(
        tester,
        const Scaffold(
          body: SingleChildScrollView(child: XAttendanceCalendar(memberId: 'm1')),
        ),
        extra: [memberAttendanceProvider.overrideWith((ref, key) async => AttendanceDay.group(records))],
      );
      final expectedDays = today.day == 1 ? 1 : 2;
      expect(find.text('$expectedDays day${expectedDays == 1 ? '' : 's'} present'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('attendance_day_${today.day}')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Present – out time not recorded'), findsOneWidget);
      expect(find.textContaining('In 8:00 AM'), findsOneWidget);

      if (today.day != 1) {
        await tester.tapAt(const Offset(10, 10)); // close the sheet
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('attendance_day_1')));
        await tester.pumpAndSettle();
        expect(find.textContaining('In 9:05 AM · Out 1:20 PM'), findsOneWidget);
        expect(find.textContaining('4 h 15 min'), findsOneWidget);
      }
    });

    testWidgets('a day without attendance does nothing', (tester) async {
      await pump(
        tester,
        const Scaffold(
          body: SingleChildScrollView(child: XAttendanceCalendar(memberId: 'm1')),
        ),
        extra: [memberAttendanceProvider.overrideWith((ref, key) async => const {})],
      );
      expect(find.text('0 days present'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('attendance_day_1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('out time'), findsNothing);
    });
  });

  group('Attendance screen', () {
    List<Override> data({List<AttendanceRecord> records = const [], AttendanceQr? qr}) => [
      membersProvider.overrideWith((ref) async => [member('1', 'Asha Verma'), member('2', 'Bina Rai')]),
      attendanceTodayProvider.overrideWith((ref) async => records),
      attendanceQrProvider.overrideWith(
        (ref) async =>
            qr ??
            AttendanceQr(
              inCode: 'EDOXATT1.in.sig',
              outCode: 'EDOXATT1.out.sig',
              version: 1,
              createdAt: DateTime(2026, 11, 20),
            ),
      ),
    ];

    testWidgets('Today: who is inside, and manual check-in / check-out', (tester) async {
      final repository = await pump(
        tester,
        const AttendanceScreen(),
        extra: data(records: [visit('1', today, inAt: at(today, 9, 5))]),
      );
      expect(find.text('Inside now'), findsOneWidget);
      expect(find.text('Inside since 9:05 AM'), findsOneWidget);
      expect(find.text('Not marked today'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Check out'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mark_2')));
      await tester.pumpAndSettle();
      expect(repository.calls, ['mark 2']);
      expect(find.text('Bina Rai checked in'), findsOneWidget);
    });

    testWidgets('staff without "Mark attendance" see the list but cannot mark', (tester) async {
      await pump(
        tester,
        const AttendanceScreen(),
        lib: library(role: 'staff'),
        extra: data(),
      );
      expect(find.text('Asha Verma'), findsOneWidget);
      expect(find.text('Check in'), findsNothing);

      await tester.tap(find.text('QR code'));
      await tester.pumpAndSettle();
      expect(find.text('Only the library owner can see and print the attendance QR.'), findsOneWidget);
    });

    testWidgets('staff with "Mark attendance" can mark', (tester) async {
      await pump(
        tester,
        const AttendanceScreen(),
        lib: library(role: 'staff', permissions: {'mark_attendance': true}),
        extra: data(),
      );
      expect(find.text('Check in'), findsNWidgets(2));
    });

    testWidgets('QR: IN and OUT shown with print and download; regenerate warns that both old QRs stop working', (
      tester,
    ) async {
      final repository = await pump(tester, const AttendanceScreen(), extra: data());
      await tester.tap(find.text('QR code'));
      await tester.pumpAndSettle();
      final inQr = tester.widget<QrImageView>(find.byKey(const ValueKey('attendance_qr_in')));
      final outQr = tester.widget<QrImageView>(find.byKey(const ValueKey('attendance_qr_out')));
      expect(find.text('IN'), findsOneWidget);
      expect(find.text('OUT'), findsOneWidget);
      expect(find.text('Place at the entrance'), findsOneWidget);
      expect(find.text('Place at the exit'), findsOneWidget);
      expect(inQr, isNotNull);
      expect(outQr, isNotNull);
      expect(find.text('Print'), findsOneWidget);
      expect(find.text('Download'), findsOneWidget);
      expect(find.byKey(const ValueKey('qr_no_location')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('regenerate_qr')));
      await tester.pump(); // the button spins while the dialog is open
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Your old IN and OUT QRs will stop working.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Regenerate').last);
      await tester.pumpAndSettle();
      expect(repository.calls, ['regenerate lib1']);

      await tester.ensureVisible(find.text('100 m'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('100 m'));
      await tester.pumpAndSettle();
      expect(repository.calls.last, 'radius lib1 100');
    });

    testWidgets('QR: a warning when the library GPS location is not set', (tester) async {
      await pump(tester, const AttendanceScreen(), lib: library(latitude: null), extra: data());
      await tester.tap(find.text('QR code'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('qr_no_location')), findsOneWidget);
    });

    for (final dark in [false, true]) {
      testWidgets('fits a 320 px phone (${dark ? 'dark' : 'light'})', (tester) async {
        await pump(
          tester,
          const AttendanceScreen(),
          extra: data(
            records: [visit('1', today, inAt: at(today, 9, 5), outAt: at(today, 13, 20))],
          ),
          theme: dark ? XAppTheme.darkTheme : XAppTheme.lightTheme,
          size: const Size(320, 640),
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('QR code'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Lockers', () {
    final holder = LockerHolder(
      memberId: '1',
      name: 'Asha Verma',
      mobile: '9876500001',
      assignedAt: DateTime.utc(2026, 11, 10, 6),
    );

    Future<void> pumpLockers(WidgetTester tester) => pump(
      tester,
      const LockersScreen(),
      extra: [
        lockersProvider.overrideWith(
          (ref) async => const [LockerModel(id: 'l1', label: 'L1'), LockerModel(id: 'l2', label: 'L2')],
        ),
        lockerHoldersProvider.overrideWith((ref) async => {'l1': holder}),
      ],
    );

    testWidgets('tapping a used locker shows the member, mobile and assigned date', (tester) async {
      await pumpLockers(tester);
      await tester.tap(find.byKey(const ValueKey('locker_l1')));
      await tester.pumpAndSettle();
      expect(find.text('Locker L1'), findsWidgets);
      expect(find.text('Asha Verma'), findsWidgets);
      expect(find.text('+91 98765 00001'), findsOneWidget);
      expect(find.text('10 Nov 2026'), findsOneWidget);
      expect(find.text('Open member'), findsOneWidget);
    });

    testWidgets('a free locker says Free', (tester) async {
      await pumpLockers(tester);
      await tester.tap(find.byKey(const ValueKey('locker_l2')));
      await tester.pumpAndSettle();
      expect(find.text('Nobody has this locker. Give it to a member in Edit member.'), findsOneWidget);
    });

    for (final dark in [false, true]) {
      testWidgets('the member chip and delete sit at the right end; long names fit at 320 px '
          '(${dark ? 'dark' : 'light'})', (tester) async {
        final long = LockerHolder(memberId: '9', name: 'Aaravkumar Venkatanarayanan Sharma', mobile: '9876500009');
        for (final width in [320.0, 420.0]) {
          await pump(
            tester,
            const LockersScreen(),
            size: Size(width, 800),
            theme: dark ? XAppTheme.darkTheme : XAppTheme.lightTheme,
            extra: [
              lockersProvider.overrideWith(
                (ref) async => const [LockerModel(id: 'l1', label: '1'), LockerModel(id: 'l2', label: '2')],
              ),
              lockerHoldersProvider.overrideWith((ref) async => {'l1': long}),
            ],
          );
          expect(tester.takeException(), isNull);
          final card = tester.getRect(find.byKey(const ValueKey('locker_l1')));
          final chip = tester.getRect(find.byType(XStatusChip).first);
          final delete = tester.getRect(find.byIcon(Iconsax.trash).first);
          expect(card.right - delete.right, lessThan(36), reason: 'delete at the right edge ($width px)');
          expect(delete.left - chip.right, lessThan(16), reason: 'chip next to delete ($width px)');
          expect(chip.width, lessThanOrEqualTo(140));
        }
      });
    }
  });

  test('the printable PDF has two pages: IN (entrance) and OUT (exit)', () async {
    final bytes = await XAttendanceQrPdf.build(
      libraryName: 'Shiv Library',
      inCode: 'EDOXATT1.in.sig',
      outCode: 'EDOXATT1.out.sig',
      version: 3,
    );
    expect(String.fromCharCodes(bytes), contains('/Count 2'));
  });
}
