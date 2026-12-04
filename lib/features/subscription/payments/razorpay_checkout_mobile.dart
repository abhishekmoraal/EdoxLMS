import 'dart:async';

import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../../../utils/constants/colors.dart';
import 'checkout_types.dart';

XRazorpayCheckout createRazorpayCheckout() => _MobileCheckout();

/// -- Razorpay's Android / iOS SDK.
class _MobileCheckout implements XRazorpayCheckout {
  @override
  Future<CheckoutResult> open(CheckoutOptions options) {
    final completer = Completer<CheckoutResult>();
    final razorpay = Razorpay();
    void finish(CheckoutResult result) {
      if (!completer.isCompleted) completer.complete(result);
    }

    razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) {
      finish(CheckoutSuccess(paymentId: r.paymentId ?? '', orderId: r.orderId ?? '', signature: r.signature ?? ''));
    });
    razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
      finish(
        r.code == Razorpay.PAYMENT_CANCELLED
            ? const CheckoutCancelled()
            : CheckoutFailed(r.message?.isNotEmpty == true ? r.message! : 'The payment could not be completed.'),
      );
    });
    razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse _) {});

    razorpay.open({
      'key': options.keyId,
      'amount': options.amountPaise,
      'currency': 'INR',
      'order_id': options.razorpayOrderId,
      'name': options.name,
      'description': options.description,
      if (options.contact != null) 'prefill': {'contact': options.contact},
      'theme': {'color': _hex(XColors.primary.toARGB32())},
    });
    return completer.future.whenComplete(razorpay.clear);
  }
}

String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
