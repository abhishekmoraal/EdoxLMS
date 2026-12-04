import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/library/library_repository.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../reports/screens/widgets/report_sheet.dart';
import '../../../subscription/models/plan_models.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_models.dart';
import '../../../subscription/controllers/subscription_controller.dart';
import '../../../subscription/screens/widgets/subscription_history.dart';
import '../audit/audit_log.dart';
import '../../../subscription/screens/widgets/subscription_widgets.dart';
import 'widgets/delete_library_sheet.dart';
import 'widgets/plan_dates_sheet.dart';
import 'widgets/library_controls.dart';
import 'libraries.dart';

/// -- One library: owner contact, plan and status, payments; extend, change plan and seat limit, edit, suspend,
/// message the owner, open read-only, export; and what admins did to it.
class AdminLibraryDetailScreen extends ConsumerWidget {
  const AdminLibraryDetailScreen({super.key, required this.libraryId});

  final String libraryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraries = ref.watch(adminLibrariesProvider);

    return XAsyncView<List<AdminLibraryModel>>(
      value: libraries,
      onRetry: () => ref.invalidate(adminLibrariesProvider),
      builder: (list) {
        final l = list.where((x) => x.id == libraryId).firstOrNull;
        if (l == null) {
          return const Scaffold(
            body: XEmptyState(icon: Iconsax.building_4, title: 'Library not found'),
          );
        }
        final textTheme = Theme.of(context).textTheme;
        return Scaffold(
          appBar: XAppBar(title: Text(l.name), showBackArrow: true),
          body: ListView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            children: [
              /// Current subscription
              XCurrentSubscription(library: l),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Suspended and admin note
              if (l.isSuspended) ...[
                XRoundedContainer(
                  backgroundColor: XColors.warning.withValues(alpha: 0.12),
                  child: Row(
                    children: [
                      const Icon(Iconsax.lock, color: XColors.warning),
                      const SizedBox(width: XSizes.md),
                      Expanded(
                        child: Text(
                          'Suspended on ${XHelperFunctions.formatDateTime(l.suspendedAt!)}\n'
                          'Reason: ${l.suspendedReason ?? '-'}',
                          style: textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: XSizes.sm),
              ],
              if (l.adminNote != null) ...[
                XRoundedContainer(
                  backgroundColor: XColors.info.withValues(alpha: 0.10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Iconsax.note, color: XColors.info),
                      const SizedBox(width: XSizes.md),
                      Expanded(child: Text(l.adminNote!, style: textTheme.bodyMedium)),
                    ],
                  ),
                ),
                const SizedBox(height: XSizes.sm),
              ],

              /// Owner
              XInfoRow(label: 'Owner', value: l.ownerName, icon: Iconsax.user),
              XInfoRow(
                label: 'Mobile',
                value: l.ownerPhone == null ? null : XHelperFunctions.formatPhone(l.ownerPhone!),
                icon: Iconsax.mobile,
              ),
              XInfoRow(label: 'Email', value: l.ownerEmail, icon: Iconsax.sms),
              XInfoRow(label: 'Address', value: l.address, icon: Iconsax.location),
              XInfoRow(label: 'Location', value: l.location, icon: Iconsax.map),
              XInfoRow(label: 'Created', value: XHelperFunctions.formatDateTime(l.createdAt), icon: Iconsax.calendar_1),
              Wrap(
                children: [
                  if (l.ownerPhone != null) ...[
                    TextButton.icon(
                      onPressed: () => XLauncher.call(l.ownerPhone!),
                      icon: const Icon(Iconsax.call),
                      label: const Text('Call'),
                    ),
                    TextButton.icon(
                      onPressed: () => XLauncher.whatsApp(l.ownerPhone!, 'Hello from EDOX Library support.'),
                      icon: const Icon(Iconsax.message),
                      label: const Text('WhatsApp'),
                    ),
                  ],
                  TextButton.icon(
                    onPressed: () => XLibraryControls.message(context, l),
                    icon: const Icon(Iconsax.message_text),
                    label: const Text('Message owner'),
                  ),
                ],
              ),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Actions
              XAsyncButton(
                key: const ValueKey('change_plan_dates'),
                label: 'Change plan dates',
                icon: Iconsax.calendar_add,
                onPressed: () => XPlanDatesSheet.show(context, l),
              ),
              const SizedBox(height: XSizes.sm),
              Row(
                children: [
                  Expanded(
                    child: XAsyncButton(
                      label: 'Add extra seats',
                      icon: Iconsax.add_square,
                      outlined: true,
                      onPressed: l.isTrial ? null : () async => unawaited(XLibraryControls.addExtraSeats(context, l)),
                    ),
                  ),
                  const SizedBox(width: XSizes.sm),
                  Expanded(
                    child: XAsyncButton(
                      label: 'Offline payment',
                      icon: Iconsax.receipt_2,
                      outlined: true,
                      onPressed: () async => unawaited(XLibraryControls.recordOfflinePayment(context, l)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: XSizes.sm),
              XAsyncButton(
                label: 'Plan and seats',
                icon: Iconsax.crown_1,
                outlined: true,
                onPressed: () async => unawaited(XLibraryControls.changePlan(context, l)),
              ),
              const SizedBox(height: XSizes.sm),
              XAsyncButton(
                label: 'Edit details and note',
                icon: Iconsax.edit,
                outlined: true,
                onPressed: () async => unawaited(XLibraryControls.edit(context, l)),
              ),
              const SizedBox(height: XSizes.sm),
              XAsyncButton(
                label: l.isSuspended ? 'Reactivate library' : 'Suspend library',
                icon: l.isSuspended ? Iconsax.unlock : Iconsax.lock,
                outlined: true,
                errorTitle: l.isSuspended ? 'Could not reactivate' : 'Could not suspend',
                onPressed: () async {
                  if (l.isSuspended) return XLibraryControls.reactivate(context, ref, l);
                  unawaited(XLibraryControls.suspend(context, l)); // the sheet has its own button
                },
              ),
              const SizedBox(height: XSizes.sm),
              XAsyncButton(
                label: 'Open library (read-only)',
                icon: Iconsax.eye,
                outlined: true,
                errorTitle: 'Could not open',
                onPressed: () async {
                  final library = await ref.read(libraryRepositoryProvider).fetchLibraryForSupport(l.id);
                  ref.read(supportLibraryProvider.notifier).open(library);
                  if (context.mounted) context.go(XRoutes.home);
                },
              ),
              const SizedBox(height: XSizes.sm),
              XAsyncButton(
                label: 'Download Report',
                icon: Iconsax.document_download,
                outlined: true,
                errorTitle: 'Could not download the report',
                onPressed: () => XReportSheet.show(context, libraryId: l.id, administration: true),
              ),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// History
              const XSectionHeading(title: 'Payment history', showActionButton: false),
              const SizedBox(height: XSizes.sm),
              XPaymentHistory(libraryId: l.id),
              const SizedBox(height: XSizes.spaceBtwSections),
              const XSectionHeading(title: 'Subscription History', showActionButton: false),
              const SizedBox(height: XSizes.sm),
              XSubscriptionHistory(libraryId: l.id),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// What admins did
              const XSectionHeading(title: 'Admin activity', showActionButton: false),
              const SizedBox(height: XSizes.sm),
              XAsyncView(
                value: ref.watch(adminAuditLogProvider(l.id)),
                onRetry: () => ref.invalidate(adminAuditLogProvider(l.id)),
                builder: (entries) => entries.isEmpty
                    ? Text('No admin actions yet.', style: textTheme.labelMedium)
                    : Column(
                        children: [
                          for (final e in entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: XSizes.sm),
                              child: XAuditTile(entry: e, showLibrary: false),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Permanent delete (data download offered first, then the name must be typed)
              XAsyncButton(
                key: const ValueKey('delete_library'),
                label: 'Delete library permanently',
                icon: Iconsax.trash,
                outlined: true,
                onPressed: () => XDeleteLibrary.start(context, l),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// -- Plan (or "Free Trial"), start and end date, and days left or how long ago it expired.
class XCurrentSubscription extends ConsumerWidget {
  const XCurrentSubscription({super.key, required this.library});

  final AdminLibraryModel library;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = library;
    final textTheme = Theme.of(context).textTheme;
    final history = ref.watch(subscriptionHistoryProvider(l.id)).value ?? const <SubscriptionHistoryModel>[];
    // Start of the current period: the newest history entry (trial, payment or extension).
    final start = history.isEmpty ? l.createdAt : history.first.startDate;
    final days = XHelperFunctions.toIndiaTime(l.accessUntil).difference(XHelperFunctions.nowInIndia()).inDays;
    final daysAgo = XHelperFunctions.nowInIndia().difference(XHelperFunctions.toIndiaTime(l.accessUntil)).inDays;

    return XRoundedContainer(
      backgroundColor: adminStatusColor(l).withValues(alpha: 0.12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(l.isTrial ? 'Free Trial' : (l.planName ?? 'No plan'), style: textTheme.headlineSmall),
              ),
              XStatusChip(label: l.statusLabel, color: adminStatusColor(l)),
            ],
          ),
          const SizedBox(height: XSizes.xs),
          Text('Start Date: ${istDate(start)}', style: textTheme.titleMedium),
          Text('End Date: ${istDate(l.accessUntil)}', style: textTheme.titleMedium),
          Text(
            l.hasTimeLeft
                ? '$days day${days == 1 ? '' : 's'} left'
                : 'Expired ${daysAgo < 1 ? 'today' : '$daysAgo day${daysAgo == 1 ? '' : 's'} ago'}',
            style: textTheme.bodyLarge!.copyWith(color: l.hasTimeLeft ? null : XColors.error),
          ),
          const SizedBox(height: XSizes.xs),
          Text(
            l.isTrial
                ? 'No seat limit (free trial) · ${l.seatCount} seats in use'
                : 'Included ${l.includedSeats ?? 0} + extra ${l.extraSeats} = limit ${l.seatLimit ?? '-'} · '
                      '${l.seatCount} seats in use',
            key: const ValueKey('admin_seats'),
            style: textTheme.titleSmall,
          ),
          Text('${l.memberCount} members', style: textTheme.labelMedium),
          if (l.scheduledPlan != null && l.scheduledAt != null)
            Padding(
              padding: const EdgeInsets.only(top: XSizes.xs),
              child: Text(
                'Scheduled: ${l.scheduledPlan} from ${istDate(l.scheduledAt!)}',
                key: const ValueKey('admin_scheduled'),
                style: textTheme.titleSmall!.copyWith(color: XColors.info),
              ),
            ),
        ],
      ),
    );
  }
}
