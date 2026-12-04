import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/images/logo.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';

/// -- First screen: Sign in or Create your ID (Google) for everyone. After Google the app opens the right role.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(XSizes.defaultSpace),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      /// Logo
                      const XLogo(size: 96),
                      const SizedBox(height: XSizes.spaceBtwSections),

                      /// Title and SubTitle
                      Text(
                        XTexts.startTitle,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: XSizes.sm),
                      Text(
                        XTexts.startSubTitle,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: XSizes.spaceBtwSections),

                      /// Sign in and Create your ID
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () => context.push(XRoutes.login),
                          icon: const Icon(Iconsax.login),
                          label: const Text(XTexts.signInButton),
                        ),
                      ),
                      const SizedBox(height: XSizes.spaceBtwItems),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => context.push(XRoutes.signUp),
                          icon: const Icon(Iconsax.user_add),
                          label: const Text(XTexts.signUpButton),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
