import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../app_control/controllers/app_config_controller.dart';
import '../../../app_control/screens/widgets/support_contact.dart';
import '../../controllers/auth_controller.dart';
import '../check_email/check_email.dart';
import '../login/login.dart';
import '../login/widgets/auth_fields.dart';
import '../login/widgets/login_header.dart';

/// -- Forgot password: with an OTP to the mobile number while Administration asks for OTPs (and they can be sent);
/// otherwise the EDOX support contact.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _mobile = TextEditingController();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    for (final c in [_mobile, _otp, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<bool> _sendOtp() async {
    if (XValidator.validatePhoneNumber(_mobile.text) != null) {
      _formKey.currentState!.validate();
      return false;
    }
    await ref.read(authControllerProvider).sendOtp(_mobile.text, 'reset');
    return true;
  }

  /// -- Saves the new password and signs in (the app then opens as usual).
  Future<void> _reset() async {
    if (!_formKey.currentState!.validate()) return;
    await ref
        .read(authControllerProvider)
        .resetPasswordWithOtp(mobile: _mobile.text, otp: _otp.text, password: _password.text);
    XLoaders.successSnackBar(title: 'Password saved', message: 'Use it next time you sign in.');
  }

  @override
  Widget build(BuildContext context) {
    final available = ref.watch(otpResetAvailableProvider);
    return XAuthLayout(
      children: [
        LoginHeader(
          title: XTexts.forgotPasswordTitle,
          subTitle: available.value == true ? XTexts.forgotPasswordSubTitle : XTexts.forgotPasswordSupport,
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
        if (available.isLoading)
          const Center(child: CircularProgressIndicator())
        else if (available.value != true)
          /// OTP is off (or not set up): contact support
          const XSupportContact(
            key: ValueKey('reset_contact_support'),
            message: 'Hello EDOX support, I forgot the password of my EDOX Library ID.',
          )
        else
          /// Mobile number, OTP and the new password
          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                XMobileField(controller: _mobile),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XOtpField(controller: _otp, onSend: _sendOtp),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XPasswordField(
                  key: const ValueKey('new_password'),
                  controller: _password,
                  label: 'New password',
                  newPassword: true,
                  validator: XValidator.validatePassword,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: XSizes.sm),
                XPasswordStrength(password: _password.text),
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XPasswordField(
                  key: const ValueKey('confirm_new_password'),
                  controller: _confirm,
                  label: 'Confirm new password',
                  newPassword: true,
                  validator: (v) => XValidator.validateConfirmPassword(v, _password.text),
                ),
                const SizedBox(height: XSizes.spaceBtwSections),
                XAsyncButton(
                  key: const ValueKey('reset_with_otp'),
                  label: 'Save new password',
                  icon: Iconsax.password_check,
                  errorTitle: 'Could not save the password',
                  onPressed: _reset,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// -- Forgot password of an old email account: Supabase emails a link that opens "Set a new password".
class EmailForgotPasswordScreen extends ConsumerStatefulWidget {
  const EmailForgotPasswordScreen({super.key});

  @override
  ConsumerState<EmailForgotPasswordScreen> createState() => _EmailForgotPasswordScreenState();
}

class _EmailForgotPasswordScreenState extends ConsumerState<EmailForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_formKey.currentState!.validate()) return;
    final email = _email.text.trim().toLowerCase();
    await ref.read(authControllerProvider).sendPasswordReset(email);
    if (mounted) context.pushReplacement(XRoutes.checkEmail, extra: CheckEmailArgs(email: email, reset: true));
  }

  @override
  Widget build(BuildContext context) {
    return XAuthLayout(
      children: [
        const LoginHeader(title: XTexts.forgotPasswordTitle, subTitle: XTexts.emailResetSubTitle),
        const SizedBox(height: XSizes.spaceBtwSections),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              XEmailField(
                controller: _email,
                onSubmitted: (_) => xRun(_send, errorTitle: 'Could not send'),
              ),
              const SizedBox(height: XSizes.spaceBtwSections),
              XAsyncButton(
                key: const ValueKey('send_reset'),
                label: 'Send reset link',
                icon: Iconsax.send_1,
                errorTitle: 'Could not send',
                onPressed: _send,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// -- An old email / Google account moves to mobile login before the app opens: mobile number, OTP (while an OTP
/// setting is on) and a password. Its libraries, roles and data stay.
class MoveToMobileScreen extends ConsumerStatefulWidget {
  const MoveToMobileScreen({super.key});

  @override
  ConsumerState<MoveToMobileScreen> createState() => _MoveToMobileScreenState();
}

class _MoveToMobileScreenState extends ConsumerState<MoveToMobileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _mobile = TextEditingController(text: ref.read(myRolesProvider).value?.mobile ?? '');
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    for (final c in [_mobile, _otp, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<bool> _sendOtp() async {
    if (XValidator.validatePhoneNumber(_mobile.text) != null) {
      _formKey.currentState!.validate();
      return false;
    }
    await ref.read(authControllerProvider).sendOtp(_mobile.text, 'migrate');
    return true;
  }

  Future<void> _move() async {
    if (!_formKey.currentState!.validate()) return;
    await ref
        .read(authControllerProvider)
        .moveToMobileLogin(mobile: _mobile.text, password: _password.text, otp: _otp.text);
    XLoaders.successSnackBar(
      title: 'Mobile login ready',
      message: 'From now on sign in with +91 ${_mobile.text.trim()} and your new password.',
    );
  }

  @override
  Widget build(BuildContext context) {
    // The profile's mobile number is filled in once the roles have loaded.
    ref.listen(myRolesProvider, (_, next) {
      final mobile = next.value?.mobile;
      if (_mobile.text.isEmpty && mobile != null) _mobile.text = mobile;
    });
    final email = ref.watch(myRolesProvider).value?.email;
    final otp = ref.watch(appConfigProvider).value?.otpEnabled ?? false;
    return XAuthLayout(
      showBackArrow: false,
      actions: [
        TextButton(onPressed: () => ref.read(authControllerProvider).logout(), child: const Text(XTexts.xSignOut)),
      ],
      children: [
        const LoginHeader(title: XTexts.moveToMobileTitle, subTitle: XTexts.moveToMobileSubTitle),
        if (email != null) ...[
          const SizedBox(height: XSizes.sm),
          Row(
            children: [
              const Icon(Iconsax.sms, size: 18),
              const SizedBox(width: XSizes.xs),
              Expanded(child: Text(email, style: Theme.of(context).textTheme.titleSmall)),
            ],
          ),
        ],
        const SizedBox(height: XSizes.spaceBtwSections),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              XMobileField(controller: _mobile, fieldKey: const ValueKey('move_mobile')),
              if (otp) ...[
                const SizedBox(height: XSizes.spaceBtwInputFields),
                XOtpField(controller: _otp, onSend: _sendOtp),
              ],
              const SizedBox(height: XSizes.spaceBtwInputFields),
              XPasswordField(
                key: const ValueKey('new_password'),
                controller: _password,
                label: 'New password',
                newPassword: true,
                validator: XValidator.validatePassword,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: XSizes.sm),
              XPasswordStrength(password: _password.text),
              const SizedBox(height: XSizes.spaceBtwInputFields),
              XPasswordField(
                key: const ValueKey('confirm_new_password'),
                controller: _confirm,
                label: 'Confirm new password',
                newPassword: true,
                validator: (v) => XValidator.validateConfirmPassword(v, _password.text),
              ),
              const SizedBox(height: XSizes.spaceBtwSections),
              XAsyncButton(
                key: const ValueKey('move_to_mobile'),
                label: XTexts.xContinue,
                icon: Iconsax.mobile,
                errorTitle: 'Could not move your ID',
                onPressed: _move,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// -- New password + confirm with the strength bar. Shared by "Set a new password" and "Change password".
class XNewPasswordForm extends ConsumerStatefulWidget {
  const XNewPasswordForm({super.key, required this.buttonLabel, required this.onSaved});

  final String buttonLabel;

  /// After the password was saved.
  final VoidCallback onSaved;

  @override
  ConsumerState<XNewPasswordForm> createState() => _XNewPasswordFormState();
}

class _XNewPasswordFormState extends ConsumerState<XNewPasswordForm> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await ref.read(authControllerProvider).updatePassword(_password.text);
    XLoaders.successSnackBar(title: 'Password saved', message: 'Use it next time you sign in.');
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          XPasswordField(
            key: const ValueKey('new_password'),
            controller: _password,
            label: 'New password',
            newPassword: true,
            validator: XValidator.validatePassword,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: XSizes.sm),
          XPasswordStrength(password: _password.text),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          XPasswordField(
            key: const ValueKey('confirm_new_password'),
            controller: _confirm,
            label: 'Confirm new password',
            newPassword: true,
            validator: (v) => XValidator.validateConfirmPassword(v, _password.text),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            key: const ValueKey('save_password'),
            label: widget.buttonLabel,
            icon: Iconsax.password_check,
            errorTitle: 'Could not save the password',
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

/// -- Opened from the reset link (the user is signed in for this only). After saving, the app opens as usual.
class ResetPasswordScreen extends ConsumerWidget {
  const ResetPasswordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return XAuthLayout(
      showBackArrow: false,
      actions: [
        TextButton(onPressed: () => ref.read(authControllerProvider).logout(), child: const Text(XTexts.xSignOut)),
      ],
      children: [
        const LoginHeader(
          title: XTexts.setNewPasswordTitle,
          subTitle: 'Choose a new password for your ID. Then the app opens as usual.',
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
        // The router opens the app once the reset is done (passwordRecoveryProvider turns false).
        XNewPasswordForm(buttonLabel: 'Save new password', onSaved: () {}),
      ],
    );
  }
}

/// -- Settings > Change password (owners, staff and Administration). A Google-only account sets its first password
/// here, so it can also sign in with email.
class ChangePasswordScreen extends ConsumerWidget {
  const ChangePasswordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasPassword = ref.read(authControllerProvider).hasPassword;
    final roles = ref.watch(myRolesProvider).value;
    final email = roles?.email;
    final login = roles == null
        ? null
        : !roles.needsPhoneLogin && roles.mobile != null
        ? '+91 ${roles.mobile}'
        : email;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: XAppBar(title: Text(hasPassword ? XTexts.changePasswordTitle : 'Set a password'), showBackArrow: true),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  hasPassword
                      ? 'Your new password works from the next sign-in${login == null ? '' : ' with $login'}.'
                      : 'You sign in with Google. Set a password to also sign in with '
                            '${email ?? 'your email'} and a password.',
                  style: textTheme.labelMedium,
                ),
                const SizedBox(height: XSizes.spaceBtwSections),
                XNewPasswordForm(
                  buttonLabel: hasPassword ? XTexts.changePasswordTitle : 'Set password',
                  onSaved: () {
                    if (context.mounted && context.canPop()) context.pop();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
