import 'package:flutter/foundation.dart';

/// -- How a platform's app takes subscription payments (Administration > Settings > Payments).
enum PaymentMode {
  /// Razorpay Checkout inside the app.
  razorpay('razorpay', 'Razorpay in app'),

  /// The app opens the website's payment page, already logged in.
  web('web', 'Payment on web'),

  /// Plans and the end date are shown, without a Pay button.
  off('off', 'Payments off');

  const PaymentMode(this.value, this.label);
  final String value;
  final String label;

  static PaymentMode fromValue(String? value) =>
      PaymentMode.values.firstWhere((m) => m.value == value, orElse: () => PaymentMode.razorpay);
}

/// -- android, ios or web (what the server calls the platform).
class XPlatform {
  XPlatform._();

  /// Tests set this to try other platforms.
  @visibleForTesting
  static String? override;

  static String get current {
    if (override != null) return override!;
    if (kIsWeb) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }

  static bool get isMobileApp => current != 'web';
}

/// -- Settings every app reads (public.get_app_config), changed by Administration without an app release.
class AppConfig {
  const AppConfig({
    this.maintenanceMode = false,
    this.maintenanceMessage = '',
    this.minVersionAndroid = '1.0.0',
    this.minVersionIos = '1.0.0',
    this.paymentModes = const {},
    this.deviceLimit = 3,
    this.graceDays = 3,
    this.otpResendSeconds = 60,
    this.supportWhatsapp = '',
    this.supportEmail = '',
    this.webAppUrl = '',
    this.requireEmailVerification = true,
    this.showGoogleSignIn = false,
    this.otpOnSignUp = false,
    this.otpOnSignIn = false,
  });

  /// Administration > Settings > Login: "Create your ID" asks for an OTP sent to the mobile number.
  final bool otpOnSignUp;

  /// Administration > Settings > Login: "Sign in" asks for an OTP as well as the password.
  final bool otpOnSignIn;

  /// An OTP setting is on, so "Forgot password" can reset with an OTP (otherwise: contact support).
  bool get otpEnabled => otpOnSignUp || otpOnSignIn;

  /// Administration > Settings > Authentication: new email sign-ups must verify their email (otherwise the
  /// account is created already verified by the signup_email Edge Function).
  final bool requireEmailVerification;

  /// Administration > Settings > Authentication: "Continue with Google" is shown (hidden by default, and when the
  /// settings cannot be loaded; the server refuses Google sign-ins while it is off).
  final bool showGoogleSignIn;

  final bool maintenanceMode;
  final String maintenanceMessage, minVersionAndroid, minVersionIos, supportWhatsapp, supportEmail, webAppUrl;
  final Map<String, PaymentMode> paymentModes;
  final int deviceLimit, graceDays, otpResendSeconds;

  /// Used while the settings load (or when they cannot be loaded): nothing is blocked.
  static const fallback = AppConfig();

  /// The website always uses Razorpay Checkout unless payments are off.
  PaymentMode paymentModeFor(String platform) {
    final mode = paymentModes[platform] ?? PaymentMode.razorpay;
    return platform == 'web' && mode == PaymentMode.web ? PaymentMode.razorpay : mode;
  }

  PaymentMode get paymentMode => paymentModeFor(XPlatform.current);

  String minVersionFor(String platform) => switch (platform) {
    'android' => minVersionAndroid,
    'ios' => minVersionIos,
    _ => '0.0.0',
  };

  bool get hasSupportContact => supportWhatsapp.isNotEmpty || supportEmail.isNotEmpty;

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    int number(String key, int fallback) => (json[key] as num?)?.toInt() ?? fallback;
    String text(String key, [String fallback = '']) => (json[key] as String?) ?? fallback;
    return AppConfig(
      maintenanceMode: json['maintenance_mode'] == true,
      maintenanceMessage: text('maintenance_message'),
      minVersionAndroid: text('min_version_android', '1.0.0'),
      minVersionIos: text('min_version_ios', '1.0.0'),
      paymentModes: {
        for (final platform in const ['android', 'ios', 'web'])
          platform: PaymentMode.fromValue(json['payment_mode_$platform'] as String?),
      },
      deviceLimit: number('device_limit', 3),
      graceDays: number('grace_days', 3),
      otpResendSeconds: number('otp_resend_seconds', 60),
      supportWhatsapp: text('support_whatsapp'),
      supportEmail: text('support_email'),
      webAppUrl: text('web_app_url'),
      requireEmailVerification: json['auth_require_email_verification'] != false,
      showGoogleSignIn: json['auth_show_google'] == true,
      otpOnSignUp: json['auth_otp_signup'] == true,
      otpOnSignIn: json['auth_otp_signin'] == true,
    );
  }
}

/// -- "1.2.10" style version numbers.
class XVersion {
  XVersion._();

  /// Negative when [a] is older than [b], 0 when equal, positive when newer. Missing parts count as 0.
  static int compare(String a, String b) {
    List<int> parts(String v) => v.split('+').first.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d;
    }
    return 0;
  }

  /// True when the installed [version] is older than the [minimum] Administration requires.
  static bool mustUpdate(String version, String minimum) => compare(version, minimum) < 0;
}
