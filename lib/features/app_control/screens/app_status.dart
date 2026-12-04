import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../routes/routes.dart';
import '../../../utils/constants/colors.dart';
import '../../../utils/constants/sizes.dart';
import '../../../utils/constants/text_strings.dart';
import '../../authentication/controllers/auth_controller.dart';
import '../controllers/app_config_controller.dart';
import 'widgets/support_contact.dart';

/// -- Maintenance mode is on: the library apps show only this message (Administration still works).
class MaintenanceScreen extends ConsumerWidget {
  const MaintenanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider).value;
    final roles = ref.watch(myRolesProvider).value;
    return _StatusPage(
      icon: Iconsax.setting_4,
      color: XColors.warning,
      title: 'App is under maintenance',
      message: (config?.maintenanceMessage ?? '').isEmpty
          ? 'EDOX Library is under maintenance. Please try again in a little while.'
          : config!.maintenanceMessage,
      actions: [
        OutlinedButton.icon(
          onPressed: () => ref.invalidate(appConfigProvider),
          icon: const Icon(Iconsax.refresh),
          label: const Text('Try again'),
        ),
        if ((roles?.all.length ?? 0) > 1)
          TextButton(onPressed: () => context.push(XRoutes.chooseRole), child: const Text('Switch')),
        TextButton(onPressed: () => ref.read(authControllerProvider).logout(), child: const Text(XTexts.xSignOut)),
      ],
    );
  }
}

/// -- This Android / iOS app is older than the minimum version set by Administration.
class UpdateRequiredScreen extends ConsumerWidget {
  const UpdateRequiredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    return _StatusPage(
      icon: Iconsax.refresh_circle,
      color: XColors.info,
      title: 'Update required',
      message:
          'This version of EDOX Library${version == null ? '' : ' ($version)'} is no longer supported. '
          'Please update the app from the Play Store or App Store to continue.',
      actions: [
        OutlinedButton.icon(
          onPressed: () => ref.invalidate(appConfigProvider),
          icon: const Icon(Iconsax.refresh),
          label: const Text('Check again'),
        ),
        const XSupportContact(message: 'Hello EDOX support, I need help updating the app.'),
      ],
    );
  }
}

class _StatusPage extends StatelessWidget {
  const _StatusPage({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
    required this.actions,
  });

  final IconData icon;
  final Color color;
  final String title, message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 40,
                    backgroundColor: color.withValues(alpha: 0.15),
                    child: Icon(icon, size: 40, color: color),
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),
                  Text(title, textAlign: TextAlign.center, style: textTheme.headlineSmall),
                  const SizedBox(height: XSizes.sm),
                  Text(
                    message,
                    key: const ValueKey('status_message'),
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),
                  Wrap(alignment: WrapAlignment.center, spacing: XSizes.sm, runSpacing: XSizes.sm, children: actions),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
