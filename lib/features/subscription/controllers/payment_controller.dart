import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/subscription/subscription_repository.dart';
import '../../../utils/helpers/launcher_helper.dart';
import '../../app_control/controllers/app_config_controller.dart';
import '../../app_control/models/app_config.dart';
import '../../library/controllers/library_controller.dart';
import '../models/subscription_models.dart';
import '../payments/razorpay_checkout.dart';
import 'subscription_controller.dart';

/// -- How a payment attempt ended (the screen decides what to show).
sealed class PaymentOutcome {
  const PaymentOutcome();
}

/// Paid (or free): show the payment status screen, which waits for Razorpay's webhook.
class PaymentStarted extends PaymentOutcome {
  const PaymentStarted(this.orderId);

  final String orderId;
}

/// Razorpay said the payment failed; nothing was changed.
class PaymentFailedOutcome extends PaymentOutcome {
  const PaymentFailedOutcome(this.orderId, this.message);

  final String orderId, message;
}

/// The owner closed the checkout.
class PaymentCancelledOutcome extends PaymentOutcome {
  const PaymentCancelledOutcome();
}

/// "Payment on web": the website's payment page was opened in the browser.
class PaymentOpenedOnWeb extends PaymentOutcome {
  const PaymentOpenedOnWeb();
}

/// -- Opens a link in the browser (tests replace it).
final urlOpenerProvider = Provider<Future<bool> Function(String url)>((ref) => XLauncher.openUrl);

final paymentControllerProvider = Provider<PaymentController>(PaymentController.new);

/// -- One flow for every subscription payment: plan after trial, renewal, extra seats, upgrade next cycle, upgrade
/// now. The server prices the order (create_order), Razorpay takes the money, verify_payment checks the signature and
/// only the webhook applies the change.
class PaymentController {
  PaymentController(this._ref);

  final Ref _ref;

  SubscriptionRepository get _repository => _ref.read(subscriptionRepositoryProvider);

  /// The payment mode Administration set for this platform.
  Future<PaymentMode> paymentMode() async => (await _ref.read(appConfigProvider.future)).paymentMode;

  Future<PaymentOutcome> pay(PaymentIntent intent, {String? libraryId}) async {
    final id = libraryId ?? _ref.read(currentLibraryIdProvider);
    if (id == null) throw 'Open a library first.';
    final platform = XPlatform.current;
    final mode = await paymentMode();

    if (mode == PaymentMode.off) {
      throw const PaymentException(
        'Online payments are turned off. Please contact EDOX support.',
        code: 'payments_off',
      );
    }
    // Android / iOS set to "Payment on web": open the website already logged in (one-time link).
    if (mode == PaymentMode.web && XPlatform.isMobileApp) {
      final url = await _repository.createWebHandoff(id, intent);
      await _ref.read(urlOpenerProvider)(url);
      return const PaymentOpenedOnWeb();
    }

    final order = await _repository.createOrder(id, intent, platform: platform);
    if (order.paid) {
      refreshSubscriptionData(_ref);
      return PaymentStarted(order.orderId);
    }

    final result = await _ref
        .read(razorpayCheckoutProvider)
        .open(
          CheckoutOptions(
            keyId: order.keyId!,
            razorpayOrderId: order.razorpayOrderId!,
            amountPaise: order.amountPaise,
            description: order.description,
            contact: order.contact,
          ),
        );
    switch (result) {
      case CheckoutSuccess():
        try {
          await _repository.verifyPayment(
            orderId: order.orderId,
            razorpayOrderId: result.orderId.isEmpty ? order.razorpayOrderId! : result.orderId,
            razorpayPaymentId: result.paymentId,
            razorpaySignature: result.signature,
          );
        } catch (_) {
          // The webhook still applies a real payment; the status screen waits for it.
        }
        return PaymentStarted(order.orderId);
      case CheckoutFailed():
        return PaymentFailedOutcome(order.orderId, result.message);
      case CheckoutCancelled():
        return const PaymentCancelledOutcome();
    }
  }

  /// Cancels a scheduled plan change (refunded in full when it was paid).
  Future<String> cancelPlanChange(String changeId) async {
    final message = await _repository.cancelPlanChange(changeId);
    refreshSubscriptionData(_ref);
    return message;
  }

  void refresh() => refreshSubscriptionData(_ref);
}
