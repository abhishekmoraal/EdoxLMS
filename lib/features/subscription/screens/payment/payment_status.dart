import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../data/repositories/subscription/subscription_repository.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../controllers/payment_controller.dart';
import '../../models/subscription_models.dart';

/// -- After paying: waits for Razorpay's webhook (the only thing that applies a payment), then shows success with the
/// new end date or seat limit; failure with Retry; or "pending" when Razorpay has not confirmed yet.
class PaymentStatusScreen extends ConsumerStatefulWidget {
  const PaymentStatusScreen({super.key, required this.orderId, this.failedMessage, this.fromApp = false});

  final String orderId;

  /// Razorpay's message when the checkout reported a failure.
  final String? failedMessage;

  /// Paid on the website from the app: show "Back to app".
  final bool fromApp;

  /// How often and how long the screen checks the order.
  static const pollEvery = Duration(seconds: 2);
  static const maxChecks = 45;

  @override
  ConsumerState<PaymentStatusScreen> createState() => _PaymentStatusScreenState();
}

class _PaymentStatusScreenState extends ConsumerState<PaymentStatusScreen> {
  Timer? _timer;
  SubscriptionOrderModel? _order;
  LibrarySubscriptionModel? _subscription;
  int _checks = 0;
  bool _refreshed = false;

  @override
  void initState() {
    super.initState();
    if (widget.failedMessage == null) {
      _check();
      _timer = Timer.periodic(PaymentStatusScreen.pollEvery, (_) => _check());
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final order = await ref.read(subscriptionRepositoryProvider).fetchOrder(widget.orderId);
    if (mounted) setState(() => _order = order);
  }

  Future<void> _check() async {
    _checks++;
    try {
      final repository = ref.read(subscriptionRepositoryProvider);
      final order = await repository.fetchOrder(widget.orderId);
      if (order != null && order.isPaid && !_refreshed) {
        _refreshed = true;
        ref.read(paymentControllerProvider).refresh();
        _subscription = await repository.fetchSubscription(order.libraryId);
      }
      if (!mounted) return;
      setState(() => _order = order);
      final done = order == null || order.isPaid || order.isFailed || !order.isConfirming;
      if (done || _checks >= PaymentStatusScreen.maxChecks) _timer?.cancel();
    } catch (_) {
      if (_checks >= PaymentStatusScreen.maxChecks) _timer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final failed = widget.failedMessage != null || (order?.isFailed ?? false);
    final paid = order?.isPaid ?? false;
    final waiting = !paid && !failed && (_timer?.isActive ?? false);

    return Scaffold(
      appBar: const XAppBar(title: Text('Payment'), showBackArrow: true),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: paid
                ? _Success(order: order!, subscription: _subscription, fromApp: widget.fromApp)
                : failed
                ? _Failed(order: order, message: widget.failedMessage ?? order?.failureReason, fromApp: widget.fromApp)
                : _Pending(waiting: waiting, onCheck: _restart),
          ),
        ),
      ),
    );
  }

  void _restart() {
    _checks = 0;
    _timer?.cancel();
    _check();
    _timer = Timer.periodic(PaymentStatusScreen.pollEvery, (_) => _check());
    setState(() {});
  }
}

class _Pending extends StatelessWidget {
  const _Pending({required this.waiting, required this.onCheck});

  final bool waiting;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      key: const ValueKey('payment_pending'),
      children: [
        if (waiting)
          const SizedBox(width: 48, height: 48, child: CircularProgressIndicator())
        else
          const Icon(Iconsax.timer_1, size: 56, color: XColors.warning),
        const SizedBox(height: XSizes.spaceBtwItems),
        Text(waiting ? 'Confirming your payment' : 'Payment pending', style: textTheme.headlineSmall),
        const SizedBox(height: XSizes.sm),
        Text(
          waiting
              ? 'Waiting for Razorpay to confirm the payment. This usually takes a few seconds.'
              : 'Razorpay has not confirmed the payment yet. Your subscription updates automatically as soon as it '
                    'does. If money was taken and nothing changes within an hour, contact EDOX support.',
          textAlign: TextAlign.center,
          style: textTheme.labelMedium,
        ),
        if (!waiting) ...[
          const SizedBox(height: XSizes.spaceBtwSections),
          OutlinedButton.icon(onPressed: onCheck, icon: const Icon(Iconsax.refresh), label: const Text('Check again')),
        ],
      ],
    );
  }
}

class _Success extends StatelessWidget {
  const _Success({required this.order, this.subscription, required this.fromApp});

  final SubscriptionOrderModel order;
  final LibrarySubscriptionModel? subscription;
  final bool fromApp;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    String day(DateTime t) => XHelperFunctions.formatInIndia(t, 'dd MMM yyyy');
    final scheduled =
        order.periodStart != null && order.periodStart!.isAfter(DateTime.now().add(const Duration(minutes: 1)));
    final detail = switch (order.type) {
      PaymentType.extraSeats =>
        'New seat limit: ${subscription?.seatLimit ?? '-'} seats, until ${order.periodEnd == null ? '-' : day(order.periodEnd!)}.',
      _ when scheduled =>
        '${order.planName} starts on ${day(order.periodStart!)} and is valid until ${day(order.periodEnd!)}.',
      _ => 'Valid until ${order.periodEnd == null ? '-' : day(order.periodEnd!)}.',
    };
    return Column(
      key: const ValueKey('payment_success'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Iconsax.tick_circle, size: 64, color: XColors.success),
        const SizedBox(height: XSizes.spaceBtwItems),
        Text('Payment successful', textAlign: TextAlign.center, style: textTheme.headlineSmall),
        const SizedBox(height: XSizes.sm),
        Text(
          '${order.title} · ${XHelperFunctions.formatRupees(order.amount)}',
          textAlign: TextAlign.center,
          style: textTheme.titleMedium,
        ),
        Text(detail, key: const ValueKey('payment_detail'), textAlign: TextAlign.center, style: textTheme.bodyMedium),
        if (order.razorpayPaymentId != null)
          Text('Payment id: ${order.razorpayPaymentId}', textAlign: TextAlign.center, style: textTheme.labelSmall),
        const SizedBox(height: XSizes.spaceBtwSections),
        if (fromApp)
          ElevatedButton.icon(
            onPressed: () => XLauncher.openUrl(XRoutes.appSubscriptionLink),
            icon: const Icon(Iconsax.mobile),
            label: const Text('Back to app'),
          )
        else
          ElevatedButton(onPressed: () => context.go(XRoutes.subscription), child: const Text('Done')),
      ],
    );
  }
}

class _Failed extends ConsumerWidget {
  const _Failed({this.order, this.message, required this.fromApp});

  final SubscriptionOrderModel? order;
  final String? message;
  final bool fromApp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      key: const ValueKey('payment_failed'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Iconsax.close_circle, size: 64, color: XColors.error),
        const SizedBox(height: XSizes.spaceBtwItems),
        Text('Payment failed', textAlign: TextAlign.center, style: textTheme.headlineSmall),
        const SizedBox(height: XSizes.sm),
        Text(
          '${message?.isNotEmpty == true ? '$message ' : ''}Nothing was changed. If money was taken, Razorpay returns it '
          'automatically.',
          textAlign: TextAlign.center,
          style: textTheme.labelMedium,
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
        if (order != null)
          XAsyncButton(
            label: 'Retry',
            icon: Iconsax.refresh,
            errorTitle: 'Could not start the payment',
            onPressed: () async {
              final router = GoRouter.of(context);
              final outcome = await ref.read(paymentControllerProvider).pay(order!.intent);
              switch (outcome) {
                case PaymentStarted(:final orderId):
                  router.pushReplacement(XRoutes.payment(orderId, fromApp: fromApp));
                case PaymentFailedOutcome(:final orderId, :final message):
                  router.pushReplacement(XRoutes.payment(orderId, failed: message, fromApp: fromApp));
                default:
                  break;
              }
            },
          ),
        const SizedBox(height: XSizes.sm),
        TextButton(
          onPressed: () => fromApp ? XLauncher.openUrl(XRoutes.appSubscriptionLink) : context.go(XRoutes.subscription),
          child: Text(fromApp ? 'Back to app' : 'Back to subscription'),
        ),
      ],
    );
  }
}
