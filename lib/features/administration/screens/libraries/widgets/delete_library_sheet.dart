import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../data/repositories/administration/administration_repository.dart';
import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../reports/screens/widgets/report_sheet.dart';
import '../../../controllers/administration_controller.dart';
import '../../../models/admin_models.dart';

/// -- Permanently delete a library (Administration, "Libraries" permission): first offer to download its data, then
/// the exact library name must be typed. Everything in the library is deleted; the database checks the name too.
class XDeleteLibrary {
  XDeleteLibrary._();

  static Future<void> start(BuildContext context, AdminLibraryModel library) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${library.name} permanently?'),
        content: const Text(
          'All members, seats, shifts, payments, invoices, attendance, lockers, staff and expenses of this library '
          'will be deleted. This cannot be undone.\n\nDownload the library data first?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, 'download'), child: const Text('Download data')),
          TextButton(
            onPressed: () => Navigator.pop(context, 'continue'),
            style: TextButton.styleFrom(foregroundColor: XColors.error),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (!context.mounted || choice == null) return;
    if (choice == 'download') {
      await XReportSheet.show(context, libraryId: library.id, administration: true);
      return;
    }
    await XDialogs.sheet(
      context,
      title: 'Delete permanently',
      child: _ConfirmDelete(library: library),
    );
  }
}

class _ConfirmDelete extends ConsumerStatefulWidget {
  const _ConfirmDelete({required this.library});

  final AdminLibraryModel library;

  @override
  ConsumerState<_ConfirmDelete> createState() => _ConfirmDeleteState();
}

class _ConfirmDeleteState extends ConsumerState<_ConfirmDelete> {
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _matches => _name.text.trim() == widget.library.name;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        XRoundedContainer(
          backgroundColor: XColors.error.withValues(alpha: 0.10),
          child: Row(
            children: [
              const Icon(Iconsax.warning_2, color: XColors.error),
              const SizedBox(width: XSizes.sm),
              Expanded(
                child: Text(
                  '${widget.library.memberCount} members, ${widget.library.seatCount} seats and all payments will be '
                  'deleted. This cannot be undone.',
                  style: textTheme.titleSmall,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),
        Text('Type the library name to confirm: ${widget.library.name}', style: textTheme.bodyMedium),
        const SizedBox(height: XSizes.sm),
        TextField(
          key: const ValueKey('delete_library_name'),
          controller: _name,
          decoration: const InputDecoration(prefixIcon: Icon(Iconsax.building_4), labelText: 'Library name'),
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
        XAsyncButton(
          key: const ValueKey('delete_library_confirm'),
          label: 'Delete permanently',
          icon: Iconsax.trash,
          errorTitle: 'Could not delete',
          onPressed: _matches ? _delete : null,
        ),
      ],
    );
  }

  Future<void> _delete() async {
    final router = GoRouter.of(context);
    final navigator = Navigator.of(context);
    final counts = await ref.read(administrationRepositoryProvider).deleteLibrary(widget.library.id, _name.text);
    ref.invalidate(adminLibrariesProvider);
    ref.invalidate(adminDashboardProvider);
    ref.invalidate(adminAuditLogProvider);
    if (navigator.mounted) navigator.pop();
    router.go(XRoutes.adminLibraries);
    XLoaders.successSnackBar(
      title: '${widget.library.name} deleted',
      message: '${counts['members'] ?? 0} members and ${counts['payments'] ?? 0} payments were removed.',
    );
  }
}
