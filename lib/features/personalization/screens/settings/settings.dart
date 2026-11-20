import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/theme_controller.dart';
import 'widgets/export_data.dart';
import 'widgets/settings_menu_tile.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeControllerProvider);
    final library = ref.watch(currentLibraryProvider)!;
    final textTheme = Theme.of(context).textTheme;
    final owner = library.isOwner;
    final until = XHelperFunctions.getFormattedDate(XHelperFunctions.toIndiaTime(library.accessUntil));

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
                      Text(
                        library.name,
                        style: textTheme.headlineSmall!.apply(color: Colors.white),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        library.isTrial ? 'Free trial until $until' : '${library.planName ?? 'Plan'} until $until',
                        style: textTheme.bodyMedium!.apply(color: Colors.white),
                      ),
                      Text(
                        owner ? 'Owner' : (library.isReadOnly ? 'Support view' : 'Staff'),
                        style: textTheme.labelMedium!.apply(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Library (owner)
          if (owner) ...[
            const XSectionHeading(title: 'Library', showActionButton: false),
            XSettingsMenuTile(
              icon: Iconsax.shop,
              title: 'Library profile',
              subTitle: 'Name, address and location',
              onTap: () => context.push(XRoutes.libraryProfile),
            ),
            XSettingsMenuTile(
              icon: Iconsax.timer_1,
              title: 'Shifts',
              subTitle: 'Turn shifts on, rename them, timings and monthly fee',
              onTap: () => context.push(XRoutes.shifts),
            ),
            XSettingsMenuTile(
              icon: Iconsax.profile_2user,
              title: 'Team members',
              subTitle: 'Staff logins and their permissions',
              onTap: () => context.push(XRoutes.team),
            ),
            XSettingsMenuTile(
              icon: Iconsax.crown_1,
              title: 'Subscription',
              subTitle: 'Current plan, expiry and upgrade',
              onTap: () => context.push(XRoutes.subscription),
            ),
            XSettingsMenuTile(
              icon: Iconsax.trash,
              title: 'Bin',
              subTitle: 'Deleted members and seats (kept 1 month)',
              onTap: () => context.push(XRoutes.bin),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),
          ],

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

          /// Help and data
          const XSectionHeading(title: 'Help', showActionButton: false),
          if (!library.isReadOnly)
            XSettingsMenuTile(
              icon: Iconsax.support,
              title: 'Support',
              subTitle: 'Send a problem or feedback to Administration',
              onTap: () => context.push(XRoutes.support),
            ),
          if (owner)
            XSettingsMenuTile(
              icon: Iconsax.document_download,
              title: 'Export data',
              subTitle: 'All members, payments, expenses and seats as CSV (Excel)',
              onTap: () => xRun(() => XExportData.exportLibrary(ref, library), errorTitle: 'Could not export'),
            ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Sign out
          if (!library.isReadOnly)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => ref.read(authControllerProvider).logout(),
                icon: const Icon(Iconsax.logout),
                label: const Text(XTexts.xSignOut),
              ),
            ),
        ],
      ),
    );
  }
}
