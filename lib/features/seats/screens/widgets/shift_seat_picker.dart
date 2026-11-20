import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../utils/constants/sizes.dart';
import '../../controllers/seat_controller.dart';
import '../../models/seat_models.dart';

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
      final current = free.any((s) => s.id == value) ? value : null;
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
          for (final seat in free) DropdownMenuItem(value: seat.id, child: Text(seat.label)),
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
