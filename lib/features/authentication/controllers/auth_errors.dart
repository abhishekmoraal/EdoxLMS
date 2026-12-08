import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../utils/exceptions/exception_handler.dart';

/// -- Email login could not go on because the email is not verified yet: the app opens "Check your email".
class EmailNotVerifiedException implements XAppException {
  const EmailNotVerifiedException(this.email);

  final String email;

  @override
  String get message => XAuthErrors.notVerified;
}

/// -- Clear messages for email + password sign-in, sign-up and links.
class XAuthErrors {
  XAuthErrors._();

  static const wrongPassword = 'Wrong password. Try again, or use "Forgot password?".';
  static const mobileNotFound = 'No ID with this mobile number. Tap "Create your ID" to sign up.';
  static const mobileWrongPassword = 'Wrong mobile number or password. Try again, or use "Forgot password?".';
  static const otpNeeded = 'Sign in now needs an OTP too. Tap "Send OTP" and enter the code.';
  static const notFound = 'No account with this email. Tap "Create your ID" to sign up.';
  static const notVerified = 'Email not verified. Open the link we emailed you, or tap Resend.';
  static const googleOnly =
      'This email signs in with Google. Tap "Continue with Google", or use "Forgot password?" to set a password.';
  static const alreadyRegistered = 'This email is already registered. Sign in, or use "Forgot password?".';
  static const tooManyEmails = 'Too many emails sent. Please wait a minute and try again.';
  static const tooManyAttempts = 'Too many attempts. Please wait a few minutes and try again.';
  static const samePassword = 'The new password must be different from the old one.';
  static const linkProblem =
      'This link did not work. Open the newest link on the same phone or browser where you asked for it, '
      'or sign in again.';

  /// The reason after a failed login, from public.email_login_status.
  static String forStatus(String status) => switch (status) {
    'not_found' => notFound,
    'not_verified' => notVerified,
    'no_password' => googleOnly,
    _ => wrongPassword,
  };

  /// Any other auth error (sign-up, resend, reset, change password).
  static String message(Object error) {
    if (error is AuthException) {
      final code = error.code ?? '';
      if (code == 'email_not_confirmed') return notVerified;
      if (code == 'user_already_exists' || code == 'email_exists') return alreadyRegistered;
      if (code == 'same_password') return samePassword;
      if (code == 'over_email_send_rate_limit' || (code.startsWith('over_') && code.contains('email'))) {
        return tooManyEmails;
      }
      if (error.statusCode == '429' || code.startsWith('over_')) return tooManyAttempts;
      if (code == 'weak_password') return error.message; // the server's own rule, e.g. "at least 8 characters"
      if (code == 'invalid_credentials') return wrongPassword;
      if (code == 'flow_state_not_found' || code == 'otp_expired' || code == 'bad_code_verifier') return linkProblem;
      if (error.message.contains('Code verifier')) return linkProblem;
    }
    return XExceptionHandler.message(error);
  }
}
