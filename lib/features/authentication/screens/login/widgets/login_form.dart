import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/constants/text_strings.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../../utils/validators/validation.dart';

/// -- Mobile number form. WhatsApp OTP is wired up in the login build step; until then the
/// number is only validated and debug builds offer a preview shortcut into the app.
class LoginForm extends StatefulWidget {
  const LoginForm({super.key, required this.role});

  final LoginRole role;

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  /// Variables
  final _loginFormKey = GlobalKey<FormState>();
  final _mobile = TextEditingController();

  @override
  void dispose() {
    _mobile.dispose();
    super.dispose();
  }

  /// -- Send OTP
  void _sendOtp() {
    if (!_loginFormKey.currentState!.validate()) return;
    XLoaders.infoSnackBar(title: XTexts.xSendOtp, message: XTexts.otpComingSoon);
  }

  /// -- Developer preview (debug builds only)
  void _skipToApp() {
    context.go(widget.role == LoginRole.administration ? XRoutes.administration : XRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _loginFormKey,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: XSizes.spaceBtwSections),
        child: Column(
          children: [
            /// Mobile Number
            TextFormField(
              controller: _mobile,
              validator: XValidator.validatePhoneNumber,
              keyboardType: TextInputType.phone,
              autofillHints: const [AutofillHints.telephoneNumberNational],
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
              onFieldSubmitted: (_) => _sendOtp(),
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.mobile),
                prefixText: '+91 ',
                labelText: XTexts.xMobileNumber,
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            /// Send OTP Button
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(onPressed: _sendOtp, child: const Text(XTexts.xSendOtp)),
            ),

            /// Developer Preview
            if (kDebugMode) ...[
              const SizedBox(height: XSizes.spaceBtwItems),
              TextButton(onPressed: _skipToApp, child: const Text(XTexts.skipToApp)),
            ],
          ],
        ),
      ),
    );
  }
}
