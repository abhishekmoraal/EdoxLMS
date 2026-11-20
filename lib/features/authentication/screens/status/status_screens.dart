import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/auth_controller.dart';

/// -- Shown while the app finds out which screen to open (libraries, Administration access ...).
class LoadingScreen extends ConsumerWidget {
  const LoadingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraries = ref.watch(myLibrariesProvider);
    final admin = ref.watch(isPlatformAdminProvider);
    final error = libraries.error ?? admin.error;

    return Scaffold(
      body: Center(
        child: error == null
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  XErrorView(
                    error: error,
                    onRetry: () {
                      ref.invalidate(myLibrariesProvider);
                      ref.invalidate(isPlatformAdminProvider);
                    },
                  ),
                  TextButton(
                    onPressed: () => ref.read(authControllerProvider).logout(),
                    child: const Text(XTexts.xSignOut),
                  ),
                ],
              ),
      ),
    );
  }
}

/// -- A number that is not in platform_admins tried to open the Administration app.
class AccessDeniedScreen extends ConsumerWidget {
  const AccessDeniedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: XEmptyState(
        icon: Iconsax.shield_cross,
        title: 'Access denied',
        subTitle: 'This mobile number is not allowed in Administration.',
        action: SizedBox(
          width: 240,
          child: ElevatedButton(
            onPressed: () => ref.read(authControllerProvider).logout(),
            style: ElevatedButton.styleFrom(backgroundColor: XColors.error, side: BorderSide.none),
            child: const Text(XTexts.xSignOut),
          ),
        ),
      ),
    );
  }
}
