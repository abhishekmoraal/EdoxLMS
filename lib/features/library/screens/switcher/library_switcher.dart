import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/form/form_fields.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../controllers/library_controller.dart';

/// -- Bottom sheet listing the user's libraries, plus "Add New Library".
class XLibrarySwitcher {
  XLibrarySwitcher._();

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(context: context, useSafeArea: true, builder: (_) => const _SwitcherSheet());
  }
}

class _SwitcherSheet extends ConsumerWidget {
  const _SwitcherSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraries = ref.watch(myLibrariesProvider).value ?? const [];
    final current = ref.watch(currentLibraryProvider);

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: XSizes.defaultSpace),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: XSizes.defaultSpace),
          child: Text('Your libraries', style: Theme.of(context).textTheme.headlineSmall),
        ),
        const SizedBox(height: XSizes.sm),
        for (final library in libraries)
          ListTile(
            leading: Icon(
              library.id == current?.id ? Iconsax.tick_circle5 : Iconsax.book_1,
              color: library.id == current?.id ? XColors.primary : null,
            ),
            title: Text(library.name),
            subtitle: Text(library.isOwner ? 'Owner' : 'Staff'),
            trailing: library.isActive
                ? null
                : XStatusChip(
                    label: library.isSuspended ? 'Suspended' : 'Expired',
                    color: library.isSuspended ? XColors.warning : XColors.error,
                  ),
            onTap: () {
              ref.read(libraryControllerProvider).switchLibrary(library.id);
              Navigator.pop(context);
            },
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Iconsax.add_circle, color: XColors.primary),
          title: const Text('Add New Library'),
          subtitle: const Text('Starts with a 1-month free trial'),
          onTap: () {
            Navigator.pop(context);
            context.push('${XRoutes.onboarding}?add=1');
          },
        ),
      ],
    );
  }
}
