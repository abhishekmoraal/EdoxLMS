import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/location_capture.dart';
import '../../../../common/widgets/loaders/animation_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/assets/app_assets.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/validators/validation.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../../seats/screens/shifts/shifts.dart';
import '../../controllers/library_controller.dart';

/// -- Library setup in two steps (first login and "Add New Library"):
/// 1. Library details: name, full address, location and the GPS point ("Use current location").
/// 2. Shifts: the same shift setup as Settings > Shifts.
/// Everything typed lives in [onboardingProvider] (not in this screen), so Back / Next, the system or browser back
/// button and the location permission popup keep it. Step 1 creates the library (free trial); Back from step 2
/// edits it. Finish opens the app.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();

  /// Created once, filled from the saved setup; every change is saved at once.
  late final TextEditingController _ownerName, _libraryName, _address, _location;
  String? _locationError;

  OnboardingController get _setup => ref.read(onboardingProvider.notifier);

  @override
  void initState() {
    super.initState();
    final draft = ref.read(onboardingProvider);
    _ownerName = TextEditingController(
      text: draft.ownerName.isNotEmpty ? draft.ownerName : (ref.read(authControllerProvider).googleName ?? ''),
    )..addListener(() => _setup.update(ownerName: _ownerName.text));
    _libraryName = TextEditingController(text: draft.libraryName)
      ..addListener(() => _setup.update(libraryName: _libraryName.text));
    _address = TextEditingController(text: draft.address)..addListener(() => _setup.update(address: _address.text));
    _location = TextEditingController(text: draft.location)..addListener(() => _setup.update(location: _location.text));
  }

  @override
  void dispose() {
    for (final c in [_ownerName, _libraryName, _address, _location]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Whether this is the account's first library (the setup is its whole app until Finish).
  bool _isFirstLibrary(OnboardingDraft draft) {
    final libraries = ref.watch(myLibrariesProvider).value ?? const [];
    return libraries.isEmpty || (libraries.length == 1 && libraries.single.id == draft.libraryId);
  }

  /// -- Step 1 → 2: create the library (free trial), or save the changes after Back.
  Future<void> _next() async {
    final draft = ref.read(onboardingProvider);
    final formOk = _formKey.currentState!.validate();
    final point = draft.point;
    setState(() => _locationError = point == null ? 'Capture the library location to continue.' : null);
    if (!formOk || point == null || !point.isValid) return;
    final libraries = ref.read(libraryControllerProvider);
    if (draft.libraryId == null) {
      await libraries.createLibrary(
        ownerName: _ownerName.text,
        name: _libraryName.text,
        address: _address.text,
        location: _location.text,
        latitude: point.latitude,
        longitude: point.longitude,
      );
    } else {
      await libraries.updateProfile(
        draft.libraryId!,
        name: _libraryName.text,
        address: _address.text,
        location: _location.text,
        latitude: point.latitude,
        longitude: point.longitude,
      );
      _setup.showShifts();
    }
  }

  /// -- Step 2: Finish opens the app.
  void _finish() {
    _setup.finish();
    context.go(XRoutes.home);
  }

  Future<void> _signOut() async {
    _setup.finish();
    await ref.read(authControllerProvider).logout();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final draft = ref.watch(onboardingProvider);
    final step = draft.step;
    final firstLibrary = _isFirstLibrary(draft);

    return PopScope(
      // Back on the Shifts step (system or browser back) returns to the details, with everything still filled.
      canPop: step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && step == 1) _setup.backToDetails();
      },
      child: Scaffold(
        appBar: XAppBar(
          showBackArrow: step == 1 || (!firstLibrary && context.canPop()),
          leadingOnPressed: step == 1 ? _setup.backToDetails : null,
          actions: [if (firstLibrary && step == 0) TextButton(onPressed: _signOut, child: const Text(XTexts.xSignOut))],
        ),
        body: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.all(XSizes.defaultSpace),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    /// Animation and title
                    if (step == 0)
                      const Center(
                        child: XAnimation(XAssets.lottieOnboarding, size: 110, fallbackIcon: Iconsax.book_1),
                      ),
                    Text(firstLibrary ? 'Create your library' : 'Add a new library', style: textTheme.headlineMedium),
                    const SizedBox(height: XSizes.sm),
                    Text(
                      'Each library has its own members, seats, staff and subscription.',
                      style: textTheme.labelMedium,
                    ),
                    const SizedBox(height: XSizes.spaceBtwItems),

                    /// Steps
                    XStepHeader(current: step, labels: const ['Library details', 'Shifts']),
                    const SizedBox(height: XSizes.spaceBtwSections),

                    // Both steps stay built (only one shows), so nothing is rebuilt from scratch.
                    Offstage(offstage: step != 0, child: _detailsStep(context, draft, firstLibrary)),
                    if (step == 1) _shiftsStep(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailsStep(BuildContext context, OnboardingDraft draft, bool firstLibrary) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);
    final created = draft.libraryId != null;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          /// Free trial
          XRoundedContainer(
            backgroundColor: dark ? XColors.darkContainer : XColors.primaryBackground,
            child: Row(
              children: [
                const Icon(Iconsax.gift, color: XColors.primary),
                const SizedBox(width: XSizes.sm),
                Expanded(
                  child: Text(
                    created
                        ? 'Your library is created and the free trial has started. Change anything below.'
                        : 'Starts with a free trial. No payment needed now.',
                    style: textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
          if (firstLibrary && !created) ...[
            const SizedBox(height: XSizes.sm),
            XRoundedContainer(
              key: const ValueKey('staff_note'),
              backgroundColor: XColors.info.withValues(alpha: 0.10),
              child: Row(
                children: [
                  const Icon(Iconsax.people, color: XColors.info),
                  const SizedBox(width: XSizes.sm),
                  Expanded(
                    child: Text(
                      'Are you staff? Ask your library owner to add your email, then sign in with it.',
                      style: textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Owner (used when the library is created)
          if (firstLibrary && !created) ...[
            TextFormField(
              key: const ValueKey('onboarding_owner'),
              controller: _ownerName,
              textCapitalization: TextCapitalization.words,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (v) => XValidator.validateEmptyText('Your name', v),
              decoration: const InputDecoration(prefixIcon: Icon(Iconsax.user), labelText: 'Your name'),
            ),
            const SizedBox(height: XSizes.spaceBtwInputFields),
          ],

          /// Library
          TextFormField(
            key: const ValueKey('onboarding_name'),
            controller: _libraryName,
            textCapitalization: TextCapitalization.words,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (v) => XValidator.validateMinLength('Library name', v, 2),
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.book_1), labelText: 'Library name'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            key: const ValueKey('onboarding_address'),
            controller: _address,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (v) => XValidator.validateMinLength('Full address', v, 5),
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.location), labelText: 'Full address'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            key: const ValueKey('onboarding_location'),
            controller: _location,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (v) => XValidator.validateEmptyText('Location', v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Iconsax.map),
              labelText: 'Location',
              helperText: 'Area and city, or a Google Maps link',
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// GPS
          Text('Library GPS location', style: textTheme.titleMedium),
          const SizedBox(height: XSizes.sm),
          XLocationCapture(
            point: draft.point,
            errorText: _locationError,
            onCaptured: (point) {
              _setup.setPoint(point);
              setState(() => _locationError = null);
            },
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          XAsyncButton(
            key: const ValueKey('onboarding_next'),
            label: 'Next: Shifts',
            icon: Iconsax.arrow_right_3,
            errorTitle: created ? 'Could not save the library' : 'Could not create the library',
            // Enabled only with a valid captured location.
            onPressed: draft.point?.isValid ?? false ? _next : null,
          ),
          if (draft.point == null) ...[
            const SizedBox(height: XSizes.xs),
            Text(
              'Capture the library location to continue.',
              textAlign: TextAlign.center,
              style: textTheme.labelMedium,
            ),
          ],
        ],
      ),
    );
  }

  Widget _shiftsStep(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        /// Shifts (the same widget as Settings > Shifts; saved as you change them)
        const XShiftSetup(),
        const SizedBox(height: XSizes.sm),
        Text('You can change shifts any time in Settings > Shifts.', style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: XSizes.spaceBtwSections),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('onboarding_back'),
                onPressed: _setup.backToDetails,
                icon: const Icon(Iconsax.arrow_left_2),
                label: const Text('Back'),
              ),
            ),
            const SizedBox(width: XSizes.sm),
            Expanded(
              child: ElevatedButton.icon(
                key: const ValueKey('onboarding_finish'),
                onPressed: _finish,
                icon: const Icon(Iconsax.tick_circle),
                label: const Text('Finish'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// -- "1 Library details — 2 Shifts" with the current step highlighted.
class XStepHeader extends StatelessWidget {
  const XStepHeader({super.key, required this.current, required this.labels});

  final int current;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: XSizes.sm),
                color: i <= current ? XColors.primary : XColors.grey,
              ),
            ),
          CircleAvatar(
            radius: 14,
            backgroundColor: i <= current ? XColors.primary : XColors.grey,
            child: i < current
                ? const Icon(Icons.check, size: 16, color: XColors.white)
                : Text('${i + 1}', style: textTheme.labelLarge?.copyWith(color: XColors.white)),
          ),
          const SizedBox(width: XSizes.xs),
          Text(labels[i], style: i == current ? textTheme.titleSmall : textTheme.labelMedium),
        ],
      ],
    );
  }
}
