import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/helpers/helper_function.dart';

/// -- First screen. Admin login is the main action; Administration is only a small,
/// low-visibility link, since the product is for library owners.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = XHelperFunctions.isDarkMode(context);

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
                      CircleAvatar(
                        radius: 44,
                        backgroundColor: dark ? XColors.darkContainer : XColors.primaryBackground,
                        child: const Icon(Iconsax.book_1, size: 44, color: XColors.primary),
                      ),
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

                      /// Admin Button
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () => context.push(XRoutes.adminLogin),
                          icon: const Icon(Iconsax.shop),
                          label: const Text(XTexts.youAreAdmin),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            /// Administration Link (kept small on purpose)
            Positioned(
              right: XSizes.sm,
              bottom: XSizes.sm,
              child: TextButton(
                onPressed: () => context.push(XRoutes.administrationLogin),
                style: TextButton.styleFrom(
                  foregroundColor: XColors.darkGrey.withValues(alpha: 0.7),
                  textStyle: const TextStyle(fontSize: 11),
                ),
                child: const Text(XTexts.administrationLink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
