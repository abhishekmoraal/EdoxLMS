import 'package:edoxlms/data/repositories/seats/seat_repository.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_group.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/features/seats/screens/seats/widgets/add_seats_form.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

SeatModel seat(String series, int number) =>
    SeatModel(id: '$series$number', series: series, number: number, label: XSeatGroups.label(series, number));

final seats = [seat('A', 1), seat('A', 2), seat('A', 10), seat('B', 1), for (var n = 1; n <= 5; n++) seat('Boys', n)];

class FakeSeatRepository extends SeatRepository {
  FakeSeatRepository() : super(testSupabaseClient());

  final calls = <String>[];

  @override
  Future<int> addSeats(String libraryId, String series, int from, int to) async {
    calls.add('$series $from-$to');
    return to - from + 1;
  }
}

Future<FakeSeatRepository> pumpForm(WidgetTester tester, {String? fixedSeries}) async {
  final repository = FakeSeatRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await baseOverrides(),
        currentLibraryIdProvider.overrideWithValue('lib1'),
        seatRepositoryProvider.overrideWithValue(repository),
        seatsProvider.overrideWith((ref) async => seats),
      ],
      child: MaterialApp(
        scaffoldMessengerKey: XLoaders.messengerKey,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              ref.watch(seatsProvider); // loaded before the sheet opens, as on the Seats screen
              return TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: XAddSeatsForm(fixedSeries: fixedSeries, onSeatLimit: (n) async {}),
                  ),
                ),
                child: const Text('open'),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return repository;
}

String fieldText(WidgetTester tester, String key) =>
    tester.widget<TextFormField>(find.byKey(ValueKey(key))).controller!.text;

void main() {
  group('Seat groups', () {
    test('groups by prefix without case, labels like the database', () {
      final groups = XSeatGroups.groupsOf([...seats, seat('boys', 9)]);
      expect(groups.map((g) => g.name), ['A', 'B', 'Boys']);
      expect(groups.last.seats.length, 6); // "boys" joins Boys
      expect(XSeatGroups.label('A', 12), 'A12');
      expect(XSeatGroups.label('Boys', 12), 'Boys-12');
      expect(XSeatGroups.label('G2', 1), 'G2-1');
      expect(XSeatGroups.storedName(seats, 'BOYS'), 'Boys');
      expect(XSeatGroups.storedName(seats, 'c'), 'C');
      expect(XSeatGroups.storedName(seats, 'Girls'), 'Girls');
    });

    test('numbers, ranges, next and missing numbers', () {
      final a = XSeatGroups.find(seats, 'a')!;
      expect(a.rangesLabel, '1–2, 10');
      expect(a.nextNumber, 11);
      expect(a.missing, [3, 4, 5, 6, 7, 8, 9]);
      expect(XSeatGroups.find(seats, 'boys')!.rangesLabel, '1–5');
      expect(XSeatGroups.taken(a, 1, 5), [1, 2]);
      expect(XSeatGroups.existsMessage('Boys', [45, 46, 47, 48, 49, 50]), 'Boys 45–50 already exist.');
      expect(XSeatGroups.existsMessage('Boys', [12]), 'Boys 12 already exists.');
    });

    test('prefix rules: 1 to 5 letters or numbers', () {
      expect(XSeatGroups.prefixError('Boys'), isNull);
      expect(XSeatGroups.prefixError('G2'), isNull);
      expect(XSeatGroups.prefixError(''), isNotNull);
      expect(XSeatGroups.prefixError('Boysss'), isNotNull);
      expect(XSeatGroups.prefixError('Bo-y'), isNotNull);
    });
  });

  group('Add seats form', () {
    testWidgets('shows what the group has and starts after its highest seat', (tester) async {
      final repository = await pumpForm(tester);
      expect(find.text('A has 1–2, 10'), findsOneWidget);
      expect(fieldText(tester, 'seat_from'), '11');
      expect(fieldText(tester, 'seat_to'), '20');
      await tester.tap(find.text('Add seats'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['A 11-20']);
      expect(find.text('10 seats added to A'), findsOneWidget);
    });

    testWidgets('an existing prefix in another case joins its group; a new one starts at 1', (tester) async {
      await pumpForm(tester);
      await tester.enterText(find.byKey(const ValueKey('seat_prefix')), 'boys');
      await tester.pumpAndSettle();
      expect(find.text('Boys has 1–5'), findsOneWidget);
      expect(fieldText(tester, 'seat_from'), '6');
      expect(find.text('Adds 10 seats: Boys-6 to Boys-15'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('seat_prefix')), 'Girls');
      await tester.pumpAndSettle();
      expect(find.textContaining('New group Girls'), findsOneWidget);
      expect(fieldText(tester, 'seat_from'), '1');
    });

    testWidgets('an overlapping range is refused with the numbers', (tester) async {
      final repository = await pumpForm(tester);
      await tester.enterText(find.byKey(const ValueKey('seat_prefix')), 'Boys');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('seat_from')), '3');
      await tester.enterText(find.byKey(const ValueKey('seat_to')), '8');
      await tester.tap(find.text('Add seats'));
      await tester.pumpAndSettle();
      expect(find.text('Boys 3–5 already exist.'), findsOneWidget);
      expect(repository.calls, isEmpty);
    });

    testWidgets('one seat: missing numbers are chips that fill the number', (tester) async {
      final repository = await pumpForm(tester);
      await tester.tap(find.text('One seat'));
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'seat_number'), '11');
      expect(find.text('Missing numbers in A'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('missing_5')));
      await tester.pumpAndSettle();
      expect(find.text('Adds seat A5'), findsOneWidget);
      await tester.tap(find.text('Add seat'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['A 5-5']);
      expect(find.text('Seat A5 added'), findsOneWidget);
    });

    testWidgets('one seat that already exists is refused', (tester) async {
      final repository = await pumpForm(tester);
      await tester.enterText(find.byKey(const ValueKey('seat_prefix')), 'Boys');
      await tester.pumpAndSettle();
      await tester.tap(find.text('One seat'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('seat_number')), '2');
      await tester.tap(find.text('Add seat'));
      await tester.pumpAndSettle();
      expect(find.text('Boys 2 already exists.'), findsOneWidget);
      expect(repository.calls, isEmpty);
    });

    testWidgets('inside a group the prefix is fixed', (tester) async {
      final repository = await pumpForm(tester, fixedSeries: 'Boys');
      expect(find.byKey(const ValueKey('seat_prefix')), findsNothing);
      expect(find.text('Boys has 1–5'), findsOneWidget);
      await tester.tap(find.text('Add seats'));
      await tester.pumpAndSettle();
      expect(repository.calls, ['Boys 6-15']);
    });
  });
}
