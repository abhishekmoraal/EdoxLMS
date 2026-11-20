import 'package:intl/intl.dart';

/// India has a fixed UTC offset (no daylight saving).
const indiaUtcOffset = Duration(hours: 5, minutes: 30);

/// Converts [time] to India Standard Time wall-clock values.
///
/// The result is a UTC-flagged [DateTime] whose fields (hour, day, ...) read
/// as IST, so it formats correctly whatever the device's time zone is.
DateTime toIndiaTime(DateTime time) => time.toUtc().add(indiaUtcOffset);

DateTime nowInIndia() => toIndiaTime(DateTime.now());

/// Rupee amounts with Indian digit grouping: ₹1,50,000 or ₹99.50.
String formatRupees(num amount) {
  final hasPaise = amount % 1 != 0;
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: hasPaise ? 2 : 0,
  ).format(amount);
}

/// e.g. 15 Nov 2026
String formatDate(DateTime date) => DateFormat('d MMM yyyy').format(date);

/// "Good morning" / "Good afternoon" / "Good evening" for an IST time.
String greetingFor(DateTime indiaTime) {
  final hour = indiaTime.hour;
  if (hour >= 5 && hour < 12) return 'Good morning';
  if (hour >= 12 && hour < 17) return 'Good afternoon';
  return 'Good evening';
}

/// A 10-digit Indian mobile number starting with 6, 7, 8 or 9.
bool isValidIndianMobile(String input) =>
    RegExp(r'^[6-9]\d{9}$').hasMatch(input.trim());
