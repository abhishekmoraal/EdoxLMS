import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/constants/text_strings.dart';
import '../../../../../utils/validators/validation.dart';
import '../../../controllers/auth_controller.dart';
import '../../otp/otp.dart';

/// -- Mobile number form. The OTP is sent on WhatsApp, then the OTP screen opens.
class LoginForm extends ConsumerStatefulWidget {
  const LoginForm({super.key, required this.role});

  final LoginRole role;

  @override
  ConsumerState<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends ConsumerState<LoginForm> {
  /// Variables
  final _loginFormKey = GlobalKey<FormState>();
  final _mobile = TextEditingController();

  @override
  void dispose() {
    _mobile.dispose();
    super.dispose();
  }

  /// -- Send OTP
  Future<void> _sendOtp() async {
    if (!_loginFormKey.currentState!.validate()) return;
    final mobile = _mobile.text.trim();
    await ref.read(authControllerProvider).sendOtp(mobile);
    if (mounted) {
      context.push(
        XRoutes.otp,
        extra: OtpArgs(mobile: mobile, role: widget.role),
      );
    }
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
              onFieldSubmitted: (_) => xRun(_sendOtp, errorTitle: 'Could not send the OTP'),
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.mobile),
                prefixText: '+91 ',
                labelText: XTexts.xMobileNumber,
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            /// Send OTP Button
            XAsyncButton(label: XTexts.xSendOtp, errorTitle: 'Could not send the OTP', onPressed: _sendOtp),
          ],
        ),
      ),
    );
  }
}
