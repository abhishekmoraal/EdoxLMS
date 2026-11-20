import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../models/seat_models.dart';
import '../seats.dart';

/// -- One seat in the grid: its label and, for each shown shift, green = free, grey = occupied,
/// orange = maintenance. Cards fade and scale in one after another.
class XSeatCard extends StatelessWidget {
  const XSeatCard({
    super.key,
    required this.index,
    required this.seat,
    required this.shifts,
    required this.takenIn,
    this.onTap,
  });

  final int index;
  final SeatModel seat;

  /// Shifts to show (all enabled shifts, or the one picked in the filter).
  final List<ShiftModel> shifts;
  final bool Function(ShiftModel shift) takenIn;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = XHelperFunctions.isDarkMode(context);
    final single = shifts.length == 1;
    final allTaken = shifts.isNotEmpty && shifts.every(takenIn);
    final anyFree = shifts.any((s) => !takenIn(s));

    final borderColor = seat.underMaintenance
        ? XColors.warning
        : anyFree
        ? XColors.success
        : XColors.darkGrey;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 250 + (index * 25).clamp(0, 500)),
      curve: Curves.easeOutBack,
      builder: (context, value, child) => Opacity(
        opacity: value.clamp(0, 1),
        child: Transform.scale(scale: 0.85 + 0.15 * value, child: child),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(XSizes.cardRadiusMd),
        child: Container(
          width: 80,
          padding: const EdgeInsets.all(XSizes.sm),
          decoration: BoxDecoration(
            color: single && !seat.underMaintenance
                ? (allTaken ? XColors.darkGrey : XColors.success).withValues(alpha: 0.15)
                : (dark ? XColors.darkContainer : XColors.lightContainer),
            borderRadius: BorderRadius.circular(XSizes.cardRadiusMd),
            border: Border.all(color: borderColor, width: 1.5),
          ),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Iconsax.element_3, size: 14, color: borderColor),
                    const SizedBox(width: 4),
                    Text(seat.label, style: Theme.of(context).textTheme.titleLarge),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              if (seat.underMaintenance)
                const Icon(Iconsax.setting_4, size: 16, color: XColors.warning)
              else if (single)
                Text(
                  allTaken ? 'Occupied' : 'Free',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: allTaken ? XColors.darkGrey : XColors.success,
                  ),
                )
              else
                Wrap(
                  spacing: 3,
                  runSpacing: 3,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final shift in shifts)
                      Tooltip(
                        message: '${shift.name}: ${takenIn(shift) ? 'Occupied' : 'Free'}',
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: (takenIn(shift) ? XColors.darkGrey : XColors.success).withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            shiftShortName(shift),
                            style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
