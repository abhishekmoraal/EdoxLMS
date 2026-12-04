import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_control_models.dart';
import '../../models/admin_models.dart';
import '../libraries/widgets/library_controls.dart';

/// -- In-app message to the owners of a group of libraries (all, on trial, trials ending in 7 days, expired ...).
class AdminMessageOwnersScreen extends ConsumerStatefulWidget {
  const AdminMessageOwnersScreen({super.key, this.group = LibraryGroup.all});

  final LibraryGroup group;

  @override
  ConsumerState<AdminMessageOwnersScreen> createState() => _AdminMessageOwnersScreenState();
}

class _AdminMessageOwnersScreenState extends ConsumerState<AdminMessageOwnersScreen> {
  late LibraryGroup _group = widget.group;

  @override
  Widget build(BuildContext context) {
    final libraries = ref.watch(adminLibrariesProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Message owners'), showBackArrow: true),
      body: XAsyncView<List<AdminLibraryModel>>(
        value: libraries,
        onRetry: () => ref.invalidate(adminLibrariesProvider),
        builder: (all) {
          final chosen = _group.filter(all);
          final owners = chosen.map((l) => l.ownerPhone ?? l.id).toSet().length;
          return ListView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            children: [
              /// Group
              Text('Send to', style: textTheme.titleMedium),
              const SizedBox(height: XSizes.sm),
              Wrap(
                spacing: XSizes.sm,
                runSpacing: XSizes.sm,
                children: [
                  for (final group in LibraryGroup.values)
                    ChoiceChip(
                      label: Text('${group.label} (${group.filter(all).length})'),
                      selected: _group == group,
                      onSelected: (_) => setState(() => _group = group),
                    ),
                ],
              ),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Who gets it
              InkWell(
                onTap: chosen.isEmpty ? null : () => _showList(context, chosen),
                borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                child: XRoundedContainer(
                  backgroundColor: (chosen.isEmpty ? XColors.warning : XColors.primary).withValues(alpha: 0.10),
                  child: Row(
                    children: [
                      Icon(Iconsax.people, color: chosen.isEmpty ? XColors.warning : XColors.primary),
                      const SizedBox(width: XSizes.md),
                      Expanded(
                        child: Text(
                          chosen.isEmpty
                              ? 'No library in this group.'
                              : '${chosen.length} librar${chosen.length == 1 ? 'y' : 'ies'} · '
                                    '$owners owner${owners == 1 ? '' : 's'}',
                          style: textTheme.titleSmall,
                        ),
                      ),
                      if (chosen.isNotEmpty) Text('See list', style: textTheme.labelMedium),
                      if (chosen.isNotEmpty) const Icon(Iconsax.arrow_right_3, size: 14, color: XColors.darkGrey),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Message
              XOwnerMessageForm(
                libraryIds: [for (final l in chosen) l.id],
                sendLabel: chosen.isEmpty
                    ? 'Send'
                    : 'Send to ${chosen.length} librar${chosen.length == 1 ? 'y' : 'ies'}',
                onSent: () {
                  if (context.mounted && context.canPop()) context.pop();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showList(BuildContext context, List<AdminLibraryModel> libraries) {
    return XDialogs.sheet(
      context,
      title: '${_group.label} (${libraries.length})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final l in libraries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Iconsax.building_4),
              title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${l.ownerName ?? 'Owner'} · ${l.statusLabel}'),
            ),
        ],
      ),
    );
  }
}
