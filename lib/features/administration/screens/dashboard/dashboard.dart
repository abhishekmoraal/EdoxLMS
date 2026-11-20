import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/constants/text_strings.dart';
import '../../../../utils/helpers/export_helper.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../../personalization/screens/settings/widgets/settings_menu_tile.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_models.dart';

/// -- Platform owner's dashboard: libraries on trial / paid / expired, revenue, trials ending soon.
class AdministrationDashboardScreen extends ConsumerWidget {
  const AdministrationDashboardScreen({super.key});

  /// One CSV row per library.
  static Future<void> exportAllLibraries(WidgetRef ref) async {
    final libraries = await ref.read(adminLibrariesProvider.future);
    final csv = XExportHelper.toCsv(
      const [
        'Library',
        'Owner',
        'Mobile',
        'Address',
        'Location',
        'Plan',
        'Status',
        'Access until',
        'Seats',
        'Seat limit',
        'Members',
        'Created',
      ],
      [
        for (final l in libraries)
          [
            l.name,
            l.ownerName,
            l.ownerPhone,
            l.address,
            l.location,
            l.planName ?? (l.isTrial ? 'Trial' : ''),
            l.statusLabel,
            XHelperFunctions.getFormattedDate(XHelperFunctions.toIndiaTime(l.accessUntil)),
            l.seatCount,
            l.seatLimit,
            l.memberCount,
            XHelperFunctions.getFormattedDate(l.createdAt),
          ],
      ],
    );
    await XExportHelper.shareCsv('edox-all-libraries-${XHelperFunctions.toDbDate(DateTime.now())}.csv', csv);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(adminDashboardProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: XAppBar(
        title: const Text('Administration'),
        actions: [
          IconButton(
            tooltip: XTexts.xSignOut,
            onPressed: () => ref.read(authControllerProvider).logout(),
            icon: const Icon(Iconsax.logout),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(adminDashboardProvider.future),
        child: ListView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          children: [
            XAsyncView<AdminDashboardModel>(
              value: dashboard,
              onRetry: () => ref.invalidate(adminDashboardProvider),
              builder: (d) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  /// Revenue
                  XRoundedContainer(
                    backgroundColor: XColors.primary,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Revenue this month', style: textTheme.labelMedium!.apply(color: Colors.white70)),
                        Text(
                          XHelperFunctions.formatRupees(d.revenueThisMonth),
                          style: textTheme.headlineMedium!.apply(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: XSizes.spaceBtwItems),

                  /// Libraries
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 700 ? 5 : 2;
                      final width = (constraints.maxWidth - XSizes.gridViewSpacing * (columns - 1)) / columns;
                      final stats = [
                        ('Total libraries', d.totalLibraries, XColors.primary),
                        ('On trial', d.onTrial, XColors.info),
                        ('Paid', d.paid, XColors.success),
                        ('Expired', d.expired, XColors.error),
                        ('Expiring in 7 days', d.expiringSoon, XColors.warning),
                      ];
                      return Wrap(
                        spacing: XSizes.gridViewSpacing,
                        runSpacing: XSizes.gridViewSpacing,
                        children: [
                          for (final (label, value, color) in stats)
                            SizedBox(
                              width: width,
                              child: XRoundedContainer(
                                backgroundColor: color.withValues(alpha: 0.12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('$value', style: textTheme.headlineMedium!.apply(color: color)),
                                    Text(label, style: textTheme.labelMedium),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),

                  /// Trial ending in 2-3 days
                  const XSectionHeading(title: 'Trials ending soon', showActionButton: false),
                  if (d.trialEnding.isEmpty)
                    Text('No free trial ends in the next 3 days.', style: textTheme.labelMedium),
                  for (final l in d.trialEnding)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Iconsax.timer_1, color: XColors.warning),
                      title: Text(l.name),
                      subtitle: Text(
                        'Ends ${XHelperFunctions.formatDateTime(l.accessUntil)}'
                        '${l.ownerPhone != null ? ' · ${XHelperFunctions.formatPhone(l.ownerPhone!)}' : ''}',
                      ),
                      trailing: l.ownerPhone == null
                          ? null
                          : IconButton(onPressed: () => XLauncher.call(l.ownerPhone!), icon: const Icon(Iconsax.call)),
                      onTap: () => context.push(XRoutes.adminLibrary(l.id)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            /// Menu
            const XSectionHeading(title: 'Manage', showActionButton: false),
            XSettingsMenuTile(
              icon: Iconsax.building_4,
              title: 'All libraries',
              subTitle: 'Owners, plans, manual extension, read-only view',
              onTap: () => context.push(XRoutes.adminLibraries),
            ),
            XSettingsMenuTile(
              icon: Iconsax.crown_1,
              title: 'Subscription plans',
              subTitle: 'Create plans, prices and seat limits',
              onTap: () => context.push(XRoutes.adminPlans),
            ),
            XSettingsMenuTile(
              icon: Iconsax.message_question,
              title: 'Support inbox',
              subTitle: 'Problems and feedback from library admins',
              onTap: () => context.push(XRoutes.adminSupport),
            ),
            XSettingsMenuTile(
              icon: Iconsax.volume_high,
              title: 'Send announcement',
              subTitle: 'Notify all library owners (updates, maintenance)',
              onTap: () => context.push(XRoutes.adminAnnounce),
            ),
            XSettingsMenuTile(
              icon: Iconsax.message_edit,
              title: 'Daily summary message',
              subTitle: 'Template of the evening summary sent to owners',
              onTap: () => context.push(XRoutes.adminSettings),
            ),
            XSettingsMenuTile(
              icon: Iconsax.document_download,
              title: 'Export all libraries',
              subTitle: 'One CSV with every library, owner, plan, seats and members',
              onTap: () => xRun(() => exportAllLibraries(ref), errorTitle: 'Could not export'),
            ),
          ],
        ),
      ),
    );
  }
}
