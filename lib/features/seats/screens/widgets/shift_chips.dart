import 'package:flutter/material.dart';

import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../models/seat_models.dart';

/// -- Shift picker grouped like Settings → Shifts: Complete / Day group / Night group.
/// A shift that overlaps a selected one (or one the member already has) is disabled, with the reason.
class XShiftChips extends StatelessWidget {
  const XShiftChips({
    super.key,
    required this.shifts,
    required this.selected,
    required this.onChanged,
    this.held = const [],
    this.single = false,
  });

  /// Shifts that are turned on.
  final List<ShiftModel> shifts;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  /// Shifts the member already has (they block overlapping choices).
  final List<ShiftModel> held;

  /// Pick exactly one shift.
  final bool single;

  /// The selected or held shift that [shift] overlaps, if any.
  ShiftModel? _conflict(ShiftModel shift) {
    final others = [
      ...shifts.where((s) => selected.contains(s.id) && s.id != shift.id),
      ...held.where((h) => h.id != shift.id),
    ];
    for (final other in others) {
      if (other.overlaps(shift)) return other;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final heldIds = {for (final h in held) h.id};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in ShiftGroup.values)
          if (shifts.any((s) => s.type.group == group)) ...[
            Text(group.label, style: textTheme.labelMedium),
            const SizedBox(height: XSizes.xs),
            Wrap(
              spacing: XSizes.sm,
              runSpacing: XSizes.sm,
              children: [
                for (final shift in shifts.where((s) => s.type.group == group))
                  Builder(
                    builder: (context) {
                      final isSelected = selected.contains(shift.id);
                      final conflict = heldIds.contains(shift.id) ? shift : (single ? null : _conflict(shift));
                      final blocked = !isSelected && conflict != null;
                      final reason = heldIds.contains(shift.id) ? 'Already has it' : 'Overlaps ${conflict?.name}';
                      return Padding(
                        padding: EdgeInsets.only(left: shift.type.isChild ? XSizes.md : 0),
                        child: FilterChip(
                          selected: isSelected,
                          showCheckmark: true,
                          onSelected: blocked
                              ? null
                              : (value) {
                                  if (single) {
                                    onChanged(value ? {shift.id} : {});
                                  } else {
                                    onChanged(value ? {...selected, shift.id} : ({...selected}..remove(shift.id)));
                                  }
                                },
                          label: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(shift.name),
                              Text(
                                blocked ? reason : shift.timeLabel,
                                style: TextStyle(fontSize: 11, color: blocked ? XColors.warning : null),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: XSizes.sm),
          ],
      ],
    );
  }
}
