import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/validators/validation.dart';
import '../../controllers/auth_controller.dart';
import '../login/login.dart';
import '../login/widgets/login_header.dart';

/// -- After Google, a new account must add its mobile number (10-digit Indian, required) before the app opens.
class CompleteProfileScreen extends ConsumerStatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  ConsumerState<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends ConsumerState<CompleteProfileScreen> {
  /// Variables
  final _formKey = GlobalKey<FormState>();
  final _mobile = TextEditingController();
  late final _name = TextEditingController(text: ref.read(authControllerProvider).googleName ?? '');

  @override
  void dispose() {
    _mobile.dispose();
    _name.dispose();
    super.dispose();
  }

  /// -- Save, then the app opens the right screen (library setup for a new owner).
  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await ref.read(authControllerProvider).saveProfile(mobile: _mobile.text, name: _name.text);
  }

  @override
  Widget build(BuildContext context) {
    final email = ref.watch(myRolesProvider).value?.email;

    return XAuthLayout(
      showBackArrow: false,
      actions: [
        TextButton(onPressed: () => ref.read(authControllerProvider).logout(), child: const Text(XTexts.xSignOut)),
      ],
      children: [
        /// Title and SubTitle
        const LoginHeader(title: XTexts.completeProfileTitle, subTitle: XTexts.completeProfileSubTitle),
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

        /// Form
        Form(
          key: _formKey,
          child: Column(
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                validator: (v) => XValidator.validateMinLength('Your name', v, 2),
                decoration: const InputDecoration(prefixIcon: Icon(Iconsax.user), labelText: 'Your name'),
              ),
              const SizedBox(height: XSizes.spaceBtwInputFields),
              TextFormField(
                key: const ValueKey('profile_mobile'),
                controller: _mobile,
                validator: XValidator.validatePhoneNumber,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumberNational],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                onFieldSubmitted: (_) => xRun(_save, errorTitle: 'Could not save'),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Iconsax.mobile),
                  prefixText: '+91 ',
                  labelText: XTexts.xMobileNumber,
                ),
              ),
              const SizedBox(height: XSizes.spaceBtwSections),
              XAsyncButton(label: XTexts.xContinue, errorTitle: 'Could not save', onPressed: _save),
            ],
          ),
        ),
      ],
    );
  }
}
