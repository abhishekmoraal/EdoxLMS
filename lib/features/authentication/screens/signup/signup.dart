import 'package:flutter/material.dart';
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
import '../login/login.dart';
import '../login/widgets/auth_fields.dart';
import '../login/widgets/login_header.dart';

/// -- Create your ID: name, mobile number (+91), OTP (while Administration asks for one), password (with strength)
/// and confirm password. The new ID is signed in at once.
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  /// Variables
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    for (final c in [_name, _mobile, _otp, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  /// -- Create the ID; the app then opens the library setup.
  Future<void> _signUp() async {
    if (!_formKey.currentState!.validate()) return;
    await ref
        .read(authControllerProvider)
        .signUpWithMobile(name: _name.text, mobile: _mobile.text, password: _password.text, otp: _otp.text);
  }

  Future<bool> _sendOtp() async {
    if (XValidator.validatePhoneNumber(_mobile.text) != null) {
      _formKey.currentState!.validate();
      return false;
    }
    await ref.read(authControllerProvider).sendOtp(_mobile.text, 'signup');
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final otp = ref.watch(appConfigProvider).value?.otpOnSignUp ?? false;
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
                TextFormField(
                  key: const ValueKey('signup_name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.name],
                  validator: (v) => XValidator.validateMinLength('Your name', v, 2),
                  decoration: const InputDecoration(prefixIcon: Icon(Iconsax.user), labelText: 'Your name'),
                ),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XMobileField(controller: _mobile, fieldKey: const ValueKey('signup_mobile')),
                if (otp) ...[
                  const SizedBox(height: XSizes.spaceBtwInputFields),
                  XOtpField(controller: _otp, onSend: _sendOtp),
                ],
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
                  onSubmitted: (_) => xRun(_signUp, errorTitle: 'Could not create your ID'),
                ),
                const SizedBox(height: XSizes.spaceBtwSections),
                XAsyncButton(
                  key: const ValueKey('mobile_sign_up'),
                  label: XTexts.signUpButton,
                  icon: Iconsax.user_add,
                  errorTitle: 'Could not create your ID',
                  onPressed: _signUp,
                ),
              ],
            ),
          ),
        ),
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
