import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/exceptions/exception_handler.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/seat_controller.dart';
import '../../models/seat_models.dart';
import 'widgets/seat_card.dart';

/// -- Seat stats, a shift filter, and the seat grid by rows with each seat's status in every shift today.
class SeatsScreen extends ConsumerStatefulWidget {
  const SeatsScreen({super.key});

  @override
  ConsumerState<SeatsScreen> createState() => _SeatsScreenState();
}

class _SeatsScreenState extends ConsumerState<SeatsScreen> {
  /// Show seats free in this shift only (null = all shifts).
  String? _filterShiftId;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final seats = ref.watch(seatsProvider);
    final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
    final allShifts = ref.watch(allShiftsProvider).value ?? const <ShiftModel>[];
    final assignments = ref.watch(assignmentsProvider).value ?? const <SeatAssignment>[];
    final canEdit = library.isOwner && !library.isReadOnly;
    final filter = shifts.where((s) => s.id == _filterShiftId).firstOrNull;
    final shown = filter == null ? shifts : [filter];

    return Scaffold(
      appBar: XAppBar(
        title: const Text('Seats'),
        showBackArrow: true,
        actions: [
          if (canEdit)
            IconButton(tooltip: 'Add seats', onPressed: () => _addSeats(context), icon: const Icon(Iconsax.add_square)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(assignmentsProvider);
          ref.invalidate(allShiftsProvider);
          return ref.refresh(seatsProvider.future);
        },
        child: XAsyncView<List<SeatModel>>(
          value: seats,
          onRetry: () => ref.invalidate(seatsProvider),
          builder: (list) {
            bool takenIn(SeatModel seat, ShiftModel shift) =>
                seatHolderToday(seatId: seat.id, shift: shift, allShifts: allShifts, assignments: assignments) != null;
            final maintenance = list.where((s) => s.underMaintenance).length;
            final occupied = list.where((s) => !s.underMaintenance && shown.any((sh) => takenIn(s, sh))).length;
            final free = list
                .where((s) => !s.underMaintenance && shown.isNotEmpty && shown.every((sh) => !takenIn(s, sh)))
                .length;
            final rows = <String, List<SeatModel>>{};
            for (final seat in list) {
              rows.putIfAbsent(seat.series, () => []).add(seat);
            }

            return ListView(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              children: [
                /// Shift filter
                if (shifts.isNotEmpty) ...[
                  Wrap(
                    spacing: XSizes.sm,
                    runSpacing: XSizes.sm,
                    children: [
                      ChoiceChip(
                        label: const Text('All shifts'),
                        selected: filter == null,
                        onSelected: (_) => setState(() => _filterShiftId = null),
                      ),
                      for (final shift in shifts)
                        ChoiceChip(
                          label: Text(shift.name),
                          selected: filter?.id == shift.id,
                          onSelected: (_) => setState(() => _filterShiftId = shift.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: XSizes.spaceBtwItems),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(bottom: XSizes.spaceBtwItems),
                    child: Text(
                      'Turn on your shifts in Settings > Shifts to see availability.',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),

                /// Stats
                Row(
                  children: [
                    _Stat(label: 'Total', value: list.length, color: XColors.primary),
                    _Stat(label: filter == null ? 'Free in all' : 'Free', value: free, color: XColors.success),
                    _Stat(label: 'Occupied', value: occupied, color: XColors.darkGrey),
                    _Stat(label: 'Maintenance', value: maintenance, color: XColors.warning),
                  ],
                ),
                if (library.seatLimit != null) ...[
                  const SizedBox(height: XSizes.sm),
                  Text(
                    '${list.length} of ${library.seatLimit} seats in your plan',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
                const SizedBox(height: XSizes.spaceBtwItems),

                /// Legend
                Wrap(
                  spacing: XSizes.md,
                  runSpacing: XSizes.xs,
                  children: const [
                    _Legend(color: XColors.success, label: 'Free'),
                    _Legend(color: XColors.darkGrey, label: 'Occupied (tap a seat for the name)'),
                    _Legend(color: XColors.warning, label: 'Maintenance'),
                  ],
                ),
                const SizedBox(height: XSizes.spaceBtwItems),

                if (list.isEmpty)
                  XEmptyState(
                    icon: Iconsax.element_3,
                    title: 'No seats yet',
                    subTitle: canEdit ? 'Add seats by row, e.g. A 1 to 10.' : null,
                    action: canEdit
                        ? SizedBox(
                            width: 220,
                            child: ElevatedButton(onPressed: () => _addSeats(context), child: const Text('Add seats')),
                          )
                        : null,
                  ),

                /// Rows
                for (final entry in rows.entries) ...[
                  Text('Row ${entry.key}', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: XSizes.sm),
                  Wrap(
                    spacing: XSizes.sm,
                    runSpacing: XSizes.sm,
                    children: [
                      for (var i = 0; i < entry.value.length; i++)
                        XSeatCard(
                          index: i,
                          seat: entry.value[i],
                          shifts: shown,
                          takenIn: (shift) => takenIn(entry.value[i], shift),
                          onTap: () => XDialogs.sheet(
                            context,
                            title: 'Seat ${entry.value[i].label}',
                            child: _SeatDetails(seat: entry.value[i]),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  /// -- Add seats by series and range.
  Future<void> _addSeats(BuildContext context) {
    final series = TextEditingController(text: 'A');
    final from = TextEditingController(text: '1');
    final to = TextEditingController(text: '10');
    final formKey = GlobalKey<FormState>();
    return XDialogs.sheet(
      context,
      title: 'Add seats',
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Series A, 1 to 10 adds A1 to A10. Seats that already exist are skipped.',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            TextFormField(
              controller: series,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[a-zA-Z]')),
                LengthLimitingTextInputFormatter(3),
              ],
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a letter, like A.' : null,
              decoration: const InputDecoration(prefixIcon: Icon(Iconsax.text), labelText: 'Row / series'),
            ),
            const SizedBox(height: XSizes.spaceBtwInputFields),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: from,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    validator: (v) => XValidator.validateInt('From', v, 1, 9999),
                    decoration: const InputDecoration(labelText: 'From'),
                  ),
                ),
                const SizedBox(width: XSizes.sm),
                Expanded(
                  child: TextFormField(
                    controller: to,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    validator: (v) => XValidator.validateInt('To', v, 1, 9999),
                    decoration: const InputDecoration(labelText: 'To'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: XSizes.spaceBtwSections),
            Builder(
              builder: (sheetContext) => XAsyncButton(
                label: 'Add seats',
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  try {
                    final added = await ref
                        .read(seatControllerProvider)
                        .addSeats(series.text.toUpperCase(), int.parse(from.text), int.parse(to.text));
                    XLoaders.successSnackBar(title: '$added seats added');
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                  } catch (e) {
                    if (!XExceptionHandler.isSeatLimit(e)) rethrow;
                    if (sheetContext.mounted) {
                      Navigator.pop(sheetContext);
                      await _seatLimitReached(context);
                    }
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Upgrade your plan. You cannot add more seats." with the plans.
  static Future<void> _seatLimitReached(BuildContext context) async {
    const reason = 'Upgrade your plan. You cannot add more seats.';
    final upgrade = await XDialogs.confirm(
      context,
      title: 'Seat limit reached',
      message: reason,
      confirmLabel: 'See plans',
      destructive: false,
    );
    if (upgrade && context.mounted) context.push(XRoutes.plans, extra: reason);
  }
}

/// -- Who sits here in each shift today; maintenance and delete.
class _SeatDetails extends ConsumerWidget {
  const _SeatDetails({required this.seat});

  final SeatModel seat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
    final allShifts = ref.watch(allShiftsProvider).value ?? const <ShiftModel>[];
    final assignments = ref.watch(assignmentsProvider).value ?? const <SeatAssignment>[];
    final onSeat = assignments.where((a) => a.seatId == seat.id).toList();
    final shiftById = {for (final s in allShifts) s.id: s};
    final canEdit = library.isOwner && !library.isReadOnly;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final shift in shifts)
          Builder(
            builder: (context) {
              final holder = seatHolderToday(
                seatId: seat.id,
                shift: shift,
                allShifts: allShifts,
                assignments: assignments,
              );
              final holderShift = holder == null ? null : shiftById[holder.shiftId];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  seat.underMaintenance ? Iconsax.setting_4 : (holder == null ? Iconsax.tick_circle : Iconsax.user),
                  color: seat.underMaintenance
                      ? XColors.warning
                      : holder == null
                      ? XColors.success
                      : XColors.darkGrey,
                ),
                title: Text('${shift.name} (${shift.timeLabel})'),
                subtitle: Text(
                  seat.underMaintenance
                      ? 'Under maintenance'
                      : holder == null
                      ? 'Free'
                      : 'Occupied - ${holder.memberName}${holderShift?.id == shift.id ? '' : ' (${holderShift?.name})'}',
                ),
                onTap: holder == null
                    ? null
                    : () {
                        Navigator.pop(context);
                        context.push(XRoutes.member(holder.memberId));
                      },
              );
            },
          ),
        if (canEdit) ...[
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: seat.underMaintenance,
            title: const Text('Under maintenance'),
            subtitle: const Text('The seat cannot be assigned in any shift'),
            onChanged: (value) async {
              final ok = await xRun(() => ref.read(seatControllerProvider).setMaintenance(seat.id, value));
              if (ok && context.mounted) Navigator.pop(context);
            },
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
          XAsyncButton(
            label: 'Delete seat',
            icon: Iconsax.trash,
            outlined: true,
            errorTitle: 'Could not delete the seat',
            onPressed: () async {
              final ok = await XDialogs.confirm(
                context,
                title: 'Delete seat ${seat.label}?',
                message: onSeat.isEmpty
                    ? 'No member sits here. The seat moves to the Bin for 1 month.'
                    : 'These members will become unassigned (no seat):',
                content: onSeat.isEmpty
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final a in onSeat) Text('• ${a.memberName} (${shiftById[a.shiftId]?.name ?? ''})'),
                        ],
                      ),
              );
              if (!ok) return;
              final unassigned = await ref.read(seatControllerProvider).deleteSeat(seat.id);
              XLoaders.successSnackBar(
                title: 'Seat ${seat.label} deleted',
                message: unassigned == 0 ? '' : '$unassigned member shift${unassigned == 1 ? '' : 's'} unassigned',
              );
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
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

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    // Text.rich so a long label wraps on narrow phones.
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(right: XSizes.xs),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
            ),
          ),
          TextSpan(text: label),
        ],
      ),
      style: Theme.of(context).textTheme.labelMedium,
    );
  }
}

/// -- Short shift name for the seat cards: "Morning" -> "M", "Night Phase 1" -> "NP1".
String shiftShortName(ShiftModel shift) => switch (shift.type) {
  ShiftType.complete => 'C',
  ShiftType.day => 'D',
  ShiftType.morning => 'M',
  ShiftType.evening => 'E',
  ShiftType.night => 'N',
  ShiftType.nightPhase1 => 'N1',
  ShiftType.nightPhase2 => 'N2',
};
