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

  /// Today's date in India, without time.
  static DateTime todayInIndia() {
    final now = nowInIndia();
    return DateTime(now.year, now.month, now.day);
  }

  /// A `yyyy-MM-dd` database date as a plain date.
  static DateTime? parseDbDate(Object? value) {
    if (value == null) return null;
    final date = DateTime.tryParse(value.toString());
    return date == null ? null : DateTime(date.year, date.month, date.day);
  }

  static String getFormattedDate(DateTime date, {String format = 'dd MMM yyyy'}) {
    return DateFormat(format).format(date);
  }

  /// A database timestamp shown in India time, e.g. "20 Nov 2026, 9:05 PM".
  static String formatDateTime(DateTime time) {
    return DateFormat('d MMM yyyy, h:mm a').format(toIndiaTime(time));
  }

  /// A database timestamp in India time with [format], e.g. 'dd-MM-yyyy' or 'dd MMM yyyy, hh:mm a'.
  static String formatInIndia(DateTime time, String format) => DateFormat(format).format(toIndiaTime(time));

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

  /// Last day of a plan: paid on the 15th for 1 month -> valid till the 14th of next month.
  static DateTime planEndDate(DateTime start, int months) {
    return DateTime(start.year, start.month + months, start.day).subtract(const Duration(days: 1));
  }

  /// Minutes since midnight of a database time ("08:30:00").
  static int timeToMinutes(String time) {
    final parts = time.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  /// "08:30:00" -> "8:30 AM"
  static String formatTime(String time) {
    final minutes = timeToMinutes(time);
    return DateFormat('h:mm a').format(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60));
  }

  /// Two time ranges overlap on a 24-hour circle. Ranges may cross midnight (19:00 - 07:00), and
  /// start = end means 24 hours. Same rule as the database (public.slots_overlap).
  static bool slotsOverlap(String startA, String endA, String startB, String endB) {
    var s1 = timeToMinutes(startA), e1 = timeToMinutes(endA);
    var s2 = timeToMinutes(startB), e2 = timeToMinutes(endB);
    if (s1 == e1 || s2 == e2) return true;
    if (e1 <= s1) e1 += 1440;
    if (e2 <= s2) e2 += 1440;
    return (s1 < e2 && s2 < e1) || (s1 + 1440 < e2 && s2 < e1 + 1440) || (s1 < e2 + 1440 && s2 + 1440 < e1);
  }

  /// The inner range lies fully inside the outer range (both may cross midnight). Same as public.time_within.
  static bool timeWithin(String innerStart, String innerEnd, String outerStart, String outerEnd) {
    var si = timeToMinutes(innerStart), ei = timeToMinutes(innerEnd);
    final so = timeToMinutes(outerStart);
    var eo = timeToMinutes(outerEnd);
    if (so == eo) return true;
    if (si == ei) return false;
    if (eo <= so) eo += 1440;
    if (ei <= si) ei += 1440;
    return (si >= so && ei <= eo) || (si + 1440 >= so && ei + 1440 <= eo);
  }

  /// "7 AM – 2 PM", or "24 hours".
  static String timeRangeLabel(String start, String end) {
    if (timeToMinutes(start) == timeToMinutes(end)) return '24 hours';
    String short(String t) => formatTime(t).replaceAll(':00 ', ' ');
    return '${short(start)} – ${short(end)}';
  }

  /// "+91 98765 43210" from a stored number (10 digits or with country code).
  static String formatPhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final local = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
    if (local.length != 10) return phone;
    return '+91 ${local.substring(0, 5)} ${local.substring(5)}';
  }

  static String truncateText(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength)}...';
  }
}
