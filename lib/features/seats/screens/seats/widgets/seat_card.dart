import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../controllers/seat_controller.dart';
import '../../../models/seat_models.dart';

/// -- Colour and text of a shift row: Booked (the member's name), Not valid, or Free.
Color seatShiftColor(SeatShiftState state) => switch (state) {
  SeatShiftState.booked => XColors.pending,
  SeatShiftState.notValid => XColors.darkGrey,
  SeatShiftState.free => XColors.success,
};

/// -- One seat in the grid: its label, the "X of Y free" badge, then one row per shift in the order
/// Complete, Day, Morning, Evening, Night, Night Phase 1, Night Phase 2. Each row is Booked (member name, tap to open
/// the member), Not valid (overlaps a booked shift) or Free. Cards fade and scale in one after another.
class XSeatCard extends StatelessWidget {
  const XSeatCard({
    super.key,
    required this.index,
    required this.width,
    required this.seat,
    required this.shifts,
    required this.statuses,
    this.onTap,
    this.onMemberTap,
  });

  final int index;
  final double width;
  final SeatModel seat;

  /// Shifts to show (the enabled shifts, or the one picked in the filter).
  final List<ShiftModel> shifts;

  /// Shift id -> its state on this seat today (see seatShiftStatuses).
  final Map<String, SeatShiftStatus> statuses;
  final VoidCallback? onTap;

  /// Opens the member of a booked row.
  final ValueChanged<String>? onMemberTap;

  @override
  Widget build(BuildContext context) {
    final dark = XHelperFunctions.isDarkMode(context);
    final textTheme = Theme.of(context).textTheme;
    final rows = [...shifts]..sort((a, b) => a.type.index.compareTo(b.type.index));
    SeatShiftStatus statusOf(ShiftModel shift) => statuses[shift.id] ?? const SeatShiftStatus(SeatShiftState.free);
    final freeCount = rows.where((s) => statusOf(s).isFree).length;

    /// Two cards side by side on a phone: smaller text, shift name left and state right.
    final compact = width < 200;

    final statusColor = seat.underMaintenance
        ? XColors.warning
        : freeCount == 0 && rows.isNotEmpty
        ? XColors.darkGrey
        : XColors.success;
    final statusText = seat.underMaintenance
        ? 'Maintenance'
        : rows.isEmpty
        ? 'No shifts on'
        : freeCount == rows.length
        ? 'Free'
        : freeCount == 0
        ? 'Full'
        : compact
        ? '$freeCount/${rows.length} free'
        : '$freeCount of ${rows.length} free';

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 250 + (index * 25).clamp(0, 500)),
      curve: Curves.easeOutBack,
      builder: (context, value, child) => Opacity(
        opacity: value.clamp(0, 1),
        child: Transform.scale(scale: 0.9 + 0.1 * value, child: child),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(XSizes.cardRadiusMd),
        child: Container(
          width: width,
          padding: EdgeInsets.all(compact ? XSizes.sm : XSizes.sm + 2),
          decoration: BoxDecoration(
            color: dark ? XColors.darkContainer : XColors.lightContainer,
            borderRadius: BorderRadius.circular(XSizes.cardRadiusMd),
            border: Border.all(color: statusColor, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              /// Seat label and status
              Row(
                children: [
                  if (!compact) ...[
                    Icon(Iconsax.element_3, size: 18, color: statusColor),
                    const SizedBox(width: XSizes.xs),
                  ],
                  Expanded(
                    child: Text(
                      seat.label,
                      style: compact ? textTheme.titleLarge : textTheme.headlineSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Shrinks to fit a narrow card instead of overflowing.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          statusText,
                          maxLines: 1,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: compact ? 10 : 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: compact ? XSizes.xs : XSizes.sm),

              /// One row per shift: Booked (name), Not valid, or Free
              if (seat.underMaintenance)
                Text('Cannot be assigned in any shift', style: textTheme.labelMedium)
              else
                for (final shift in rows)
                  XSeatShiftRow(
                    shift: shift,
                    status: statusOf(shift),
                    nameWidth: width * 0.38,
                    compact: compact,
                    onMemberTap: onMemberTap,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// -- Dot, shift name, and the row's state. Only a booked row shows a member name.
class XSeatShiftRow extends StatelessWidget {
  const XSeatShiftRow({
    super.key,
    required this.shift,
    required this.status,
    required this.nameWidth,
    this.compact = false,
    this.onMemberTap,
  });

  final ShiftModel shift;
  final SeatShiftStatus status;
  final double nameWidth;

  /// Narrow card: the shift name takes the free space on the left and the state sits on the right.
  final bool compact;
  final ValueChanged<String>? onMemberTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = seatShiftColor(status.state);
    final booking = status.booking;
    final valueStyle = compact ? textTheme.labelLarge! : textTheme.bodyMedium!;

    final Widget value = switch (status.state) {
      SeatShiftState.booked => Tooltip(
        message: booking!.memberName,
        child: InkWell(
          onTap: onMemberTap == null ? null : () => onMemberTap!(booking.memberId),
          child: Text(
            booking.memberName,
            textAlign: compact ? TextAlign.end : TextAlign.start,
            style: valueStyle.copyWith(fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      SeatShiftState.notValid => Text(
        'Not valid',
        textAlign: compact ? TextAlign.end : TextAlign.start,
        style: valueStyle.copyWith(color: XColors.darkGrey),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      SeatShiftState.free => Text(
        'Free',
        textAlign: compact ? TextAlign.end : TextAlign.start,
        style: valueStyle.copyWith(color: XColors.success, fontWeight: FontWeight.w500),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    };

    Widget shiftName(TextStyle style) => Text(
      shift.name,
      style: style.copyWith(color: status.state == SeatShiftState.notValid ? XColors.darkGrey : null),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: compact ? XSizes.xs : XSizes.xs + 2),
          if (compact) ...[
            Expanded(flex: 11, child: shiftName(textTheme.labelSmall!)),
            const SizedBox(width: XSizes.xs),
            Expanded(flex: 9, child: value),
          ] else ...[
            SizedBox(width: nameWidth, child: shiftName(textTheme.labelMedium!)),
            Expanded(child: value),
          ],
        ],
      ),
    );
  }
}
