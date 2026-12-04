import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'checkout_types.dart';
import 'razorpay_checkout_mobile.dart' if (dart.library.js_interop) 'razorpay_checkout_web.dart';

export 'checkout_types.dart';

/// -- Razorpay Checkout for this platform (tests replace it with a fake).
final razorpayCheckoutProvider = Provider<XRazorpayCheckout>((ref) => createRazorpayCheckout());
