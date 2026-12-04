import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/exceptions/exception_handler.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../controllers/seat_controller.dart';
import '../../../models/seat_group.dart';
import '../../../models/seat_models.dart';

/// -- Total, free, occupied and under-maintenance seats for the shown shifts today.
class SeatCounts {
  const SeatCounts({required this.total, required this.free, required this.occupied, required this.maintenance});

  final int total, free, occupied, maintenance;

  /// [shown]: the chosen shift, or every shift that is on. Free = free in all of them; occupied = taken in any.
  factory SeatCounts.of(
    List<SeatModel> seats, {
    required List<ShiftModel> shown,
    required List<ShiftModel> allShifts,
    required List<SeatAssignment> assignments,
  }) {
    bool takenIn(SeatModel seat, ShiftModel shift) =>
        seatHolderToday(seatId: seat.id, shift: shift, allShifts: allShifts, assignments: assignments) != null;
    final open = seats.where((s) => !s.underMaintenance);
    return SeatCounts(
      total: seats.length,
      maintenance: seats.length - open.length,
      occupied: open.where((s) => shown.any((sh) => takenIn(s, sh))).length,
      free: open.where((s) => shown.isNotEmpty && shown.every((sh) => !takenIn(s, sh))).length,
    );
  }
}

/// -- The shifts shown on the Seats screens: the chosen one, or all that are on.
List<ShiftModel> shownShifts(List<ShiftModel> shifts, String? filterId) {
  final filter = shifts.where((s) => s.id == filterId).firstOrNull;
  return filter == null ? shifts : [filter];
}

/// -- "All shifts" plus one chip per shift that is on, each with its timings. The choice is shared by the group
/// cards and a group's seats.
class XSeatShiftChips extends ConsumerWidget {
  const XSeatShiftChips({super.key, required this.shifts});

  final List<ShiftModel> shifts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (shifts.isEmpty) {
      return Text(
        'Turn on your shifts in Settings > Shifts to see availability.',
        style: Theme.of(context).textTheme.labelMedium,
      );
    }
    final selected = ref.watch(seatShiftFilterProvider);
    final chosen = shifts.any((s) => s.id == selected) ? selected : null;
    final filter = ref.read(seatShiftFilterProvider.notifier);
    final small = Theme.of(context).textTheme.labelSmall;
    return Wrap(
      spacing: XSizes.sm,
      runSpacing: XSizes.sm,
      children: [
        ChoiceChip(label: const Text('All shifts'), selected: chosen == null, onSelected: (_) => filter.select(null)),
        for (final shift in shifts)
          ChoiceChip(
            key: ValueKey('shift_chip_${shift.id}'),
            selected: chosen == shift.id,
            onSelected: (_) => filter.select(shift.id),
            label: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(shift.name),
                Text(shift.timeLabel, style: small),
              ],
            ),
          ),
      ],
    );
  }
}

/// -- Total / Free / Occupied / Maintenance tiles.
class XSeatStats extends StatelessWidget {
  const XSeatStats({super.key, required this.counts, required this.allShifts});

  final SeatCounts counts;

  /// "Free in all" when every shift is shown.
  final bool allShifts;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Stat(label: 'Total', value: counts.total, color: XColors.primary),
        _Stat(label: allShifts ? 'Free in all' : 'Free', value: counts.free, color: XColors.success),
        _Stat(label: 'Occupied', value: counts.occupied, color: XColors.darkGrey),
        _Stat(label: 'Maintenance', value: counts.maintenance, color: XColors.warning),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.color});

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: XRoundedContainer(
          padding: const EdgeInsets.symmetric(vertical: XSizes.sm, horizontal: XSizes.xs),
          backgroundColor: color.withValues(alpha: 0.12),
          child: Column(
            children: [
              Text('$value', style: Theme.of(context).textTheme.headlineSmall!.apply(color: color)),
              FittedBox(child: Text(label, style: Theme.of(context).textTheme.labelMedium)),
            ],
          ),
        ),
      ),
    );
  }
}

/// -- One seat group on the Seats screen: name, its numbers, and the counts for the chosen shift.
class XSeatGroupCard extends StatelessWidget {
  const XSeatGroupCard({
    super.key,
    required this.group,
    required this.counts,
    required this.onTap,
    this.onRename,
    this.onDelete,
  });

  final SeatGroup group;
  final SeatCounts counts;
  final VoidCallback onTap;

  /// Null hides the menu (staff without seat rights).
  final VoidCallback? onRename, onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('seat_group_${group.name}'),
        borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
        onTap: onTap,
        child: XRoundedContainer(
          showBorder: true,
          borderColor: dark ? XColors.darkerGrey : XColors.grey,
          backgroundColor: dark ? XColors.dark : XColors.white,
          padding: const EdgeInsets.all(XSizes.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              /// Name and menu
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(XSizes.sm),
                    decoration: BoxDecoration(
                      color: XColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(XSizes.borderRadiusMd),
                    ),
                    child: const Icon(Iconsax.element_3, color: XColors.primary, size: XSizes.iconMd),
                  ),
                  const SizedBox(width: XSizes.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(group.name, style: textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          'Seats ${group.rangesLabel}',
                          style: textTheme.labelMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (onRename != null || onDelete != null)
                    PopupMenuButton<String>(
                      key: ValueKey('seat_group_menu_${group.name}'),
                      tooltip: 'More',
                      icon: const Icon(Iconsax.more),
                      onSelected: (value) => value == 'rename' ? onRename?.call() : onDelete?.call(),
                      itemBuilder: (context) => [
                        if (onRename != null)
                          const PopupMenuItem(
                            value: 'rename',
                            child: ListTile(leading: Icon(Iconsax.edit), title: Text('Rename')),
                          ),
                        if (onDelete != null)
                          const PopupMenuItem(
                            value: 'delete',
                            child: ListTile(
                              leading: Icon(Iconsax.trash, color: XColors.error),
                              title: Text('Delete group', style: TextStyle(color: XColors.error)),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: XSizes.spaceBtwItems),

              /// Counts
              Wrap(
                spacing: XSizes.sm,
                runSpacing: XSizes.xs,
                children: [
                  _Count(label: 'Total', value: counts.total, color: XColors.primary),
                  _Count(label: 'Free', value: counts.free, color: XColors.success),
                  _Count(label: 'Occupied', value: counts.occupied, color: XColors.darkGrey),
                  if (counts.maintenance > 0)
                    _Count(label: 'Maintenance', value: counts.maintenance, color: XColors.warning),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value, required this.color});

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: XSizes.sm, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text('$value $label', style: Theme.of(context).textTheme.labelMedium!.apply(color: color)),
    );
  }
}

/// -- Rename and delete a seat group.
class XSeatGroupActions {
  XSeatGroupActions._();

  /// Returns the new name, or null when cancelled.
  static Future<String?> rename(BuildContext context, SeatGroup group, List<SeatModel> seats) {
    return showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(group: group, seats: seats),
    );
  }

  /// Students on the group's seats (they are unassigned when it is deleted).
  static int studentsOn(SeatGroup group, List<SeatAssignment> assignments) {
    final ids = {for (final s in group.seats) s.id};
    return {
      for (final a in assignments)
        if (a.seatId != null && ids.contains(a.seatId)) a.memberId,
    }.length;
  }

  /// Asks first, then moves the group's seats to the Bin. Returns true when deleted.
  static Future<bool> delete(BuildContext context, WidgetRef ref, SeatGroup group) async {
    final students = studentsOn(group, ref.read(assignmentsProvider).value ?? const []);
    final seats = group.seats.length;
    final ok = await XDialogs.confirm(
      context,
      title: 'Delete ${group.name}?',
      message:
          '${group.name} has $seats seat${seats == 1 ? '' : 's'}'
          '${students == 0 ? '' : ' and $students assigned student${students == 1 ? '' : 's'}'}. '
          '${students == 0 ? '' : 'The students will be unassigned (they stay members). '}'
          'The seats go to the Bin, where you can restore them for a month.',
      confirmLabel: 'Delete group',
    );
    if (!ok) return false;
    try {
      final result = await ref.read(seatControllerProvider).deleteSeatGroup(group.name);
      XLoaders.successSnackBar(
        title: '${group.name} deleted',
        message:
            '${result.seats} seat${result.seats == 1 ? '' : 's'} moved to the Bin'
            '${result.unassigned == 0 ? '' : ', ${result.unassigned} student seat${result.unassigned == 1 ? '' : 's'} unassigned'}.',
      );
      return true;
    } catch (e) {
      XLoaders.errorSnackBar(title: 'Could not delete', message: XExceptionHandler.message(e));
      return false;
    }
  }
}

class _RenameDialog extends ConsumerStatefulWidget {
  const _RenameDialog({required this.group, required this.seats});

  final SeatGroup group;
  final List<SeatModel> seats;

  @override
  ConsumerState<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends ConsumerState<_RenameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.group.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    final error = XSeatGroups.prefixError(value);
    if (error != null) return error;
    final v = value!.trim();
    final other = XSeatGroups.find(widget.seats, v);
    if (other != null && other.name.toLowerCase() != widget.group.name.toLowerCase()) {
      return '${other.name} already exists. Choose another name.';
    }
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final navigator = Navigator.of(context);
    final v = _name.text.trim();
    final newName = v.length == 1 ? v.toUpperCase() : v;
    if (newName == widget.group.name) {
      navigator.pop();
      return;
    }
    await ref.read(seatControllerProvider).renameSeatGroup(widget.group.name, newName);
    XLoaders.successSnackBar(title: '${widget.group.name} renamed to $newName');
    if (navigator.mounted) navigator.pop(newName);
  }

  @override
  Widget build(BuildContext context) {
    final sample = XSeatGroups.label(_name.text.trim().isEmpty ? widget.group.name : _name.text.trim(), 1);
    return AlertDialog(
      title: Text('Rename ${widget.group.name}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const ValueKey('rename_group'),
              controller: _name,
              autofocus: true,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
                LengthLimitingTextInputFormatter(5),
              ],
              onChanged: (_) => setState(() {}),
              validator: _validate,
              decoration: InputDecoration(labelText: 'Group name', helperText: 'Seats become $sample, ...'),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            XAsyncButton(label: 'Rename', onPressed: _save),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}
