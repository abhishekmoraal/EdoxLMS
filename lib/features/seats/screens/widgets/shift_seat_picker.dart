import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../controllers/seat_controller.dart';
import '../../models/seat_models.dart';
import '../seats/widgets/seat_card.dart';

/// -- Seat for the chosen shifts. By default one seat that is free in every chosen shift at the same time;
/// "Different seat per shift" shows one picker per shift.
class XShiftSeatPicker extends ConsumerStatefulWidget {
  const XShiftSeatPicker({
    super.key,
    required this.shifts,
    required this.from,
    required this.to,
    required this.seatByShift,
    required this.onChanged,
    this.exceptAssignmentIds = const {},
  });

  /// The chosen shifts.
  final List<ShiftModel> shifts;
  final DateTime from, to;

  /// Shift id -> seat id (null = no seat).
  final Map<String, String?> seatByShift;
  final ValueChanged<Map<String, String?>> onChanged;
  final Set<String> exceptAssignmentIds;

  @override
  ConsumerState<XShiftSeatPicker> createState() => _XShiftSeatPickerState();
}

class _XShiftSeatPickerState extends ConsumerState<XShiftSeatPicker> {
  bool _perShift = false;

  @override
  Widget build(BuildContext context) {
    final seats = ref.watch(seatsProvider).value ?? const <SeatModel>[];
    final allShifts = ref.watch(allShiftsProvider).value ?? const <ShiftModel>[];
    final assignments = ref.watch(assignmentsProvider).value ?? const <SeatAssignment>[];
    if (widget.shifts.isEmpty) {
      return Text('Choose a shift to see free seats.', style: Theme.of(context).textTheme.labelMedium);
    }

    List<SeatModel> freeFor(List<ShiftModel> shifts) => freeSeatsFor(
      forShifts: shifts,
      from: widget.from,
      to: widget.to,
      seats: seats,
      allShifts: allShifts,
      assignments: assignments,
      exceptAssignmentIds: widget.exceptAssignmentIds,
    );

    Widget picker({
      required String label,
      required List<ShiftModel> forShifts,
      required String? value,
      required ValueChanged<String?> onChanged,
    }) {
      final free = freeFor(forShifts);
      final freeIds = {for (final s in free) s.id};
      final current = freeIds.contains(value) ? value : null;
      // Every seat with its state for the chosen shift(s): only Free seats can be chosen.
      final listed = seats.where((s) => !s.underMaintenance).toList()
        ..sort((a, b) => a.series == b.series ? a.number.compareTo(b.number) : a.series.compareTo(b.series));
      SeatShiftStatus stateOf(SeatModel seat) => freeIds.contains(seat.id)
          ? const SeatShiftStatus(SeatShiftState.free)
          : seatStatusForShifts(
              seatShiftStatuses(
                seatId: seat.id,
                shifts: forShifts,
                allShifts: allShifts,
                assignments: assignments,
                from: widget.from,
                to: widget.to,
                exceptAssignmentIds: widget.exceptAssignmentIds,
              ),
            );
      return DropdownButtonFormField<String?>(
        key: ValueKey('$label-${forShifts.map((s) => s.id).join()}-${widget.from}-${widget.to}'),
        initialValue: current,
        isExpanded: true,
        decoration: InputDecoration(
          prefixIcon: const Icon(Iconsax.element_3),
          labelText: label,
          helperText:
              '${free.length} seats free ${forShifts.length == 1 ? 'in ${forShifts.first.name}' : 'in all chosen shifts'}',
        ),
        items: [
          const DropdownMenuItem(value: null, child: Text('No seat for now (Unassigned)')),
          for (final seat in listed)
            if (stateOf(seat) case final status)
              DropdownMenuItem(
                value: seat.id,
                enabled: status.isFree,
                child: XSeatOption(label: seat.label, status: status),
              ),
        ],
        onChanged: onChanged,
      );
    }

    final multi = widget.shifts.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (multi)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _perShift,
            title: const Text('Different seat per shift'),
            onChanged: (value) {
              setState(() => _perShift = value);
              widget.onChanged({for (final s in widget.shifts) s.id: null});
            },
          ),
        if (!multi || !_perShift)
          picker(
            label: 'Seat',
            forShifts: widget.shifts,
            value: widget.seatByShift[widget.shifts.first.id],
            onChanged: (seat) => widget.onChanged({for (final s in widget.shifts) s.id: seat}),
          )
        else
          for (final shift in widget.shifts) ...[
            picker(
              label: 'Seat for ${shift.name}',
              forShifts: [shift],
              value: widget.seatByShift[shift.id],
              onChanged: (seat) => widget.onChanged({...widget.seatByShift, shift.id: seat}),
            ),
            const SizedBox(height: XSizes.spaceBtwInputFields),
          ],
      ],
    );
  }
}

/// -- A seat in the picker: dot and label, then "Free", "Not valid" or the member who booked it (greyed out).
class XSeatOption extends StatelessWidget {
  const XSeatOption({super.key, required this.label, required this.status});

  final String label;
  final SeatShiftStatus status;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final selectable = status.isFree;
    final text = switch (status.state) {
      SeatShiftState.booked => status.booking!.memberName,
      SeatShiftState.notValid => 'Not valid',
      SeatShiftState.free => 'Free',
    };
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: seatShiftColor(status.state), shape: BoxShape.circle),
        ),
        const SizedBox(width: XSizes.sm),
        Text(label, style: selectable ? textTheme.bodyLarge : textTheme.bodyLarge!.copyWith(color: XColors.darkGrey)),
        const SizedBox(width: XSizes.sm),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelMedium!.copyWith(
              color: selectable ? XColors.success : XColors.darkGrey,
              fontWeight: status.state == SeatShiftState.booked ? FontWeight.w700 : null,
            ),
          ),
        ),
      ],
    );
  }
}
