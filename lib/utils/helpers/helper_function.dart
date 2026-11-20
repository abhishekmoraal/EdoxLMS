import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class XHelperFunctions {
  /// India has a fixed UTC offset (no daylight saving).
  static const Duration indiaUtcOffset = Duration(hours: 5, minutes: 30);

  static bool isDarkMode(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark;
  }

  static Size screenSize(BuildContext context) {
    return MediaQuery.sizeOf(context);
  }

  /// India Standard Time wall-clock values of [time]. The result is UTC-flagged, but its fields
  /// (hour, day ...) read as IST, so it shows correctly whatever the device's time zone is.
  static DateTime toIndiaTime(DateTime time) {
    return time.toUtc().add(indiaUtcOffset);
  }

  static DateTime nowInIndia() => toIndiaTime(DateTime.now());

  static String getFormattedDate(DateTime date, {String format = 'dd MMM yyyy'}) {
    return DateFormat(format).format(date);
  }

  /// Date in `yyyy-MM-dd` for database columns.
  static String toDbDate(DateTime date) {
    return DateFormat('yyyy-MM-dd', 'en_US').format(date);
  }

  /// Rupees with Indian digit grouping: ₹1,50,000. Paise only show when present: ₹99.50.
  static String formatRupees(num amount) {
    final hasPaise = amount % 1 != 0;
    return NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: hasPaise ? 2 : 0).format(amount);
  }

  /// "Good morning" / "Good afternoon" / "Good evening" for an India time.
  static String greeting(DateTime indiaTime) {
    final hour = indiaTime.hour;
    if (hour >= 5 && hour < 12) return 'Good morning';
    if (hour >= 12 && hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  static String truncateText(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength)}...';
  }
}
