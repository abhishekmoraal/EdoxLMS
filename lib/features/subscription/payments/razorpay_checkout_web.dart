import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'checkout_types.dart';

XRazorpayCheckout createRazorpayCheckout() => _WebCheckout();

@JS('Razorpay')
extension type _Razorpay._(JSObject _) implements JSObject {
  external factory _Razorpay(JSObject options);
  external void open();
  external void on(String event, JSFunction handler);
}

/// -- Razorpay's checkout.js (loaded once, from Razorpay).
class _WebCheckout implements XRazorpayCheckout {
  static Future<void>? _loading;

  static Future<void> _load() {
    if (globalContext.has('Razorpay')) return Future.value();
    return _loading ??= () {
      final done = Completer<void>();
      final script = web.HTMLScriptElement()
        ..src = 'https://checkout.razorpay.com/v1/checkout.js'
        ..async = true;
      script.onload = ((web.Event _) => done.complete()).toJS;
      script.onerror = ((web.Event _) {
        _loading = null;
        done.completeError('Could not load Razorpay. Check the internet connection and try again.');
      }).toJS;
      web.document.head!.append(script);
      return done.future;
    }();
  }

  @override
  Future<CheckoutResult> open(CheckoutOptions options) async {
    await _load();
    final completer = Completer<CheckoutResult>();
    String? lastError;
    void finish(CheckoutResult result) {
      if (!completer.isCompleted) completer.complete(result);
    }

    String text(JSObject object, String key) => (object.getProperty<JSAny?>(key.toJS) as JSString?)?.toDart ?? '';

    final prefill = JSObject();
    if (options.contact != null) prefill.setProperty('contact'.toJS, options.contact!.toJS);
    final theme = JSObject()..setProperty('color'.toJS, '#1E9E6A'.toJS);
    final modal = JSObject()
      ..setProperty(
        'ondismiss'.toJS,
        (() => finish(lastError == null ? const CheckoutCancelled() : CheckoutFailed(lastError!))).toJS,
      );
    final settings = JSObject()
      ..setProperty('key'.toJS, options.keyId.toJS)
      ..setProperty('amount'.toJS, options.amountPaise.toJS)
      ..setProperty('currency'.toJS, 'INR'.toJS)
      ..setProperty('order_id'.toJS, options.razorpayOrderId.toJS)
      ..setProperty('name'.toJS, options.name.toJS)
      ..setProperty('description'.toJS, options.description.toJS)
      ..setProperty('prefill'.toJS, prefill)
      ..setProperty('theme'.toJS, theme)
      ..setProperty('modal'.toJS, modal)
      ..setProperty(
        'handler'.toJS,
        ((JSObject response) => finish(
          CheckoutSuccess(
            paymentId: text(response, 'razorpay_payment_id'),
            orderId: text(response, 'razorpay_order_id'),
            signature: text(response, 'razorpay_signature'),
          ),
        )).toJS,
      );

    final razorpay = _Razorpay(settings);
    // A failed attempt keeps the checkout open so the owner can try again; it counts as failed only when closed.
    razorpay.on(
      'payment.failed',
      ((JSObject response) {
        final error = response.getProperty<JSObject?>('error'.toJS);
        lastError = error == null ? 'The payment failed.' : text(error, 'description');
      }).toJS,
    );
    razorpay.open();
    return completer.future;
  }
}
