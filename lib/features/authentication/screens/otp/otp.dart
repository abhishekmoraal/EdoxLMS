import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../controllers/auth_controller.dart';

/// -- Mobile number and role passed from the login screen.
class OtpArgs {
  const OtpArgs({required this.mobile, required this.role});

  final String mobile;
  final LoginRole role;
}

/// -- Enter the 6-digit code received on WhatsApp. After verifying, the router opens the right screen.
class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key, required this.args});

  final OtpArgs args;

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  static const _resendAfter = 30;

  final _code = TextEditingController();
  Timer? _timer;
  int _secondsLeft = _resendAfter;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _secondsLeft = _resendAfter);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsLeft <= 1) timer.cancel();
      if (mounted) setState(() => _secondsLeft--);
    });
  }

  Future<void> _verify() async {
    if (_code.text.trim().length != 6) throw 'Enter the 6-digit code.';
    await ref.read(authControllerProvider).verifyOtp(widget.args.mobile, _code.text, widget.args.role);
  }

  Future<void> _resend() async {
    final sent = await xRun(
      () => ref.read(authControllerProvider).sendOtp(widget.args.mobile),
      errorTitle: 'Could not send the OTP',
    );
    if (sent) {
      XLoaders.successSnackBar(title: 'OTP sent again on WhatsApp');
      _startTimer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: const XAppBar(showBackArrow: true),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  /// Title
                  Text('Enter the OTP', style: textTheme.headlineMedium),
                  const SizedBox(height: XSizes.sm),
                  Text(
                    'We sent a 6-digit code on WhatsApp to ${XHelperFunctions.formatPhone(widget.args.mobile)}.',
                    style: textTheme.labelMedium,
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),

                  /// Code
                  TextField(
                    controller: _code,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                    style: textTheme.headlineMedium!.copyWith(letterSpacing: 8),
                    decoration: const InputDecoration(prefixIcon: Icon(Iconsax.password_check), labelText: 'OTP'),
                    onSubmitted: (_) => xRun(_verify, errorTitle: 'Could not verify'),
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),

                  /// Verify
                  XAsyncButton(label: 'Verify and continue', errorTitle: 'Could not verify', onPressed: _verify),
                  const SizedBox(height: XSizes.spaceBtwItems),

                  /// Resend
                  Center(
                    child: TextButton(
                      onPressed: _secondsLeft > 0 ? null : _resend,
                      child: Text(_secondsLeft > 0 ? 'Resend OTP in $_secondsLeft s' : 'Resend OTP'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
