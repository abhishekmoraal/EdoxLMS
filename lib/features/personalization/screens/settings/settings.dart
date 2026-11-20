import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/popups/loaders.dart';
import '../../controllers/theme_controller.dart';
import 'widgets/settings_menu_tile.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeControllerProvider);
    final textTheme = Theme.of(context).textTheme;
    void comingSoon(String title) => XLoaders.infoSnackBar(title: '$title is coming soon');

    return Scaffold(
      appBar: const XAppBar(title: Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          /// Library card
          XRoundedContainer(
            backgroundColor: XColors.primary,
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 26,
                  backgroundColor: Colors.white,
                  child: Icon(Iconsax.book_1, color: XColors.primaryDark),
                ),
                const SizedBox(width: XSizes.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Your library', style: textTheme.headlineSmall!.apply(color: Colors.white)),
                      Text(
                        'Library details appear after login',
                        style: textTheme.bodyMedium!.apply(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Library
          const XSectionHeading(title: 'Library', showActionButton: false),
          XSettingsMenuTile(
            icon: Iconsax.shop,
            title: 'Library profile',
            subTitle: 'Name, address and location',
            onTap: () => comingSoon('Library profile'),
          ),
          XSettingsMenuTile(
            icon: Iconsax.timer_1,
            title: 'Slots / shifts',
            subTitle: 'Timings and default fee of each slot',
            onTap: () => comingSoon('Slots / shifts'),
          ),
          XSettingsMenuTile(
            icon: Iconsax.profile_2user,
            title: 'Team members',
            subTitle: 'Staff logins and their permissions',
            onTap: () => comingSoon('Team members'),
          ),
          XSettingsMenuTile(
            icon: Iconsax.crown_1,
            title: 'Subscription',
            subTitle: 'Current plan, expiry and upgrade',
            onTap: () => comingSoon('Subscription'),
          ),
          XSettingsMenuTile(
            icon: Iconsax.trash,
            title: 'Bin',
            subTitle: 'Deleted members and seats (kept 1 month)',
            onTap: () => comingSoon('Bin'),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Theme
          const XSectionHeading(title: 'Theme', showActionButton: false),
          const SizedBox(height: XSizes.spaceBtwItems),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Iconsax.mobile)),
              ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Iconsax.sun_1)),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Iconsax.moon)),
            ],
            selected: {themeMode},
            onSelectionChanged: (selection) => ref.read(themeControllerProvider.notifier).changeTheme(selection.first),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Help
          const XSectionHeading(title: 'Help', showActionButton: false),
          XSettingsMenuTile(
            icon: Iconsax.support,
            title: 'Support',
            subTitle: 'Send a problem or feedback to Administration',
            onTap: () => comingSoon('Support'),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Sign out
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => context.go(XRoutes.start),
              icon: const Icon(Iconsax.logout),
              label: const Text(XTexts.xSignOut),
            ),
          ),
        ],
      ),
    );
  }
}
