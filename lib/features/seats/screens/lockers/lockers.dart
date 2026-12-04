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
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/seat_controller.dart';
import '../../models/seat_models.dart';

/// -- Lockers are free. They are given to members in Add / Edit Member. Tap a locker to see who has it.
class LockersScreen extends ConsumerWidget {
  const LockersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final lockers = ref.watch(lockersProvider);
    final holders = ref.watch(lockerHoldersProvider).value ?? const <String, LockerHolder>{};
    final canEdit = library.canManage;

    return Scaffold(
      appBar: const XAppBar(title: Text('Lockers'), showBackArrow: true),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: () => _add(context, ref),
              icon: const Icon(Iconsax.add),
              label: const Text('Add locker'),
            )
          : null,
      body: XAsyncView<List<LockerModel>>(
        value: lockers,
        onRetry: () => ref.invalidate(lockersProvider),
        builder: (list) {
          if (list.isEmpty) {
            return const XEmptyState(
              icon: Iconsax.lock_1,
              title: 'No lockers yet',
              subTitle: 'Lockers are free for members.',
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.defaultSpace, XSizes.defaultSpace, 96),
            children: [
              Text('${holders.length} of ${list.length} in use', style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: XSizes.spaceBtwItems),
              for (final locker in list) ...[
                InkWell(
                  key: ValueKey('locker_${locker.id}'),
                  borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                  onTap: () => XDialogs.sheet(
                    context,
                    title: 'Locker ${locker.label}',
                    child: XLockerDetails(holder: holders[locker.id]),
                  ),
                  child: XRoundedContainer(
                    child: Row(
                      children: [
                        Icon(Iconsax.lock_1, color: holders.containsKey(locker.id) ? XColors.members : XColors.success),
                        const SizedBox(width: XSizes.md),
                        Expanded(
                          child: Text(
                            'Locker ${locker.label}',
                            style: Theme.of(context).textTheme.titleLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        // The member's name sits at the right end (long names end in "…").
                        if (holders.containsKey(locker.id))
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 140),
                            child: XStatusChip(label: holders[locker.id]!.name, color: XColors.members),
                          )
                        else
                          const XStatusChip(label: 'Free', color: XColors.success),
                        if (canEdit)
                          IconButton(
                            onPressed: () async {
                              final ok = await XDialogs.confirm(
                                context,
                                title: 'Delete locker ${locker.label}?',
                                message: holders.containsKey(locker.id)
                                    ? '${holders[locker.id]!.name} will no longer have a locker.'
                                    : 'This locker will be removed.',
                              );
                              if (ok) {
                                await xRun(
                                  () => ref.read(seatControllerProvider).deleteLocker(locker.id),
                                  errorTitle: 'Could not delete',
                                  success: 'Locker deleted',
                                );
                              }
                            },
                            icon: const Icon(Iconsax.trash, color: XColors.error),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: XSizes.sm),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) {
    final label = TextEditingController();
    final formKey = GlobalKey<FormState>();
    return XDialogs.sheet(
      context,
      title: 'Add locker',
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: label,
              autofocus: true,
              validator: (v) => XValidator.validateEmptyText('Locker number', v),
              decoration: const InputDecoration(prefixIcon: Icon(Iconsax.lock_1), labelText: 'Locker number / name'),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),
            Builder(
              builder: (sheetContext) => XAsyncButton(
                label: 'Add locker',
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  await ref.read(seatControllerProvider).addLocker(label.text);
                  XLoaders.successSnackBar(title: 'Locker added');
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// -- Who has the locker: name, mobile, since when, and a link to the member. "Free" when nobody has it.
class XLockerDetails extends StatelessWidget {
  const XLockerDetails({super.key, required this.holder});

  final LockerHolder? holder;

  @override
  Widget build(BuildContext context) {
    final h = holder;
    if (h == null) {
      return const Padding(
        padding: EdgeInsets.only(bottom: XSizes.spaceBtwItems),
        child: Row(
          children: [
            XStatusChip(label: 'Free', color: XColors.success),
            SizedBox(width: XSizes.sm),
            Expanded(child: Text('Nobody has this locker. Give it to a member in Edit member.')),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        XInfoRow(label: 'Member', value: h.name, icon: Iconsax.user),
        XInfoRow(label: 'Mobile', value: XHelperFunctions.formatPhone(h.mobile), icon: Iconsax.mobile),
        XInfoRow(
          label: 'Assigned',
          value: h.assignedAt == null
              ? 'Not recorded'
              : XHelperFunctions.getFormattedDate(XHelperFunctions.toIndiaTime(h.assignedAt!)),
          icon: Iconsax.calendar_1,
        ),
        const SizedBox(height: XSizes.spaceBtwItems),
        XAsyncButton(
          label: 'Open member',
          icon: Iconsax.arrow_right_3,
          onPressed: () async {
            final router = GoRouter.of(context);
            Navigator.of(context).pop();
            router.push(XRoutes.member(h.memberId));
          },
        ),
      ],
    );
  }
}
