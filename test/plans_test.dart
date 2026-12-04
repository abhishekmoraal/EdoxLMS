import 'package:edoxlms/data/repositories/subscription/subscription_repository.dart';
import 'package:edoxlms/features/app_control/controllers/app_config_controller.dart';
import 'package:edoxlms/features/app_control/models/app_config.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/personalization/screens/subscription/subscription.dart';
import 'package:edoxlms/features/seats/controllers/seat_controller.dart';
import 'package:edoxlms/features/seats/models/seat_models.dart';
import 'package:edoxlms/features/subscription/controllers/payment_controller.dart';
import 'package:edoxlms/features/subscription/models/plan_models.dart';
import 'package:edoxlms/features/subscription/models/subscription_models.dart';
import 'package:edoxlms/features/subscription/payments/razorpay_checkout.dart';
import 'package:edoxlms/features/subscription/screens/extra_seats/extra_seats_sheet.dart';
import 'package:edoxlms/features/subscription/screens/payment/payment_status.dart';
import 'package:edoxlms/features/subscription/screens/payment/web_pay.dart';
import 'package:edoxlms/features/subscription/screens/plans/widgets/plans_view.dart';
import 'package:edoxlms/features/subscription/screens/widgets/seat_limit_dialog.dart';
import 'package:edoxlms/utils/popups/loaders.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers/test_app.dart';

/// Administration's plans: Basic includes 50 seats, ₹2 per extra seat per month; Pro includes 100, no extra seats.
const basic = SubscriptionPlanModel(
  id: 'basic',
  name: 'Basic plan',
  prices: {1: 149, 3: 399, 6: 799, 12: 1499},
  includedSeats: 50,
  extraSeatFee: 2,
);
const pro = SubscriptionPlanModel(
  id: 'pro',
  name: 'Pro plan',
  prices: {1: 249, 3: 699},
  includedSeats: 100,
  allowExtraSeats: false,
);
const small = SubscriptionPlanModel(
  id: 'small',
  name: 'Small',
  prices: {1: 99},
  includedSeats: 20,
  allowExtraSeats: false,
);

DateTime inDays(num days) => DateTime.now().add(Duration(minutes: (days * 24 * 60).round()));

LibrarySubscriptionModel subscription({
  bool trial = false,
  num endsInDays = 30,
  String? plan = 'basic',
  int extra = 0,
}) => LibrarySubscriptionModel(
  libraryId: 'lib1',
  planId: trial ? null : plan,
  isTrial: trial,
  startsAt: DateTime.now().subtract(const Duration(days: 1)),
  endsAt: inDays(endsInDays),
  includedSeats: trial ? null : 50,
  extraSeats: extra,
  status: trial ? SubscriptionStatus.trial : (endsInDays > 0 ? SubscriptionStatus.active : SubscriptionStatus.grace),
);

LibraryModel library({bool owner = true, num endsInDays = 30, bool trial = false}) => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Shiv Library',
  'is_trial': trial,
  'access_until': inDays(endsInDays).toUtc().toIso8601String(),
  'plan_name': trial ? null : 'Basic plan',
  'seat_limit': trial ? null : 50,
  'role': owner ? 'owner' : 'staff',
});

List<SeatModel> seats(int n) => [
  for (var i = 1; i <= n; i++) SeatModel(id: 's$i', series: 'A', number: i, label: 'A$i'),
];

/// The server's prices, worked out the same way as public.price_subscription (for these tests only).
class FakeSubscriptionRepository extends SubscriptionRepository {
  FakeSubscriptionRepository({required this.sub, this.used = 50, this.statuses = const ['paid']})
    : super(testSupabaseClient());

  LibrarySubscriptionModel sub;
  final int used;
  final List<String> statuses;
  final quotes = <PaymentIntent>[];
  final orders = <PaymentIntent>[];
  final verified = <String>[];
  final handoffs = <PaymentIntent>[];
  int _checks = 0;

  @override
  Future<List<SubscriptionPlanModel>> fetchActivePlans() async => const [basic, pro, small];

  @override
  Future<LibrarySubscriptionModel?> fetchSubscription(String libraryId) async => sub;

  @override
  Future<ScheduledPlanChangeModel?> fetchScheduledChange(String libraryId) async => null;

  @override
  Future<List<SubscriptionOrderModel>> fetchOrders(String libraryId, {int limit = 100}) async => const [];

  @override
  Future<List<SubscriptionHistoryModel>> fetchHistory(String libraryId) async => const [];

  @override
  Future<SubscriptionQuote> quote(String libraryId, PaymentIntent intent) async {
    quotes.add(intent);
    if (intent.type == PaymentType.extraSeats) {
      final days = sub.daysLeft;
      final amount = (intent.seats! * 2 * days / 30).ceilToDouble();
      return SubscriptionQuote(
        type: intent.type,
        seats: intent.seats!,
        extraSeats: intent.seats!,
        fee: 2,
        amount: amount,
        days: days,
        startsAt: DateTime.now(),
        endsAt: sub.endsAt,
      );
    }
    final plan = [basic, pro, small].firstWhere((p) => p.id == intent.planId);
    final extra = used > plan.includedSeats ? used - plan.includedSeats : 0;
    final later = intent.type == PaymentType.upgradeNextCycle || (sub.isTrial && !sub.hasEnded);
    final starts = later ? sub.endsAt : DateTime.now();
    return SubscriptionQuote(
      type: intent.type,
      planId: plan.id,
      planName: plan.name,
      months: intent.months,
      seats: used,
      extraSeats: extra,
      includedSeats: plan.includedSeats,
      fee: plan.extraSeatFee,
      planPrice: plan.prices[intent.months]!,
      extraAmount: extra * plan.extraSeatFee * intent.months!,
      amount: plan.prices[intent.months]! + extra * plan.extraSeatFee * intent.months!,
      startsAt: starts,
      endsAt: starts.add(Duration(days: 30 * intent.months!)),
      seatsInUse: used,
      scheduled: later,
      forfeits: intent.type == PaymentType.upgradeNow && !sub.hasEnded,
    );
  }

  @override
  Future<CreatedOrder> createOrder(String libraryId, PaymentIntent intent, {required String platform}) async {
    orders.add(intent);
    return CreatedOrder(
      orderId: 'order${orders.length}',
      quote: await quote(libraryId, intent),
      razorpayOrderId: 'order_rzp',
      keyId: 'key_public',
      amountPaise: 400,
    );
  }

  @override
  Future<String> verifyPayment({
    required String orderId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    verified.add(razorpayPaymentId);
    return 'verified';
  }

  @override
  Future<String> createWebHandoff(String libraryId, PaymentIntent intent) async {
    handoffs.add(intent);
    return 'https://edox.example/pay?token=one-time';
  }

  @override
  Future<({String libraryId, PaymentIntent intent})> redeemWebHandoff(String token) async {
    if (token == 'good-token') {
      return (libraryId: 'lib1', intent: const PaymentIntent(type: PaymentType.extraSeats, seats: 2));
    }
    throw const PaymentException(
      'This payment link has expired or was already used. Please tap Pay again in the app.',
      code: 'expired',
    );
  }

  @override
  Future<SubscriptionOrderModel?> fetchOrder(String orderId) async {
    final status = statuses[_checks < statuses.length ? _checks : statuses.length - 1];
    _checks++;
    return SubscriptionOrderModel(
      id: orderId,
      libraryId: 'lib1',
      type: PaymentType.extraSeats,
      seats: 2,
      amount: 4,
      status: status,
      source: 'razorpay',
      razorpayPaymentId: status == 'paid' ? 'pay_123' : null,
      failureReason: status == 'failed' ? 'Card declined' : null,
      periodEnd: sub.endsAt,
      createdAt: DateTime.now(),
    );
  }
}

class FakeCheckout implements XRazorpayCheckout {
  FakeCheckout(this.result);

  final CheckoutResult result;
  final opened = <CheckoutOptions>[];

  @override
  Future<CheckoutResult> open(CheckoutOptions options) async {
    opened.add(options);
    return result;
  }
}

Future<List<dynamic>> overrides(
  FakeSubscriptionRepository repository, {
  LibraryModel? lib,
  AppConfig config = const AppConfig(),
  FakeCheckout? checkout,
  List<String>? opened,
}) async => [
  ...await baseOverrides(),
  currentLibraryProvider.overrideWithValue(lib ?? library()),
  subscriptionRepositoryProvider.overrideWithValue(repository),
  seatsProvider.overrideWith((ref) async => seats(repository.used)),
  appConfigProvider.overrideWith((ref) async => config),
  razorpayCheckoutProvider.overrideWithValue(
    checkout ?? FakeCheckout(const CheckoutSuccess(paymentId: 'pay_1', orderId: 'order_rzp', signature: 'sig')),
  ),
  urlOpenerProvider.overrideWithValue((url) async {
    opened?.add(url);
    return true;
  }),
];

/// Pumps [home] in a router that records the payment pages it opens.
Future<List<String>> pumpWith(
  WidgetTester tester,
  Widget home,
  List<dynamic> overrides, {
  bool settle = true,
  double width = 420,
  ThemeMode mode = ThemeMode.light,
}) async {
  tester.view
    ..physicalSize = Size(width, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => home),
      GoRoute(
        path: '/payment/:id',
        builder: (context, state) {
          opened.add(state.uri.toString());
          return Scaffold(body: Text('Status ${state.uri}'));
        },
      ),
      GoRoute(
        path: '/plans',
        builder: (context, state) => const Scaffold(body: Text('Plans page')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp.router(
        routerConfig: router,
        scaffoldMessengerKey: XLoaders.messengerKey,
        theme: XAppTheme.lightTheme,
        darkTheme: XAppTheme.darkTheme,
        themeMode: mode,
      ),
    ),
  );
  settle ? await tester.pumpAndSettle() : await tester.pump();
  return opened;
}

Future<void> tapPay(WidgetTester tester) async {
  final pay = find.textContaining('Pay ₹');
  await tester.ensureVisible(pay.last);
  await tester.tap(pay.last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('Subscription models', () {
    test('trial has no seat limit; a plan has included + extra seats', () {
      expect(subscription(trial: true).seatLimit, isNull);
      expect(subscription(extra: 11).seatLimit, 61);
    });

    test('days left are rounded up, like the server', () {
      expect(subscription(endsInDays: 29.2).daysLeft, 30);
      expect(subscription(endsInDays: -1).daysLeft, 0);
    });

    test('extra-seat message as the spec words it', () {
      final quote = SubscriptionQuote(
        type: PaymentType.extraSeats,
        seats: 1,
        amount: 2,
        startsAt: DateTime.utc(2026, 11, 22),
        endsAt: DateTime.utc(2026, 12, 21, 12),
      );
      expect(quote.extraSeatsMessage, 'Your plan is valid until 21 Dec 2026. Extra amount for 1 seat: ₹2.');
    });

    test('payment type from the subscription and the chosen plan', () {
      PaymentType type(LibrarySubscriptionModel s, String plan, {bool now = false}) =>
          XPlansViewRules.typeFor(s, plan, upgradeNow: now);
      expect(type(subscription(trial: true), 'basic'), PaymentType.newPlan);
      expect(type(subscription(), 'basic'), PaymentType.renewal);
      expect(type(subscription(), 'pro'), PaymentType.upgradeNextCycle); // default
      expect(type(subscription(), 'pro', now: true), PaymentType.upgradeNow);
      expect(type(subscription(endsInDays: -1), 'pro'), PaymentType.upgradeNow); // ended: starts today
    });

    test('a failed order is retried with the same intent', () {
      final order = SubscriptionOrderModel(
        id: 'o1',
        type: PaymentType.renewal,
        planId: 'basic',
        planName: 'Basic plan',
        months: 3,
        amount: 465,
        status: 'failed',
        source: 'razorpay',
        createdAt: DateTime.now(),
      );
      expect(order.intent, const PaymentIntent(type: PaymentType.renewal, planId: 'basic', months: 3, seats: 0));
      expect(order.title, 'Basic plan · 3 months');
    });
  });

  group('Extra seats', () {
    testWidgets('the sheet shows the server price for the days left and pays only the new seats', (tester) async {
      final repository = FakeSubscriptionRepository(sub: subscription(endsInDays: 30));
      final opened = await pumpWith(
        tester,
        Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(onPressed: () => XExtraSeatsSheet.show(context, ref), child: const Text('open')),
          ),
        ),
        await overrides(repository),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quote_message')), findsOneWidget);
      expect(find.textContaining('Extra amount for 1 seat: ₹2.'), findsOneWidget);
      await tester.tap(find.byTooltip('One seat more'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Extra amount for 2 seats: ₹4.'), findsOneWidget);
      await tapPay(tester);
      await tester.pumpAndSettle();
      expect(repository.orders.single, const PaymentIntent(type: PaymentType.extraSeats, seats: 2));
      expect(repository.verified, ['pay_1']);
      expect(opened.single, '/payment/order1');
    });

    test('seat-limit dialog: buy extra seats only on a running paid plan, for the owner', () {
      expect(XSeatLimitDialog.options(subscription(), owner: true), (buyExtra: true, upgrade: true));
      expect(XSeatLimitDialog.options(subscription(trial: true), owner: true), (buyExtra: false, upgrade: true));
      expect(XSeatLimitDialog.options(subscription(endsInDays: -1), owner: true), (buyExtra: false, upgrade: true));
      expect(XSeatLimitDialog.options(subscription(), owner: false), (buyExtra: false, upgrade: false));
    });
  });

  group('Plans', () {
    Widget plans() => const Scaffold(body: SingleChildScrollView(child: XPlansView()));

    testWidgets('trial -> plan: the seats above the plan are charged as extra seats; too small a plan is refused', (
      tester,
    ) async {
      final repository = FakeSubscriptionRepository(sub: subscription(trial: true, endsInDays: 5), used: 60);
      await pumpWith(tester, plans(), await overrides(repository, lib: library(trial: true, endsInDays: 5)));
      expect(find.text('Your library has 60 seats. This plan allows 20.'), findsOneWidget);
      expect(find.text('Your 60 seats need 10 extra seats on this plan.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plan_basic_1')));
      await tester.pumpAndSettle();
      expect(repository.quotes.last.type, PaymentType.newPlan);
      expect(find.text('10 extra seats × ₹2 × 1 month'), findsOneWidget);
      expect(find.text('₹169'), findsOneWidget);
      expect(find.textContaining('Starts on'), findsOneWidget); // bought during the trial
    });

    testWidgets('upgrade: from next cycle by default; upgrade now warns before paying', (tester) async {
      final repository = FakeSubscriptionRepository(sub: subscription());
      await pumpWith(tester, plans(), await overrides(repository));
      await tester.tap(find.byKey(const ValueKey('plan_pro_1')));
      await tester.pumpAndSettle();
      expect(repository.quotes.last.type, PaymentType.upgradeNextCycle);
      expect(find.textContaining('starts automatically on'), findsOneWidget);

      await tester.tap(find.text('Upgrade now'));
      await tester.pumpAndSettle();
      expect(repository.quotes.last.type, PaymentType.upgradeNow);
      expect(find.text(SubscriptionQuote.forfeitWarning), findsOneWidget);
      await tapPay(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.descendant(of: find.byType(AlertDialog), matching: find.text(SubscriptionQuote.forfeitWarning)),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repository.orders, isEmpty); // nothing paid without accepting the warning
    });

    testWidgets('renewal of the current plan', (tester) async {
      final repository = FakeSubscriptionRepository(sub: subscription(), used: 61);
      await pumpWith(tester, plans(), await overrides(repository));
      await tester.tap(find.byKey(const ValueKey('plan_basic_3')));
      await tester.pumpAndSettle();
      expect(repository.quotes.last, const PaymentIntent(type: PaymentType.renewal, planId: 'basic', months: 3));
      expect(find.text('₹465'), findsOneWidget); // 399 + 11 extra seats x ₹2 x 3 months
    });
  });

  group('Payment modes', () {
    testWidgets('payments off: plan details but no Pay button', (tester) async {
      final repository = FakeSubscriptionRepository(sub: subscription());
      await pumpWith(
        tester,
        const SubscriptionScreen(),
        await overrides(repository, config: const AppConfig(paymentModes: {'android': PaymentMode.off})),
      );
      expect(find.byKey(const ValueKey('payments_off')), findsOneWidget);
      expect(find.text('Renew'), findsNothing);
      expect(find.textContaining('Valid until'), findsOneWidget);
    });

    test('payment on web from the app opens the website with a one-time link', () async {
      final repository = FakeSubscriptionRepository(sub: subscription());
      final opened = <String>[];
      final container = ProviderContainer(
        overrides: (await overrides(
          repository,
          config: const AppConfig(paymentModes: {'android': PaymentMode.web}),
          opened: opened,
        )).cast(),
      );
      addTearDown(container.dispose);
      XPlatform.override = 'android';
      addTearDown(() => XPlatform.override = null);
      final outcome = await container
          .read(paymentControllerProvider)
          .pay(const PaymentIntent(type: PaymentType.extraSeats, seats: 1));
      expect(outcome, isA<PaymentOpenedOnWeb>());
      expect(repository.handoffs.single.seats, 1);
      expect(opened, ['https://edox.example/pay?token=one-time']);
      expect(repository.orders, isEmpty);
    });

    test('the website always pays with Razorpay ("payment on web" means Razorpay there)', () {
      const config = AppConfig(paymentModes: {'web': PaymentMode.web, 'ios': PaymentMode.off});
      expect(config.paymentModeFor('web'), PaymentMode.razorpay);
      expect(config.paymentModeFor('ios'), PaymentMode.off);
      expect(config.paymentModeFor('android'), PaymentMode.razorpay);
    });

    test('payments off refuses in the controller too', () async {
      final container = ProviderContainer(
        overrides: (await overrides(
          FakeSubscriptionRepository(sub: subscription()),
          config: const AppConfig(paymentModes: {'android': PaymentMode.off}),
        )).cast(),
      );
      addTearDown(container.dispose);
      XPlatform.override = 'android';
      addTearDown(() => XPlatform.override = null);
      expect(
        () =>
            container.read(paymentControllerProvider).pay(const PaymentIntent(type: PaymentType.extraSeats, seats: 1)),
        throwsA(isA<PaymentException>().having((e) => e.paymentsOff, 'payments off', isTrue)),
      );
    });

    test('a failed or cancelled checkout is not verified and changes nothing', () async {
      for (final result in const [CheckoutFailed('Card declined'), CheckoutCancelled()]) {
        final repository = FakeSubscriptionRepository(sub: subscription());
        final container = ProviderContainer(
          overrides: (await overrides(repository, checkout: FakeCheckout(result))).cast(),
        );
        final outcome = await container
            .read(paymentControllerProvider)
            .pay(const PaymentIntent(type: PaymentType.extraSeats, seats: 1));
        expect(repository.verified, isEmpty);
        expect(outcome, result is CheckoutFailed ? isA<PaymentFailedOutcome>() : isA<PaymentCancelledOutcome>());
        container.dispose();
      }
    });
  });

  group('Payment status', () {
    testWidgets('pending until the webhook marks it paid, then the new seat limit', (tester) async {
      final repository = FakeSubscriptionRepository(
        sub: subscription(extra: 2),
        statuses: ['verified', 'verified', 'paid'],
      );
      await pumpWith(tester, const PaymentStatusScreen(orderId: 'o1'), await overrides(repository), settle: false);
      await tester.pump();
      expect(find.byKey(const ValueKey('payment_pending')), findsOneWidget);
      await tester.pump(PaymentStatusScreen.pollEvery);
      await tester.pump(PaymentStatusScreen.pollEvery);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('payment_success')), findsOneWidget);
      expect(find.textContaining('New seat limit: 52 seats'), findsOneWidget);
    });

    testWidgets('failed payment: nothing changed, Retry', (tester) async {
      final repository = FakeSubscriptionRepository(sub: subscription(), statuses: ['failed']);
      await pumpWith(
        tester,
        const PaymentStatusScreen(orderId: 'o1', failedMessage: 'Card declined.'),
        await overrides(repository),
      );
      expect(find.byKey(const ValueKey('payment_failed')), findsOneWidget);
      expect(find.textContaining('Nothing was changed'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('Website payment page (payment on web)', () {
    testWidgets('a used or expired link is refused', (tester) async {
      final repository = FakeSubscriptionRepository(sub: subscription());
      await pumpWith(tester, const WebPayScreen(token: 'old-token'), await overrides(repository));
      expect(find.byKey(const ValueKey('web_pay_error')), findsOneWidget);
      expect(find.textContaining('expired or was already used'), findsOneWidget);
      expect(find.text('Back to app'), findsOneWidget);
    });

    testWidgets('a good link opens that library and shows what to pay, without another OTP', (tester) async {
      final repository = FakeSubscriptionRepository(sub: subscription(endsInDays: 30));
      await pumpWith(tester, const WebPayScreen(token: 'good-token'), await overrides(repository));
      expect(find.byKey(const ValueKey('web_pay_ready')), findsOneWidget);
      expect(find.textContaining('Extra amount for 2 seats: ₹4.'), findsOneWidget);
      expect(find.text('Pay ₹4'), findsOneWidget);
    });
  });

  group('Small phone (320 px), light and dark', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('subscription, plans and payment screens fit (${mode.name})', (tester) async {
        final screens = <Widget>[
          const SubscriptionScreen(),
          const Scaffold(body: SingleChildScrollView(child: XPlansView())),
          const PaymentStatusScreen(orderId: 'o1', failedMessage: 'Card declined.'),
        ];
        for (final screen in screens) {
          final repository = FakeSubscriptionRepository(sub: subscription(extra: 11), used: 61);
          await pumpWith(tester, screen, await overrides(repository), width: 320, mode: mode);
          expect(tester.takeException(), isNull, reason: '${screen.runtimeType}');
        }
      });
    }
  });
}
