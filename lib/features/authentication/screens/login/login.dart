import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/images/logo.dart';
import '../../../../routes/routes.dart';
import '../../../app_control/controllers/app_config_controller.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/validators/validation.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/auth_errors.dart';
import '../check_email/check_email.dart';
import 'widgets/auth_fields.dart';
import 'widgets/google_button.dart';
import 'widgets/login_header.dart';

/// -- Sign in: mobile number + password (and an OTP while Administration asks for one). One login for owners, staff
/// and Administration; after sign-in the app opens the right role. Old email accounts use "Login with email".
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  /// Variables
  final _formKey = GlobalKey<FormState>();
  final _mobile = TextEditingController();
  final _password = TextEditingController();
  final _otp = TextEditingController();

  @override
  void dispose() {
    for (final c in [_mobile, _password, _otp]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    await ref.read(authControllerProvider).signInWithMobile(_mobile.text, _password.text, otp: _otp.text);
  }

  Future<bool> _sendOtp() async {
    if (XValidator.validatePhoneNumber(_mobile.text) != null) {
      _formKey.currentState!.validate();
      return false;
    }
    await ref.read(authControllerProvider).sendOtp(_mobile.text, 'signin');
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final otp = ref.watch(appConfigProvider).value?.otpOnSignIn ?? false;
    return XAuthLayout(
      children: [
        /// Title and SubTitle
        const LoginHeader(title: XTexts.signInTitle, subTitle: XTexts.signInSubTitle),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Mobile number, OTP (when asked) and password
        AutofillGroup(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                XMobileField(controller: _mobile),
                if (otp) ...[
                  const SizedBox(height: XSizes.spaceBtwInputFields),
                  XOtpField(controller: _otp, onSend: _sendOtp),
                ],
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XPasswordField(
                  key: const ValueKey('auth_password'),
                  controller: _password,
                  onSubmitted: (_) => xRun(_signIn, errorTitle: 'Could not sign in'),
                ),

                /// Forgot password
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => context.push(XRoutes.forgotPassword),
                    child: const Text(XTexts.forgotPassword),
                  ),
                ),
                XAsyncButton(
                  key: const ValueKey('mobile_sign_in'),
                  label: XTexts.signInTitle,
                  icon: Iconsax.login,
                  errorTitle: 'Could not sign in',
                  onPressed: _signIn,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Link to Create your ID
        XAuthSwitchLink(
          question: XTexts.noAccount,
          action: XTexts.signUpButton,
          onTap: () => context.pushReplacement(XRoutes.signUp),
        ),

        /// Old email accounts
        XAuthSwitchLink(
          key: const ValueKey('old_account_email'),
          question: XTexts.oldAccount,
          action: XTexts.loginWithEmail,
          onTap: () => context.push(XRoutes.emailLogin),
        ),
      ],
    );
  }
}

/// -- "Old account? Login with email": the email + password sign-in of IDs made before mobile login (Google too while
/// Administration shows it). After it, the app asks them to move to mobile login.
class EmailLoginScreen extends ConsumerStatefulWidget {
  const EmailLoginScreen({super.key});

  @override
  ConsumerState<EmailLoginScreen> createState() => _EmailLoginScreenState();
}

class _EmailLoginScreenState extends ConsumerState<EmailLoginScreen> {
  /// Variables
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// -- Sign in. An unverified email opens "Check your email" (with Resend).
  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    try {
      await ref.read(authControllerProvider).signInWithEmail(_email.text, _password.text);
    } on EmailNotVerifiedException catch (e) {
      if (mounted) context.push(XRoutes.checkEmail, extra: CheckEmailArgs(email: e.email));
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return XAuthLayout(
      children: [
        /// Title and SubTitle
        const LoginHeader(title: XTexts.emailSignInTitle, subTitle: XTexts.emailSignInSubTitle),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Email and password
        AutofillGroup(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                XEmailField(controller: _email),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XPasswordField(
                  key: const ValueKey('auth_password'),
                  controller: _password,
                  onSubmitted: (_) => xRun(_signIn, errorTitle: 'Could not sign in'),
                ),

                /// Forgot password (email link)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => context.push(XRoutes.emailForgotPassword),
                    child: const Text(XTexts.forgotPassword),
                  ),
                ),
                XAsyncButton(
                  key: const ValueKey('email_sign_in'),
                  label: XTexts.signInTitle,
                  icon: Iconsax.login,
                  errorTitle: 'Could not sign in',
                  onPressed: _signIn,
                ),
              ],
            ),
          ),
        ),

        /// Google (old Google accounts; only when Administration shows it)
        if (ref.watch(appConfigProvider).value?.showGoogleSignIn ?? false) ...[
          const XOrDivider(),
          const XGoogleButton(),
        ],
      ],
    );
  }
}

/// -- Narrow centred column with the logo, used by the sign-in, sign-up and password screens.
class XAuthLayout extends StatelessWidget {
  const XAuthLayout({super.key, required this.children, this.showBackArrow = true, this.actions});

  final List<Widget> children;
  final bool showBackArrow;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: XAppBar(
        showBackArrow: showBackArrow && (GoRouter.maybeOf(context)?.canPop() ?? Navigator.of(context).canPop()),
        showLogo: false,
        actions: actions,
      ),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, 0, XSizes.defaultSpace, XSizes.defaultSpace),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  /// Logo
                  const Align(alignment: Alignment.centerLeft, child: XLogo(size: 56)),
                  const SizedBox(height: XSizes.spaceBtwItems),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// -- "New to EDOX Library? Create your ID" / "Already have an ID? Sign in".
class XAuthSwitchLink extends StatelessWidget {
  const XAuthSwitchLink({super.key, required this.question, required this.action, required this.onTap});

  final String question, action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(question, style: Theme.of(context).textTheme.labelLarge),
          TextButton(onPressed: onTap, child: Text(action)),
        ],
      ),
    );
  }
}
