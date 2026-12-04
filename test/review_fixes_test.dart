import 'dart:io';

import 'package:edoxlms/data/repositories/administration/administration_repository.dart';
import 'package:edoxlms/data/repositories/members/member_repository.dart';
import 'package:edoxlms/features/administration/screens/plans/plan_form.dart';
import 'package:edoxlms/features/subscription/models/plan_models.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/test_app.dart';

class FakePlanRepository extends AdministrationRepository {
  FakePlanRepository() : super(testSupabaseClient());

  final saved = <SubscriptionPlanModel>[];

  @override
  Future<void> savePlan(SubscriptionPlanModel plan) async => saved.add(plan);
}

void main() {
  test('member list is asked for A to Z (the query default is Z to A)', () async {
    final urls = <Uri>[];
    final client = SupabaseClient(
      'http://localhost:54321',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        urls.add(request.url);
        return http.Response('[]', 200, headers: {'content-type': 'application/json'}, request: request);
      }),
    );
    await MemberRepository(client).fetchMembers('lib1');
    expect(urls.single.queryParameters['order'], startsWith('full_name.asc'));
  });

  test('every list query says which direction to sort (no silent Z to A)', () {
    final missing = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (!line.contains('.order(')) continue;
        final call = [line, if (i + 1 < lines.length) lines[i + 1]].join(' ');
        if (!call.contains('ascending:')) missing.add('${file.path}:${i + 1}');
      }
    }
    expect(missing, isEmpty);
  });

  testWidgets('plan form: included seats, prices per period, extra-seat fee; extra seats off clears the fee', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(600, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = FakePlanRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...await baseOverrides(), administrationRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(scaffoldMessengerKey: XLoaders.messengerKey, home: const AdminPlanFormScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Plan name'), 'Starter');
    await tester.enterText(find.widgetWithText(TextFormField, 'Included seats'), '50');
    await tester.enterText(find.byKey(const ValueKey('price_1')), '149');
    await tester.enterText(find.byKey(const ValueKey('price_12')), '1499');
    await tester.enterText(find.widgetWithText(TextFormField, 'Fee per extra seat per month'), '2');
    await tester.enterText(find.widgetWithText(TextFormField, 'Maximum extra seats (optional)'), '30');
    await tester.tap(find.text('Save plan'));
    await tester.pumpAndSettle();

    final plan = repository.saved.single;
    expect(plan.prices, {1: 149, 12: 1499});
    expect(plan.includedSeats, 50);
    expect(plan.allowExtraSeats, isTrue);
    expect(plan.extraSeatFee, 2);
    expect(plan.maxExtraSeats, 30);
    expect(plan.maxSeats, 80);
    expect(plan.toJson()['extra_seat_fee'], 2);

    // A plan without extra seats saves no fee and no maximum.
    final fixed = SubscriptionPlanModel(
      name: 'Fixed',
      prices: const {1: 99},
      includedSeats: 100,
      allowExtraSeats: false,
      extraSeatFee: 5,
      maxExtraSeats: 10,
    );
    expect(fixed.toJson()['extra_seat_fee'], 0);
    expect(fixed.toJson()['max_extra_seats'], isNull);
    expect(fixed.maxSeats, 100);
    expect(fixed.fits(101), isFalse);
  });
}
