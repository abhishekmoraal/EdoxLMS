import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../data/repositories/library/library_repository.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/export_helper.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../personalization/screens/settings/widgets/export_data.dart';
import '../../../subscription/models/plan_models.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_models.dart';
import 'libraries.dart';

/// -- One library: owner contact, plan and status, payments; extend manually, open read-only, export.
class AdminLibraryDetailScreen extends ConsumerWidget {
  const AdminLibraryDetailScreen({super.key, required this.libraryId});

  final String libraryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraries = ref.watch(adminLibrariesProvider);
    final textTheme = Theme.of(context).textTheme;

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
        return Scaffold(
          appBar: XAppBar(title: Text(l.name), showBackArrow: true),
          body: ListView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            children: [
              /// Status
              XRoundedContainer(
                backgroundColor: adminStatusColor(l).withValues(alpha: 0.12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.planName ?? (l.isTrial ? 'Free trial' : 'No plan'),
                            style: textTheme.headlineSmall,
                          ),
                        ),
                        XStatusChip(label: l.statusLabel, color: adminStatusColor(l)),
                      ],
                    ),
                    Text(
                      'Access until ${XHelperFunctions.formatDateTime(l.accessUntil)}',
                      style: textTheme.titleMedium,
                    ),
                    Text(
                      '${l.seatCount} seats${l.seatLimit == null ? '' : ' of ${l.seatLimit}'} · ${l.memberCount} members',
                      style: textTheme.labelMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Owner
              XInfoRow(label: 'Owner', value: l.ownerName, icon: Iconsax.user),
              XInfoRow(
                label: 'Mobile',
                value: l.ownerPhone == null ? null : XHelperFunctions.formatPhone(l.ownerPhone!),
                icon: Iconsax.mobile,
              ),
              XInfoRow(label: 'Address', value: l.address, icon: Iconsax.location),
              XInfoRow(label: 'Location', value: l.location, icon: Iconsax.map),
              XInfoRow(label: 'Created', value: XHelperFunctions.formatDateTime(l.createdAt), icon: Iconsax.calendar_1),
              if (l.ownerPhone != null)
                Row(
                  children: [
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
                ),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Actions
              XAsyncButton(
                label: 'Extend access without payment',
                icon: Iconsax.calendar_add,
                onPressed: () => _extend(context, ref, l),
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
                label: 'Export library data (CSV)',
                icon: Iconsax.document_download,
                outlined: true,
                errorTitle: 'Could not export',
                onPressed: () async {
                  final data = await ref.read(libraryRepositoryProvider).fetchExportData(l.id);
                  final csv = XExportData.buildLibraryCsv(l.name, data);
                  await XExportHelper.shareCsv('${l.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')}.csv', csv);
                },
              ),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Payments
              const XSectionHeading(title: 'Subscription payments', showActionButton: false),
              XAsyncView<List<PlatformPaymentModel>>(
                value: ref.watch(adminLibraryPaymentsProvider(l.id)),
                builder: (payments) => Column(
                  children: [
                    if (payments.isEmpty)
                      const Padding(padding: EdgeInsets.all(XSizes.sm), child: Text('No payments.')),
                    for (final p in payments)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          p.status == 'paid' ? Iconsax.tick_circle : Iconsax.clock,
                          color: p.status == 'paid' ? XColors.success : XColors.darkGrey,
                        ),
                        title: Text(
                          p.source == 'manual'
                              ? 'Manual extension · ${durationLabel(p.months)}'
                              : '${p.planName ?? 'Plan'} · ${durationLabel(p.months)} · ${XHelperFunctions.formatRupees(p.amount)}',
                        ),
                        subtitle: Text(
                          '${p.status} · ${XHelperFunctions.formatDateTime(p.createdAt)}${p.note == null ? '' : ' · ${p.note}'}',
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _extend(BuildContext context, WidgetRef ref, AdminLibraryModel l) async {
    var months = 1;
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text('Extend ${l.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: months,
                decoration: const InputDecoration(labelText: 'Extend by'),
                items: [
                  for (final m in [1, 2, 3, 6, 12])
                    DropdownMenuItem(value: m, child: Text('$m month${m == 1 ? '' : 's'}')),
                ],
                onChanged: (v) => setState(() => months = v ?? 1),
              ),
              const SizedBox(height: XSizes.spaceBtwInputFields),
              TextField(
                controller: note,
                decoration: const InputDecoration(labelText: 'Note (reason)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Extend')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (!context.mounted) return;
    final confirmed = await XDialogs.confirm(
      context,
      title: 'Extend without payment?',
      message: '${l.name} gets $months more month${months == 1 ? '' : 's'} of access.',
      confirmLabel: 'Extend',
      destructive: false,
    );
    if (!confirmed) return;
    final until = await ref.read(administrationRepositoryProvider).extendLibrary(l.id, months, note.text);
    ref.invalidate(adminLibrariesProvider);
    ref.invalidate(adminLibraryPaymentsProvider(l.id));
    ref.invalidate(adminDashboardProvider);
    XLoaders.successSnackBar(title: 'Extended', message: 'Access until ${XHelperFunctions.formatDateTime(until)}');
  }
}
