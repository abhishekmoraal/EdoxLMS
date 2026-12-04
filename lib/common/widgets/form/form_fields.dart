import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../utils/constants/colors.dart';
import '../../../utils/helpers/helper_function.dart';

/// -- A date that opens the date picker when tapped.
class XDateField extends StatelessWidget {
  const XDateField({
    super.key,
    required this.label,
    required this.date,
    required this.onChanged,
    this.enabled = true,
    this.firstDate,
    this.lastDate,
    this.helperText,
  });

  final String label;
  final DateTime? date;
  final ValueChanged<DateTime> onChanged;
  final bool enabled;
  final DateTime? firstDate, lastDate;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: !enabled
          ? null
          : () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: date ?? XHelperFunctions.todayInIndia(),
                firstDate: firstDate ?? DateTime(2020),
                lastDate: lastDate ?? DateTime(2100),
              );
              if (picked != null) onChanged(picked);
            },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          enabled: enabled,
          helperText: helperText,
          prefixIcon: const Icon(Iconsax.calendar_1),
        ),
        child: Text(date == null ? 'Choose a date' : XHelperFunctions.getFormattedDate(date!)),
      ),
    );
  }
}

/// -- A time that opens the time picker; value is a database time "HH:mm:00".
class XTimeField extends StatelessWidget {
  const XTimeField({super.key, required this.label, required this.time, required this.onChanged});

  final String label;
  final String? time;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final minutes = time == null ? 8 * 60 : XHelperFunctions.timeToMinutes(time!);
        final picked = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
        );
        if (picked != null) {
          onChanged('${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}:00');
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, prefixIcon: const Icon(Iconsax.clock)),
        child: Text(time == null ? 'Choose a time' : XHelperFunctions.formatTime(time!)),
      ),
    );
  }
}

/// -- Small coloured label (Active, Expired, Under maintenance ...).
class XStatusChip extends StatelessWidget {
  const XStatusChip({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// -- Label + value row for detail screens.
class XInfoRow extends StatelessWidget {
  const XInfoRow({super.key, required this.label, required this.value, this.icon});

  final String label;
  final String? value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[Icon(icon, size: 18, color: XColors.darkGrey), const SizedBox(width: 10)],
          SizedBox(width: 120, child: Text(label, style: textTheme.labelMedium)),
          Expanded(child: Text((value ?? '').isEmpty ? '—' : value!, style: textTheme.bodyLarge)),
        ],
      ),
    );
  }
}
