import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../guest/guest.dart';
import '../logging/logger.dart';

/// -- An app error whose message is written for the user (payment refused, OTP blocked ...).
abstract class XAppException implements Exception {
  String get message;
}

/// -- Turns backend errors into a message that is safe and useful to show.
class XExceptionHandler {
  XExceptionHandler._();

  static const _seatLimitPrefix = 'SEAT_LIMIT_REACHED';

  static String message(Object error) {
    XLoggerHelper.warning('Handled error: ${error.runtimeType}');
    // Guest mode: saving needs an account. The app shows "Create your account to do this" instead of an error.
    if (XGuest.isGuestError(error)) {
      XGuest.requestAccount();
      return XGuest.message;
    }
    if (_isOffline(error)) return 'No connection. Check your internet and try again.';
    if (error is XAppException) return error.message;
    if (error is AuthException) return error.message;
    if (error is PostgrestException) {
      // Our own functions: "SEAT_LIMIT_REACHED: ...", "LIBRARY_LIMIT: ...", "PAY_ON_WEB: ..." show the text after the code.
      if (error.code == 'P0001') return error.message.replaceFirst(RegExp(r'^[A-Z_]+: '), '');
      if (error.code == '23505') {
        final text = '${error.message} ${error.details ?? ''}';
        if (text.contains('members_email_unique')) return 'Another member of this library already uses this email.';
        if (text.contains('members_mobile_unique')) return 'Another member of this library already uses this mobile.';
        if (text.contains('library_staff_email_unique')) return 'This email is already a team member of this library.';
        if (text.contains('library_staff_phone_unique')) {
          return 'This mobile number is already a team member of this library.';
        }
        return 'This already exists.';
      }
      if (error.code == '23503') return 'This is still in use, so it cannot be removed.';
      if (error.code == '23514') return 'Some details are not valid. Please check the form.';
      if (error.code == '42501') {
        final ours = error.message.startsWith('You do not') || error.message.startsWith('Only');
        return ours ? error.message : 'You do not have permission to do this.';
      }
      return 'Something went wrong while saving your data. Please try again.';
    }
    if (error is FunctionException) {
      final details = error.details;
      if (details is Map && details['error'] is String) return details['error'] as String;
      return 'The service is unavailable right now. Please try again.';
    }
    if (error is TimeoutException) return 'The request took too long. Please try again.';
    if (error is String) return error;
    return 'Something went wrong. Please try again.';
  }

  /// The library has reached the seat limit of its plan.
  static bool isSeatLimit(Object error) => error is PostgrestException && error.message.startsWith(_seatLimitPrefix);

  static bool _isOffline(Object error) {
    final text = error.toString();
    return text.contains('SocketException') ||
        text.contains('Failed host lookup') ||
        text.contains('XMLHttpRequest error') ||
        text.contains('Failed to fetch') ||
        text.contains('Connection refused') ||
        text.contains('Network is unreachable');
  }
}
