import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/loaders/animation_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/assets/app_assets.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/popups/loaders.dart';
import '../../controllers/auth_controller.dart';
import '../login/login.dart';
import '../login/widgets/auth_fields.dart';

/// -- Which email was sent (passed to the route as `extra`, so the email never appears in the address bar).
class CheckEmailArgs {
  const CheckEmailArgs({this.email, this.reset = false});

  final String? email;

  /// A "Forgot password?" link (otherwise the sign-up verification link).
  final bool reset;
}

/// -- "Check your email": after Create your ID (verify the email) or Forgot password (reset link). Resend waits 60
/// seconds between emails.
class CheckEmailScreen extends ConsumerStatefulWidget {
  const CheckEmailScreen({super.key, this.args = const CheckEmailArgs()});

  final CheckEmailArgs args;

  static const resendWait = Duration(seconds: 60);

  @override
  ConsumerState<CheckEmailScreen> createState() => _CheckEmailScreenState();
}

class _CheckEmailScreenState extends ConsumerState<CheckEmailScreen> {
  late final _email = TextEditingController(text: widget.args.email ?? '');
  final _formKey = GlobalKey<FormState>();
  Timer? _timer;
  int _wait = 0;

  @override
  void initState() {
    super.initState();
    if (widget.args.email != null) _startWait();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    super.dispose();
  }

  void _startWait() {
    _timer?.cancel();
    setState(() => _wait = CheckEmailScreen.resendWait.inSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  Future<void> _resend() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = ref.read(authControllerProvider);
    if (widget.args.reset) {
      await auth.sendPasswordReset(_email.text);
    } else {
      await auth.resendVerification(_email.text);
    }
    _startWait();
    XLoaders.successSnackBar(title: 'Email sent again', message: _email.text.trim().toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final known = widget.args.email != null;
    final what = widget.args.reset ? 'set a new password' : 'verify your email';

    return XAuthLayout(
      children: [
        /// Animation and text
        const Center(child: XAnimation(XAssets.lottieEmailSent, size: 140, fallbackIcon: Iconsax.sms_tracking)),
        const SizedBox(height: XSizes.spaceBtwItems),
        Text(XTexts.checkEmailTitle, textAlign: TextAlign.center, style: textTheme.headlineMedium),
        const SizedBox(height: XSizes.sm),
        Text(
          known ? 'We sent a link to ${widget.args.email}. Open it to $what.' : 'We sent you a link. Open it to $what.',
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium,
        ),
        const SizedBox(height: XSizes.xs),
        Text(
          widget.args.reset
              ? 'Open the link on this phone or browser. Not there? Check spam, or resend.'
              : 'After verifying, sign in with your email and password. Not there? Check spam, or resend.',
          textAlign: TextAlign.center,
          style: textTheme.labelMedium,
        ),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Resend (the email field shows when the page was opened without one, e.g. after a web refresh)
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!known) ...[XEmailField(controller: _email), const SizedBox(height: XSizes.spaceBtwInputFields)],
              XAsyncButton(
                key: const ValueKey('resend_email'),
                label: _wait > 0 ? 'Resend in $_wait s' : 'Resend email',
                icon: Iconsax.refresh,
                outlined: true,
                errorTitle: 'Could not send',
                onPressed: _wait > 0 ? null : _resend,
              ),
            ],
          ),
        ),
        const SizedBox(height: XSizes.sm),
        TextButton(onPressed: () => context.go(XRoutes.login), child: const Text('Back to Sign in')),
      ],
    );
  }
}
