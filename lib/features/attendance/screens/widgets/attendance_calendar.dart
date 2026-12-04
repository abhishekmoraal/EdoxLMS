import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';

import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../controllers/attendance_controller.dart';
import '../../models/attendance_models.dart';

/// -- A compact month calendar of one member's attendance: present days are green. Tap a day for the check-in,
/// check-out and time spent.
class XAttendanceCalendar extends ConsumerStatefulWidget {
  const XAttendanceCalendar({super.key, required this.memberId});

  final String memberId;

  @override
  ConsumerState<XAttendanceCalendar> createState() => _XAttendanceCalendarState();
}

class _XAttendanceCalendarState extends ConsumerState<XAttendanceCalendar> {
  late DateTime _month = DateTime(XHelperFunctions.todayInIndia().year, XHelperFunctions.todayInIndia().month);

  void _move(int months) => setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final today = XHelperFunctions.todayInIndia();
    final isThisMonth = _month.year == today.year && _month.month == today.month;
    final days = ref.watch(memberAttendanceProvider((widget.memberId, _month)));
    final textTheme = Theme.of(context).textTheme;

    return XRoundedContainer(
      showBorder: true,
      padding: const EdgeInsets.all(XSizes.sm),
      child: Column(
        children: [
          /// Month and arrows
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                visualDensity: VisualDensity.compact,
                onPressed: () => _move(-1),
                icon: const Icon(Iconsax.arrow_left_2, size: 18),
              ),
              Expanded(
                child: Text(
                  DateFormat('MMMM yyyy').format(_month),
                  textAlign: TextAlign.center,
                  style: textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                visualDensity: VisualDensity.compact,
                onPressed: isThisMonth ? null : () => _move(1),
                icon: const Icon(Iconsax.arrow_right_3, size: 18),
              ),
            ],
          ),

          /// Days
          XAsyncView<Map<DateTime, AttendanceDay>>(
            value: days,
            onRetry: () => ref.invalidate(memberAttendanceProvider((widget.memberId, _month))),
            builder: (map) => Column(
              children: [
                _MonthGrid(month: _month, today: today, present: map, onTap: (d) => _showDay(context, d)),
                const SizedBox(height: XSizes.xs),
                Text(
                  '${map.length} day${map.length == 1 ? '' : 's'} present',
                  key: const ValueKey('attendance_days_count'),
                  style: textTheme.labelMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showDay(BuildContext context, AttendanceDay day) {
    XDialogs.sheet(
      context,
      title: DateFormat('EEEE, d MMM yyyy').format(day.day),
      child: XAttendanceDayDetails(day: day),
    );
  }
}

/// -- The 7-column grid of one month (weeks start on Monday).
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.today, required this.present, required this.onTap});

  final DateTime month, today;
  final Map<DateTime, AttendanceDay> present;
  final ValueChanged<AttendanceDay> onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leading = DateTime(month.year, month.month).weekday - 1;
    final cells = leading + daysInMonth;
    final rows = (cells / 7).ceil();

    return Column(
      children: [
        Row(
          children: [
            for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(
                child: Center(child: Text(d, style: textTheme.labelSmall)),
              ),
          ],
        ),
        const SizedBox(height: XSizes.xs),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final dayNumber = r * 7 + c - leading + 1;
                      if (dayNumber < 1 || dayNumber > daysInMonth) return const SizedBox(height: 34);
                      final date = DateTime(month.year, month.month, dayNumber);
                      final visit = present[date];
                      final isToday = date == today;
                      return Padding(
                        padding: const EdgeInsets.all(2),
                        child: InkWell(
                          key: ValueKey('attendance_day_$dayNumber'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: visit == null ? null : () => onTap(visit),
                          child: Container(
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: visit != null
                                  ? XColors.success
                                  : (dark ? XColors.darkContainer : XColors.lightContainer),
                              borderRadius: BorderRadius.circular(8),
                              border: isToday ? Border.all(color: XColors.primary, width: 1.5) : null,
                            ),
                            child: Text(
                              '$dayNumber',
                              style: textTheme.labelLarge?.copyWith(color: visit != null ? XColors.white : null),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// -- In / out / time spent of each visit on one day.
class XAttendanceDayDetails extends StatelessWidget {
  const XAttendanceDayDetails({super.key, required this.day});

  final AttendanceDay day;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final v in day.visits)
          Padding(
            padding: const EdgeInsets.only(bottom: XSizes.sm),
            child: XRoundedContainer(
              showBorder: true,
              child: Row(
                children: [
                  Icon(v.source.icon, color: XColors.success),
                  const SizedBox(width: XSizes.md),
                  Expanded(
                    child: v.checkOutAt == null
                        ? Text(
                            'Present – out time not recorded\nIn ${AttendanceRecord.time(v.checkInAt)}',
                            style: textTheme.titleSmall,
                          )
                        : Text(
                            'In ${AttendanceRecord.time(v.checkInAt)} · Out ${AttendanceRecord.time(v.checkOutAt!)}\n'
                            '${AttendanceRecord.formatDuration(v.duration!)}',
                            style: textTheme.titleSmall,
                          ),
                  ),
                  Text(v.source == AttendanceType.manual ? 'Manual' : v.source.label, style: textTheme.labelSmall),
                ],
              ),
            ),
          ),
        if (day.visits.length > 1 && day.total > Duration.zero)
          Text('Total: ${AttendanceRecord.formatDuration(day.total)}', style: textTheme.titleMedium),
      ],
    );
  }
}
