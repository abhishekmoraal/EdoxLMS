import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../logging/logger.dart';

/// -- Turns backend errors into a message that is safe and useful to show.
class XExceptionHandler {
  XExceptionHandler._();

  static const _seatLimitPrefix = 'SEAT_LIMIT_REACHED';

  static String message(Object error) {
    XLoggerHelper.warning('Handled error: ${error.runtimeType}');
    if (_isOffline(error)) return 'No connection. Check your internet and try again.';
    if (error is AuthException) return error.message;
    if (error is PostgrestException) {
      if (error.code == 'P0001') return error.message.replaceFirst('$_seatLimitPrefix: ', ''); // our own functions
      if (error.code == '23505') return 'This already exists.';
      if (error.code == '23503') return 'This is still in use, so it cannot be removed.';
      if (error.code == '23514') return 'Some details are not valid. Please check the form.';
      if (error.code == '42501') return 'You do not have permission to do this.';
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
