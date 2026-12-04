import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/file_saver/file_saver.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_control_models.dart';

/// -- Administration > Backup: download a full backup now (every table as JSON plus all stored files, in a zip),
/// connect Google Drive once for the nightly backup (3:00 AM), and the history of every backup.
class AdminBackupScreen extends ConsumerWidget {
  const AdminBackupScreen({super.key});

  /// Opens the browser to connect Google Drive.
  static Future<void> Function(String url) openUrl = XLauncher.openUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canChange = ref.watch(myRolesProvider).value?.permissions.settings ?? false;
    final status = ref.watch(backupStatusProvider);
    final history = ref.watch(backupHistoryProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Backup'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(backupStatusProvider);
          return ref.refresh(backupHistoryProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          children: [
            if (!canChange) ...[
              Text('Only admins with the Settings permission can back up the app.', style: textTheme.labelMedium),
              const SizedBox(height: XSizes.spaceBtwItems),
            ],

            /// Manual backup
            XRoundedContainer(
              showBorder: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Download a backup now', style: textTheme.titleLarge),
                  const SizedBox(height: XSizes.xs),
                  Text(
                    'A zip with every table (members, payments, attendance, settings ...) and all stored files. Keep '
                    'it somewhere safe; it holds personal data.',
                    style: textTheme.labelMedium,
                  ),
                  const SizedBox(height: XSizes.spaceBtwItems),
                  XAsyncButton(
                    key: const ValueKey('download_backup'),
                    label: 'Download backup',
                    icon: Iconsax.document_download,
                    errorTitle: 'Backup failed',
                    onPressed: canChange ? () => _download(ref) : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),

            /// Google Drive
            XAsyncView<BackupStatus>(
              value: status,
              onRetry: () => ref.invalidate(backupStatusProvider),
              builder: (s) => XRoundedContainer(
                showBorder: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('Nightly backup to Google Drive', style: textTheme.titleLarge)),
                        XStatusChip(
                          label: s.driveConnected ? 'Connected' : 'Not connected',
                          color: s.driveConnected ? XColors.success : XColors.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: XSizes.xs),
                    Text(
                      s.driveConnected
                          ? 'Every night at 3:00 AM a backup is saved to ${s.driveEmail ?? 'Google Drive'} in the '
                                'folder "EDOX Library backups".'
                          : 'Connect a Google account once. A backup is then saved to its Drive every night at 3:00 AM.',
                      style: textTheme.labelMedium,
                    ),
                    const SizedBox(height: XSizes.spaceBtwItems),
                    if (!s.driveConnected)
                      XAsyncButton(
                        key: const ValueKey('connect_drive'),
                        label: 'Connect Google Drive',
                        icon: Iconsax.cloud_add,
                        errorTitle: 'Could not connect',
                        onPressed: canChange ? () => _connect(ref) : null,
                      )
                    else
                      XAsyncButton(
                        label: 'Disconnect',
                        icon: Iconsax.cloud_remove,
                        outlined: true,
                        errorTitle: 'Could not disconnect',
                        onPressed: canChange ? () => _disconnect(context, ref) : null,
                      ),
                    if (!s.driveConnected) ...[
                      const SizedBox(height: XSizes.sm),
                      Text(
                        'After allowing access in the browser, come back here and pull down to refresh.',
                        style: textTheme.labelSmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            /// History
            const XSectionHeading(title: 'History', showActionButton: false),
            const SizedBox(height: XSizes.sm),
            XAsyncView<List<BackupEntry>>(
              value: history,
              onRetry: () => ref.invalidate(backupHistoryProvider),
              builder: (list) => list.isEmpty
                  ? Text('No backups yet.', style: textTheme.labelMedium)
                  : Column(children: [for (final b in list) _BackupRow(entry: b)]),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _download(WidgetRef ref) async {
    final bytes = await ref.read(administrationRepositoryProvider).downloadBackup();
    final name = 'edox-backup-${XHelperFunctions.formatInIndia(DateTime.now(), 'yyyy-MM-dd-HHmm')}.zip';
    final saved = await XFileSaver.save(bytes, name, mimeType: 'application/zip');
    ref.invalidate(backupHistoryProvider);
    XLoaders.successSnackBar(
      title: 'Backup downloaded',
      message: '${saved.name} · ${BackupEntry.formatSize(bytes.length)}',
    );
  }

  Future<void> _connect(WidgetRef ref) async {
    final url = await ref.read(administrationRepositoryProvider).driveConnectUrl();
    await openUrl(url);
  }

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final ok = await XDialogs.confirm(
      context,
      title: 'Disconnect Google Drive?',
      message: 'Nightly backups stop until Drive is connected again. Backups already in Drive stay there.',
      confirmLabel: 'Disconnect',
    );
    if (!ok) return;
    await ref.read(administrationRepositoryProvider).disconnectDrive();
    ref.invalidate(backupStatusProvider);
    XLoaders.successSnackBar(title: 'Google Drive disconnected');
  }
}

class _BackupRow extends StatelessWidget {
  const _BackupRow({required this.entry});

  final BackupEntry entry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = switch (entry.status) {
      'done' => XColors.success,
      'failed' => XColors.error,
      'skipped' => XColors.warning,
      _ => XColors.info,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: XSizes.sm),
      child: XRoundedContainer(
        showBorder: true,
        padding: const EdgeInsets.symmetric(horizontal: XSizes.md, vertical: XSizes.sm),
        child: Row(
          children: [
            Icon(entry.isNightly ? Iconsax.cloud : Iconsax.document_download, color: color),
            const SizedBox(width: XSizes.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(XHelperFunctions.formatDateTime(entry.createdAt), style: textTheme.titleSmall),
                  Text(
                    [
                      entry.isNightly ? 'Nightly (Google Drive)' : 'Manual download',
                      if (entry.sizeBytes != null) BackupEntry.formatSize(entry.sizeBytes),
                      if (entry.error != null) entry.error!,
                    ].join(' · '),
                    style: textTheme.labelMedium,
                  ),
                ],
              ),
            ),
            XStatusChip(label: entry.statusLabel, color: color),
          ],
        ),
      ),
    );
  }
}
