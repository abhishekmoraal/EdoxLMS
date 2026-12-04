import 'package:edoxlms/features/administration/controllers/administration_controller.dart';
import 'package:edoxlms/features/administration/screens/plans/plan_offers.dart';
import 'package:edoxlms/features/subscription/models/offer_models.dart';
import 'package:edoxlms/features/subscription/models/subscription_models.dart';
import 'package:edoxlms/features/subscription/screens/plans/widgets/plan_card.dart';
import 'package:edoxlms/features/subscription/screens/plans/widgets/plans_view.dart';
import 'package:edoxlms/features/subscription/screens/widgets/subscription_widgets.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';
import 'plans_test.dart' show FakeSubscriptionRepository, basic, library, overrides, pumpWith, subscription;

PlanOffer offer({
  Map<int, double> prices = const {1: 99, 12: 999},
  Duration endsIn = const Duration(days: 3, hours: 2),
  Duration startedAgo = const Duration(days: 1),
  String? label = 'New offer',
}) => PlanOffer(
  id: 'o1',
  planId: 'basic',
  label: label,
  offerPrices: prices,
  startsAt: DateTime.now().subtract(startedAgo),
  endsAt: DateTime.now().add(endsIn),
);

/// The server's price with the offer while [offerOn] (the test turns it off to mimic the offer ending).
class OfferRepository extends FakeSubscriptionRepository {
  OfferRepository() : super(sub: subscription(), used: 10);

  bool offerOn = true;
  PlanOffer current = offer();

  @override
  Future<List<PlanOffer>> fetchLibraryOffers(String libraryId) async => offerOn ? [current] : const [];

  @override
  Future<SubscriptionQuote> quote(String libraryId, PaymentIntent intent) async {
    final normal = await super.quote(libraryId, intent);
    final price = offerOn ? current.priceFor(intent.months!, normal.planPrice) : null;
    if (price == null) return normal;
    return SubscriptionQuote(
      type: normal.type,
      planId: normal.planId,
      planName: normal.planName,
      months: normal.months,
      seats: normal.seats,
      planPrice: price,
      amount: normal.amount - normal.planPrice + price,
      startsAt: normal.startsAt,
      endsAt: normal.endsAt,
      normalPlanPrice: normal.planPrice,
      offerId: current.id,
      offerLabel: current.label,
      offerEndsAt: current.endsAt,
    );
  }
}

void main() {
  group('Offer model', () {
    test('status from the dates; price only below normal; countdown', () {
      final now = DateTime.now();
      expect(offer().statusAt(now), OfferStatus.active);
      expect(offer(startedAgo: const Duration(days: -2)).statusAt(now), OfferStatus.scheduled);
      expect(offer(endsIn: const Duration(minutes: -1)).statusAt(now), OfferStatus.ended);
      expect(offer().priceFor(1, 149), 99);
      expect(offer().priceFor(3, 399), isNull); // no offer for 3 months
      expect(offer(prices: {1: 200}).priceFor(1, 149), isNull); // never above the normal price
      expect(offer(endsIn: const Duration(days: 3, hours: 2)).countdown(now), 'Offer ends in 3 days');
      expect(offer(endsIn: const Duration(hours: 5, minutes: 10)).countdown(now), 'Offer ends in 5 hours');
      expect(offer(endsIn: const Duration(minutes: 20, seconds: 30)).countdown(now), 'Offer ends in 20 minutes');
      expect(offer().endsLabel, startsWith('Offer ends on '));
    });

    test('from the server', () {
      final o = PlanOffer.fromJson({
        'id': 'x',
        'plan_id': 'basic',
        'plan_name': 'Basic plan',
        'label': ' Diwali ',
        'offer_prices': {'1': 99, '12': 999.5, 'bad': 1},
        'starts_at': '2026-11-01T00:00:00Z',
        'ends_at': '2026-11-10T00:00:00Z',
        'target': 'selected',
        'target_libraries': ['a', 'b'],
        'notify': false,
        'status': 'scheduled',
        'libraries_paid': 3,
        'revenue': 1200,
      });
      expect(o.label, 'Diwali');
      expect(o.offerPrices, {1: 99.0, 12: 999.5});
      expect(o.target, OfferTarget.selected);
      expect(o.targetLibraries, ['a', 'b']);
      expect(o.status, OfferStatus.scheduled);
      expect(o.librariesPaid, 3);
    });

    test('Administration form: price above 0 and below normal', () {
      expect(XOfferForm.validatePrice('', 149), isNull); // empty = keep normal price
      expect(XOfferForm.validatePrice('0', 149), 'Must be more than ₹0');
      expect(XOfferForm.validatePrice('149', 149), 'Must be less than ₹149');
      expect(XOfferForm.validatePrice('99', 149), isNull);
    });
  });

  group('Library: plans with an offer', () {
    Widget plans() => const Scaffold(body: SingleChildScrollView(child: XPlansView()));

    testWidgets('label, normal price struck through, offer price, end date and countdown', (tester) async {
      final repository = OfferRepository();
      await pumpWith(tester, plans(), await overrides(repository, lib: library()));
      expect(find.byKey(const ValueKey('offer_basic')), findsOneWidget);
      expect(find.text('New offer'), findsOneWidget);
      expect(find.text('Offer ends in 3 days'), findsOneWidget);
      expect(find.textContaining('Offer ends on '), findsOneWidget);
      expect(find.byKey(const ValueKey('offer_price_basic_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('offer_price_basic_3')), findsNothing); // 3 months: normal price
      expect(find.byKey(const ValueKey('offer_pro')), findsNothing); // other plans: no offer

      await tester.tap(find.byKey(const ValueKey('plan_basic_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quote_offer')), findsOneWidget);
      expect(find.textContaining('New offer applied'), findsOneWidget);
      expect(find.text('Pay ₹99'), findsOneWidget);
    });

    testWidgets('the offer ended before paying: the new price is shown and nothing is charged yet', (tester) async {
      final repository = OfferRepository();
      await pumpWith(tester, plans(), await overrides(repository, lib: library()));
      await tester.tap(find.byKey(const ValueKey('plan_basic_1')));
      await tester.pumpAndSettle();
      expect(find.text('Pay ₹99'), findsOneWidget);

      repository.offerOn = false; // the offer ends on the server
      await tester.tap(find.text('Pay ₹99'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('The price has changed'), findsOneWidget);
      expect(find.textContaining('The offer has ended. The price is now ₹149.'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(repository.orders, isEmpty);
      expect(find.text('Pay ₹149'), findsOneWidget);
      expect(find.byKey(const ValueKey('offer_basic')), findsNothing);
    });

    testWidgets('no offer: normal prices only', (tester) async {
      final repository = OfferRepository()..offerOn = false;
      await pumpWith(tester, plans(), await overrides(repository, lib: library()));
      expect(find.byKey(const ValueKey('offer_basic')), findsNothing);
      expect(find.text('Monthly · ₹149'), findsOneWidget);
    });

    testWidgets('a plan card with an ended offer shows normal prices', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: XPlanCard(
              plan: basic,
              seatsInUse: 10,
              onSelect: (_) {},
              offer: offer(endsIn: const Duration(minutes: -5)),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('offer_basic')), findsNothing);
      expect(find.text('Monthly · ₹149'), findsOneWidget);
    });

    testWidgets('quote box without an offer has no offer line', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: XQuoteBox(
              quote: SubscriptionQuote(
                type: PaymentType.renewal,
                planName: 'Basic plan',
                months: 1,
                planPrice: 149,
                amount: 149,
                startsAt: DateTime.now(),
                endsAt: DateTime.now().add(const Duration(days: 30)),
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('quote_offer')), findsNothing);
    });
  });

  group('Administration', () {
    final now = DateTime.now();
    final active = PlanOffer(
      id: 'a1',
      planId: 'basic',
      label: 'New offer',
      offerPrices: const {1: 99},
      startsAt: now.subtract(const Duration(days: 1)),
      endsAt: now.add(const Duration(days: 4)),
      createdByName: 'Admin Asha',
      librariesPaid: 2,
      revenue: 198,
    );
    final scheduled = PlanOffer(
      id: 's1',
      planId: 'basic',
      label: 'Diwali',
      offerPrices: const {12: 999},
      startsAt: now.add(const Duration(days: 10)),
      endsAt: now.add(const Duration(days: 20)),
      target: OfferTarget.selected,
      targetLibraries: const ['lib1'],
    );
    final ended = PlanOffer(
      id: 'e1',
      planId: 'basic',
      offerPrices: const {1: 119},
      startsAt: now.subtract(const Duration(days: 30)),
      endsAt: now.subtract(const Duration(days: 20)),
      status: OfferStatus.ended,
    );

    testWidgets('plan list badge: active till and scheduled from', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: XPlanOfferBadge(offers: [active, scheduled, ended])),
        ),
      );
      expect(find.textContaining('Offer active till'), findsOneWidget);
      expect(find.textContaining('Scheduled from'), findsOneWidget);
    });

    for (final dark in [false, true]) {
      testWidgets('offers screen: current, scheduled and past offers; the form (${dark ? 'dark' : 'light'})', (
        tester,
      ) async {
        tester.view
          ..physicalSize = const Size(360, 2400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...await baseOverrides(),
              adminOffersProvider.overrideWith((ref) async => [active, scheduled, ended]),
            ],
            child: MaterialApp(
              theme: dark ? XAppTheme.darkTheme : XAppTheme.lightTheme,
              home: const AdminPlanOffersScreen(plan: basic),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Active'), findsOneWidget);
        expect(find.text('Scheduled'), findsOneWidget);
        expect(find.text('Ended'), findsOneWidget);
        expect(find.textContaining('2 libraries paid · ₹198 revenue'), findsOneWidget);
        expect(find.byKey(const ValueKey('offer_edit_a1')), findsOneWidget);
        expect(find.byKey(const ValueKey('offer_edit_e1')), findsNothing); // past offers are history only

        await tester.tap(find.byKey(const ValueKey('new_offer')));
        await tester.pumpAndSettle();
        for (final m in basic.durations) {
          expect(find.byKey(ValueKey('offer_price_$m')), findsOneWidget);
        }
        expect(find.text('Starts now (tap to schedule)'), findsOneWidget);
        for (final t in OfferTarget.values) {
          expect(find.byKey(ValueKey('offer_target_${t.value}')), findsOneWidget);
        }
        await tester.tap(find.byKey(const ValueKey('offer_save')));
        await tester.pumpAndSettle();
        expect(find.text('Enter an offer price for at least one period.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
