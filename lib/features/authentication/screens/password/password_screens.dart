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
import '../../controllers/auth_controller.dart';
import '../check_email/check_email.dart';
import '../login/login.dart';
import '../login/widgets/auth_fields.dart';
import '../login/widgets/login_header.dart';

/// -- Forgot password: enter the email, Supabase sends a link that opens "Set a new password".
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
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
        const LoginHeader(title: XTexts.forgotPasswordTitle, subTitle: XTexts.forgotPasswordSubTitle),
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
    XLoaders.successSnackBar(title: 'Password saved', message: 'Use it next time you sign in with your email.');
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
    final email = ref.watch(myRolesProvider).value?.email;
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
                      ? 'Your new password works from the next sign-in${email == null ? '' : ' with $email'}.'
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
