import 'package:url_launcher/url_launcher.dart';

/// -- Opens WhatsApp, the phone dialer and web pages.
class XLauncher {
  XLauncher._();

  /// Opens WhatsApp with [message] typed in; the user taps Send. [mobile] is a 10-digit Indian number.
  static Future<bool> whatsApp(String mobile, String message) {
    return launchUrl(whatsAppUri(mobile, message), mode: LaunchMode.externalApplication);
  }

  /// https://wa.me/91XXXXXXXXXX?text=... Spaces, "+" and other symbols are stripped; 91 is added when the number
  /// has no country code. The message is URL-encoded (₹ and new lines included).
  static Uri whatsAppUri(String mobile, String message) {
    var digits = mobile.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11 && digits.startsWith('0')) digits = digits.substring(1);
    final number = digits.length == 10 ? '91$digits' : digits;
    return Uri.parse('https://wa.me/$number?text=${Uri.encodeComponent(message)}');
  }

  static Future<bool> call(String mobile) {
    final digits = mobile.replaceAll(RegExp(r'\D'), '');
    return launchUrl(Uri(scheme: 'tel', path: digits.length == 10 ? '+91$digits' : '+$digits'));
  }

  static Future<bool> openUrl(String url) {
    return launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}
