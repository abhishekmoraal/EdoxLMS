import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../dashboard/screens/notifications/widgets/notification_prompt.dart';
import '../../controllers/auth_controller.dart';
import '../../models/user_roles.dart';

/// -- Role picker: "Enter into Administration" on top, then `<Library> – Admin` for each owned library, then
/// `<Library> – Staff`. Shown after login when the number has more than one role, and from the Switch button
/// (no logout). The choice is remembered on this device.
class ChooseRoleScreen extends ConsumerWidget {
  const ChooseRoleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => XNotificationGate(child: _screen(context, ref));

  Widget _screen(BuildContext context, WidgetRef ref) {
    final roles = ref.watch(myRolesProvider);
    final current = ref.watch(resolvedRoleProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: XAppBar(
        title: const Text('Choose where to go'),
        showBackArrow: current != null && context.canPop(),
        actions: [
          IconButton(
            tooltip: XTexts.xSignOut,
            onPressed: () => ref.read(authControllerProvider).logout(),
            icon: const Icon(Iconsax.logout),
          ),
        ],
      ),
      body: XAsyncView<UserRoles>(
        value: roles,
        onRetry: () => ref.invalidate(myRolesProvider),
        builder: (r) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              children: [
                Text(
                  'This number has more than one role. Choose one; you can switch any time in Settings.',
                  style: textTheme.labelMedium,
                ),
                const SizedBox(height: XSizes.spaceBtwItems),
                for (final role in r.all) ...[
                  _RoleTile(role: role, selected: current?.key == role.key),
                  const SizedBox(height: XSizes.sm),
                ],
                const SizedBox(height: XSizes.spaceBtwItems),
                OutlinedButton.icon(
                  onPressed: () => context.go('${XRoutes.onboarding}?add=1'),
                  icon: const Icon(Iconsax.add),
                  label: const Text('Create a new library'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleTile extends ConsumerWidget {
  const _RoleTile({required this.role, required this.selected});

  final AppRole role;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final color = role.isAdministration ? XColors.secondary : (role.isOwner ? XColors.primary : XColors.info);
    return InkWell(
      key: ValueKey('role_${role.key}'),
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      onTap: () async {
        final router = GoRouter.of(context);
        await ref.read(authControllerProvider).openRole(role);
        router.go(role.isAdministration ? XRoutes.administration : XRoutes.home);
      },
      child: XRoundedContainer(
        showBorder: true,
        borderColor: selected ? XColors.primary : XColors.borderLight,
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(
                role.isAdministration ? Iconsax.shield_tick : (role.isOwner ? Iconsax.building_4 : Iconsax.user),
                color: color,
              ),
            ),
            const SizedBox(width: XSizes.md),
            Expanded(child: Text(role.label, style: textTheme.titleMedium)),
            if (role.suspended) const XStatusChip(label: 'Suspended', color: XColors.warning),
            if (selected) const Icon(Iconsax.tick_circle, color: XColors.primary),
            const Icon(Iconsax.arrow_right_3, size: 16, color: XColors.darkGrey),
          ],
        ),
      ),
    );
  }
}
