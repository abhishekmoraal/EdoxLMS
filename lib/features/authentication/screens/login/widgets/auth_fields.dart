import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../data/repositories/authentication/authentication_repository.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/constants/text_strings.dart';
import '../../../../../utils/exceptions/exception_handler.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../../utils/validators/validation.dart';

/// -- Mobile number field of the auth screens (+91, 10 digits).
class XMobileField extends StatelessWidget {
  const XMobileField({
    super.key,
    required this.controller,
    this.onSubmitted,
    this.label = XTexts.xMobileNumber,
    this.fieldKey = const ValueKey('auth_mobile'),
  });

  final TextEditingController controller;
  final Key fieldKey;
  final ValueChanged<String>? onSubmitted;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      validator: XValidator.validatePhoneNumber,
      keyboardType: TextInputType.phone,
      autofillHints: const [AutofillHints.telephoneNumberNational],
      textInputAction: TextInputAction.next,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
      onFieldSubmitted: onSubmitted,
      decoration: InputDecoration(prefixIcon: const Icon(Iconsax.mobile), prefixText: '+91 ', labelText: label),
    );
  }
}

/// -- 6-digit OTP field with "Send OTP" (then "Resend in 30s"). [onSend] checks the mobile number and asks the
/// server to send the code; it throws to show an error (a WAIT answer starts the countdown).
class XOtpField extends StatefulWidget {
  const XOtpField({super.key, required this.controller, required this.onSend, this.onSubmitted});

  final TextEditingController controller;

  /// Returns false when nothing was sent (e.g. the mobile number is not valid yet).
  final Future<bool> Function() onSend;
  final ValueChanged<String>? onSubmitted;

  static const resendSeconds = 30;

  @override
  State<XOtpField> createState() => _XOtpFieldState();
}

class _XOtpFieldState extends State<XOtpField> {
  Timer? _timer;
  int _wait = 0;
  bool _sending = false, _sent = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _countdown(int seconds) {
    _timer?.cancel();
    setState(() => _wait = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      if (await widget.onSend()) {
        _sent = true;
        _countdown(XOtpField.resendSeconds);
        XLoaders.successSnackBar(title: 'OTP sent', message: 'Enter the 6-digit code. It works for 5 minutes.');
      }
    } on PhoneAuthRefused catch (e) {
      if (e.waitSeconds != null) _countdown(e.waitSeconds!);
      XLoaders.errorSnackBar(title: 'Could not send the OTP', message: e.message);
    } catch (e) {
      XLoaders.errorSnackBar(title: 'Could not send the OTP', message: XExceptionHandler.message(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: const ValueKey('auth_otp'),
      controller: widget.controller,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
      validator: (v) => (v ?? '').length == 6 ? null : 'Enter the 6-digit OTP.',
      onFieldSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        prefixIcon: const Icon(Iconsax.key),
        labelText: 'OTP',
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: XSizes.xs),
          child: TextButton(
            key: const ValueKey('send_otp'),
            onPressed: _sending || _wait > 0 ? null : _send,
            child: Text(
              _sending
                  ? 'Sending...'
                  : _wait > 0
                  ? 'Resend in ${_wait}s'
                  : _sent
                  ? 'Resend OTP'
                  : 'Send OTP',
            ),
          ),
        ),
      ),
    );
  }
}

/// -- Email field of the auth screens.
class XEmailField extends StatelessWidget {
  const XEmailField({super.key, required this.controller, this.onSubmitted});

  final TextEditingController controller;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: const ValueKey('auth_email'),
      controller: controller,
      keyboardType: TextInputType.emailAddress,
      autocorrect: false,
      autofillHints: const [AutofillHints.email],
      textInputAction: TextInputAction.next,
      validator: XValidator.validateEmail,
      onFieldSubmitted: onSubmitted,
      decoration: const InputDecoration(prefixIcon: Icon(Iconsax.direct_right), labelText: 'Email'),
    );
  }
}

/// -- Password field with a show / hide button.
class XPasswordField extends StatefulWidget {
  const XPasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.newPassword = false,
  });

  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// A new password (password managers offer to make one) rather than the current one.
  final bool newPassword;

  @override
  State<XPasswordField> createState() => _XPasswordFieldState();
}

class _XPasswordFieldState extends State<XPasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      obscureText: _hidden,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: [widget.newPassword ? AutofillHints.newPassword : AutofillHints.password],
      validator: widget.validator ?? (v) => (v ?? '').isEmpty ? 'Password is required.' : null,
      onChanged: widget.onChanged,
      onFieldSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        prefixIcon: const Icon(Iconsax.password_check),
        labelText: widget.label,
        suffixIcon: IconButton(
          tooltip: _hidden ? 'Show password' : 'Hide password',
          onPressed: () => setState(() => _hidden = !_hidden),
          icon: Icon(_hidden ? Iconsax.eye_slash : Iconsax.eye),
        ),
      ),
    );
  }
}

/// -- Weak / Fair / Good / Strong bar under a new password, with the rules still missing.
class XPasswordStrength extends StatelessWidget {
  const XPasswordStrength({super.key, required this.password});

  final String password;

  static const _labels = ['', 'Weak', 'Fair', 'Good', 'Strong'];
  static const _colors = [XColors.grey, XColors.error, XColors.warning, XColors.info, XColors.success];

  @override
  Widget build(BuildContext context) {
    final strength = XValidator.passwordStrength(password);
    final missing = XValidator.passwordRules.entries.where((e) => !e.value.hasMatch(password)).map((e) => e.key);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 1; i <= 4; i++) ...[
              if (i > 1) const SizedBox(width: XSizes.xs),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= strength ? _colors[strength] : XColors.grey.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: XSizes.xs),
        Text(
          password.isEmpty
              ? 'Use 8+ characters with upper and lower case letters and a number.'
              : missing.isEmpty
              ? _labels[strength]
              : '${_labels[strength]} · needs ${missing.join(', ')}',
          key: const ValueKey('password_strength'),
          style: textTheme.labelMedium?.copyWith(color: password.isEmpty ? null : _colors[strength]),
        ),
      ],
    );
  }
}

/// -- "or" between the email form and "Continue with Google".
class XOrDivider extends StatelessWidget {
  const XOrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: XSizes.spaceBtwItems),
      child: Row(
        children: [
          const Expanded(child: Divider()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: XSizes.sm),
            child: Text('or', style: Theme.of(context).textTheme.labelMedium),
          ),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }
}
