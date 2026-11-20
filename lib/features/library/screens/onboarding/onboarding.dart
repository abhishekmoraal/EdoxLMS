import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/validators/validation.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../controllers/library_controller.dart';

/// -- First login (and "Add New Library"): library name, full address and location. Starts a 1-month free trial.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _ownerName = TextEditingController();
  final _libraryName = TextEditingController();
  final _address = TextEditingController();
  final _location = TextEditingController();

  @override
  void dispose() {
    _ownerName.dispose();
    _libraryName.dispose();
    _address.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    await ref
        .read(libraryControllerProvider)
        .createLibrary(
          ownerName: _ownerName.text,
          name: _libraryName.text,
          address: _address.text,
          location: _location.text,
        );
    if (mounted) context.go(XRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);
    final hasLibraries = (ref.watch(myLibrariesProvider).value ?? const []).isNotEmpty;

    return Scaffold(
      appBar: XAppBar(
        showBackArrow: hasLibraries && context.canPop(),
        actions: [
          if (!hasLibraries)
            TextButton(onPressed: () => ref.read(authControllerProvider).logout(), child: const Text(XTexts.xSignOut)),
        ],
      ),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    /// Title
                    Text(hasLibraries ? 'Add a new library' : 'Set up your library', style: textTheme.headlineMedium),
                    const SizedBox(height: XSizes.sm),
                    Text(
                      'Each library has its own members, seats, staff and subscription.',
                      style: textTheme.labelMedium,
                    ),
                    const SizedBox(height: XSizes.spaceBtwItems),

                    /// Free trial
                    XRoundedContainer(
                      backgroundColor: dark ? XColors.darkContainer : XColors.primaryBackground,
                      child: Row(
                        children: [
                          const Icon(Iconsax.gift, color: XColors.primary),
                          const SizedBox(width: XSizes.sm),
                          Expanded(
                            child: Text(
                              'Your first month is free. No payment needed now.',
                              style: textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: XSizes.spaceBtwSections),

                    /// Owner
                    if (!hasLibraries) ...[
                      TextFormField(
                        controller: _ownerName,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) => XValidator.validateEmptyText('Your name', v),
                        decoration: const InputDecoration(prefixIcon: Icon(Iconsax.user), labelText: 'Your name'),
                      ),
                      const SizedBox(height: XSizes.spaceBtwInputFields),
                    ],

                    /// Library
                    TextFormField(
                      controller: _libraryName,
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => XValidator.validateMinLength('Library name', v, 2),
                      decoration: const InputDecoration(prefixIcon: Icon(Iconsax.book_1), labelText: 'Library name'),
                    ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    TextFormField(
                      controller: _address,
                      maxLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                      validator: (v) => XValidator.validateMinLength('Full address', v, 5),
                      decoration: const InputDecoration(prefixIcon: Icon(Iconsax.location), labelText: 'Full address'),
                    ),
                    const SizedBox(height: XSizes.spaceBtwInputFields),
                    TextFormField(
                      controller: _location,
                      validator: (v) => XValidator.validateEmptyText('Location', v),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Iconsax.map),
                        labelText: 'Location',
                        helperText: 'Area and city, or a Google Maps link',
                      ),
                    ),
                    const SizedBox(height: XSizes.spaceBtwSections),

                    XAsyncButton(
                      label: 'Start free trial',
                      errorTitle: 'Could not create the library',
                      onPressed: _create,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
