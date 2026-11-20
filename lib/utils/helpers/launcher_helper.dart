import 'package:url_launcher/url_launcher.dart';

/// -- Opens WhatsApp, the phone dialer and web pages.
class XLauncher {
  XLauncher._();

  /// Opens WhatsApp with [message] typed in; the user taps Send. [mobile] is a 10-digit Indian number.
  static Future<bool> whatsApp(String mobile, String message) {
    final digits = mobile.replaceAll(RegExp(r'\D'), '');
    final number = digits.length == 10 ? '91$digits' : digits;
    final uri = Uri.parse('https://wa.me/$number?text=${Uri.encodeComponent(message)}');
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> call(String mobile) {
    final digits = mobile.replaceAll(RegExp(r'\D'), '');
    return launchUrl(Uri(scheme: 'tel', path: digits.length == 10 ? '+91$digits' : '+$digits'));
  }

  static Future<bool> openUrl(String url) {
    return launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}
