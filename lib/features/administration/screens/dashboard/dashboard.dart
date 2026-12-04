import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/layouts/menu_grid.dart';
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
import '../../../dashboard/screens/notifications/widgets/notification_prompt.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_control_models.dart';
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
  Widget build(BuildContext context, WidgetRef ref) => XNotificationGate(child: _screen(context, ref));

  Widget _screen(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(adminDashboardProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: XAppBar(
        title: const Text('Administration'),
        actions: [
          if ((ref.watch(myRolesProvider).value?.all.length ?? 0) > 1)
            IconButton(
              tooltip: 'Switch',
              onPressed: () => context.push(XRoutes.chooseRole),
              icon: const Icon(Iconsax.arrow_swap_horizontal),
            ),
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
                  /// Revenue (tap for analytics)
                  InkWell(
                    onTap: () => context.push(XRoutes.adminRevenue),
                    borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                    child: XRoundedContainer(
                      backgroundColor: XColors.primary,
                      child: Row(
                        children: [
                          Expanded(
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
                          const Icon(Iconsax.arrow_right_3, color: Colors.white70),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: XSizes.spaceBtwItems),

                  /// Libraries
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 700 ? 5 : 2;
                      final width = (constraints.maxWidth - XSizes.gridViewSpacing * (columns - 1)) / columns;
                      final stats = [
                        ('Total libraries', d.totalLibraries, XColors.primary, LibraryGroup.all),
                        ('On trial', d.onTrial, XColors.info, LibraryGroup.trial),
                        ('Paid', d.paid, XColors.success, LibraryGroup.paid),
                        ('Expired', d.expired, XColors.error, LibraryGroup.expired),
                        ('Expiring in 7 days', d.expiringSoon, XColors.warning, LibraryGroup.endingSoon),
                      ];
                      return Wrap(
                        spacing: XSizes.gridViewSpacing,
                        runSpacing: XSizes.gridViewSpacing,
                        children: [
                          for (final (label, value, color, group) in stats)
                            SizedBox(
                              width: width,
                              child: InkWell(
                                onTap: () => context.push(XRoutes.adminLibrariesIn(group.name)),
                                borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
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
            const SizedBox(height: XSizes.sm),
            XMenuGrid(
              items: [
                XMenuGridItem(
                  icon: Iconsax.building_4,
                  title: 'All libraries',
                  subTitle: 'Owners, plans, seat limits, extend, suspend, read-only view',
                  color: XColors.primary,
                  onTap: () => context.push(XRoutes.adminLibraries),
                ),
                XMenuGridItem(
                  icon: Iconsax.chart_2,
                  title: 'Revenue analytics',
                  subTitle: 'Revenue by month and plan, trial to paid, libraries ending soon',
                  color: XColors.revenue,
                  onTap: () => context.push(XRoutes.adminRevenue),
                ),
                XMenuGridItem(
                  icon: Iconsax.message_text,
                  title: 'Message owners',
                  subTitle: 'Message all owners or a group: trials ending, expired, suspended, paid',
                  color: XColors.members,
                  onTap: () => context.push(XRoutes.adminMessageOwners),
                ),
                XMenuGridItem(
                  icon: Iconsax.crown_1,
                  title: 'Subscription plans',
                  subTitle: 'Create plans, prices and seat limits',
                  color: XColors.secondary,
                  onTap: () => context.push(XRoutes.adminPlans),
                ),
                XMenuGridItem(
                  icon: Iconsax.message_question,
                  title: 'Support inbox',
                  subTitle: 'Problems and feedback from library admins',
                  color: XColors.pending,
                  onTap: () => context.push(XRoutes.adminSupport),
                ),
                XMenuGridItem(
                  icon: Iconsax.volume_high,
                  title: 'Send announcement',
                  subTitle: 'Notify all library owners (updates, maintenance)',
                  color: XColors.expired,
                  onTap: () => context.push(XRoutes.adminAnnounce),
                ),
                XMenuGridItem(
                  icon: Iconsax.setting_2,
                  title: 'Settings',
                  subTitle: 'Devices, payments, trial and grace, maintenance, force update, limits, support',
                  color: XColors.info,
                  onTap: () => context.push(XRoutes.adminSettings),
                ),
                XMenuGridItem(
                  icon: Iconsax.finger_scan,
                  title: 'Biometric',
                  subTitle: 'Biometric machine setup of each library, and the on/off switch',
                  color: XColors.lockers,
                  onTap: () => context.push(XRoutes.adminBiometric),
                ),
                XMenuGridItem(
                  icon: Iconsax.profile_2user,
                  title: 'Admin team',
                  subTitle: 'Google accounts that can open Administration, and what each may change',
                  color: XColors.members,
                  onTap: () => context.push(XRoutes.adminTeam),
                ),
                XMenuGridItem(
                  icon: Iconsax.password_check,
                  title: 'Change password',
                  subTitle: 'Your sign-in password (or set one if you use Google)',
                  color: XColors.primaryDark,
                  onTap: () => context.push(XRoutes.changePassword),
                ),
                XMenuGridItem(
                  icon: Iconsax.cloud_add,
                  title: 'Backup',
                  subTitle: 'Download a full backup, nightly backup to Google Drive, history',
                  color: XColors.lockers,
                  onTap: () => context.push(XRoutes.adminBackup),
                ),
                XMenuGridItem(
                  icon: Iconsax.document_text,
                  title: 'Activity log',
                  subTitle: 'Every Administration action: who, what, before and after, and when',
                  color: XColors.info,
                  onTap: () => context.push(XRoutes.adminAudit),
                ),
                XMenuGridItem(
                  icon: Iconsax.document_download,
                  title: 'Export all libraries',
                  subTitle: 'One CSV with every library, owner, plan, seats and members',
                  color: XColors.primary,
                  onTap: () => xRun(() => exportAllLibraries(ref), errorTitle: 'Could not export'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
