import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../routes/routes.dart';
import '../../../app_control/controllers/app_config_controller.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/validators/validation.dart';
import '../../controllers/auth_controller.dart';
import '../check_email/check_email.dart';
import '../login/login.dart';
import '../login/widgets/auth_fields.dart';
import '../login/widgets/google_button.dart';
import '../login/widgets/login_header.dart';

/// -- Create your ID: email, password (with strength), confirm password and mobile number; or Google (then the
/// mobile number is asked next). Email accounts must verify the email before they can sign in.
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  /// Variables
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _mobile = TextEditingController();

  @override
  void dispose() {
    for (final c in [_email, _password, _confirm, _mobile]) {
      c.dispose();
    }
    super.dispose();
  }

  /// -- Create the account; Supabase emails the verification link.
  Future<void> _signUp() async {
    if (!_formKey.currentState!.validate()) return;
    final email = _email.text.trim().toLowerCase();
    final signedIn = await ref
        .read(authControllerProvider)
        .signUpWithEmail(email: email, password: _password.text, mobile: _mobile.text);
    if (!signedIn && mounted) context.pushReplacement(XRoutes.checkEmail, extra: CheckEmailArgs(email: email));
  }

  @override
  Widget build(BuildContext context) {
    return XAuthLayout(
      children: [
        /// Title and SubTitle
        const LoginHeader(title: XTexts.signUpTitle, subTitle: XTexts.signUpSubTitle),
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Form
        AutofillGroup(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                XEmailField(controller: _email),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XPasswordField(
                  key: const ValueKey('signup_password'),
                  controller: _password,
                  newPassword: true,
                  validator: XValidator.validatePassword,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: XSizes.sm),
                XPasswordStrength(password: _password.text),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XPasswordField(
                  key: const ValueKey('signup_confirm'),
                  controller: _confirm,
                  label: 'Confirm password',
                  newPassword: true,
                  validator: (v) => XValidator.validateConfirmPassword(v, _password.text),
                ),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                TextFormField(
                  key: const ValueKey('signup_mobile'),
                  controller: _mobile,
                  validator: XValidator.validatePhoneNumber,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumberNational],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                  onFieldSubmitted: (_) => xRun(_signUp, errorTitle: 'Could not create your ID'),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Iconsax.mobile),
                    prefixText: '+91 ',
                    labelText: XTexts.xMobileNumber,
                  ),
                ),
                const SizedBox(height: XSizes.spaceBtwSections),
                XAsyncButton(
                  key: const ValueKey('email_sign_up'),
                  label: XTexts.signUpButton,
                  icon: Iconsax.user_add,
                  errorTitle: 'Could not create your ID',
                  onPressed: _signUp,
                ),
              ],
            ),
          ),
        ),

        /// Google (only when Administration shows it; hidden while the settings load or cannot be loaded)
        if (ref.watch(appConfigProvider).value?.showGoogleSignIn ?? false) ...[
          const XOrDivider(),
          const XGoogleButton(),
        ],
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Link to Sign in
        XAuthSwitchLink(
          question: XTexts.haveAccount,
          action: XTexts.signInButton,
          onTap: () => context.pushReplacement(XRoutes.login),
        ),
      ],
    );
  }
}
