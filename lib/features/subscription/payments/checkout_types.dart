/// -- What Razorpay Checkout needs (all from the create_order Edge Function; the key is the public key id).
class CheckoutOptions {
  const CheckoutOptions({
    required this.keyId,
    required this.razorpayOrderId,
    required this.amountPaise,
    this.name = 'EDOX Library',
    this.description = '',
    this.contact,
  });

  final String keyId, razorpayOrderId, name, description;
  final int amountPaise;
  final String? contact;
}

/// -- How the checkout ended.
sealed class CheckoutResult {
  const CheckoutResult();
}

/// Paid: these go to verify_payment (the webhook still decides).
class CheckoutSuccess extends CheckoutResult {
  const CheckoutSuccess({required this.paymentId, required this.orderId, required this.signature});

  final String paymentId, orderId, signature;
}

class CheckoutFailed extends CheckoutResult {
  const CheckoutFailed(this.message);

  final String message;
}

/// Closed without paying.
class CheckoutCancelled extends CheckoutResult {
  const CheckoutCancelled();
}

/// -- Opens Razorpay Checkout (mobile SDK on Android / iOS, checkout.js on the web).
abstract class XRazorpayCheckout {
  Future<CheckoutResult> open(CheckoutOptions options);
}
