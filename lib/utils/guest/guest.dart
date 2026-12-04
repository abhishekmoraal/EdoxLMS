import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// -- Guest mode: the app opens without an account, with a demo library. Anything that would save or change data is
/// refused by the guest backend with [code]; the app then asks the guest to create an account (see
/// XGuestAccountSheet). Here: recognising that refusal and asking for the sheet, from anywhere.
class XGuest {
  XGuest._();

  static const code = 'GUEST_MODE';
  static const message = 'Create your account to do this.';

  /// Shows the "Create your account to do this" sheet. Set by the app (XGuestGate).
  static void Function()? onAccountNeeded;

  static DateTime? _lastAsked;

  /// The refusal of the guest backend (a database call or an Edge Function).
  static bool isGuestError(Object error) {
    if (error is PostgrestException) return error.code == code;
    if (error is FunctionException) return '${error.details}'.contains(code);
    return false;
  }

  /// Asks the app to show the sheet (once, even when several calls are refused together).
  static void requestAccount() {
    final now = DateTime.now();
    if (_lastAsked != null && now.difference(_lastAsked!) < const Duration(seconds: 1)) return;
    _lastAsked = now;
    final show = onAccountNeeded;
    if (show != null) scheduleMicrotask(show);
  }

  /// For actions that do not reach the database (e.g. exporting a report): true when the guest was asked to create
  /// an account instead.
  static bool guard(bool isGuest) {
    if (isGuest) requestAccount();
    return isGuest;
  }
}
