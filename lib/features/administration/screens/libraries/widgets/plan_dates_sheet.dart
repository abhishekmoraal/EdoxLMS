import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/form/form_fields.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../data/repositories/administration/administration_repository.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../subscription/controllers/subscription_controller.dart';
import '../../../controllers/administration_controller.dart';
import '../../../models/admin_models.dart';

/// -- Date maths of "Change plan dates", on India dates (no time of day). The server saves the same dates
/// (public.admin_set_plan_dates): the plan runs from the start date's first second to the end date's last second.
class XPlanDates {
  XPlanDates._();

  /// The India date of [time] (date only).
  static DateTime istDay(DateTime time) {
    final ist = XHelperFunctions.toIndiaTime(time);
    return DateTime(ist.year, ist.month, ist.day);
  }

  /// [date] moved by [months] (negative = back). 31 Jan + 1 month = 28/29 Feb, as in the database.
  static DateTime addMonths(DateTime date, int months) {
    final month = date.month + months;
    final lastDay = DateTime(date.year, month + 1, 0).day;
    return DateTime(date.year, month, date.day > lastDay ? lastDay : date.day);
  }

  static DateTime addDays(DateTime date, int days) => DateTime(date.year, date.month, date.day + days);

  static int daysBetween(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

  /// "+7 days", "−1 day", "No change".
  static String change(int days) {
    if (days == 0) return 'No change';
    final n = days.abs();
    return '${days > 0 ? '+' : '−'}$n ${n == 1 ? 'day' : 'days'}';
  }

  static String format(DateTime date) => XHelperFunctions.getFormattedDate(date, format: 'dd-MM-yyyy');
}

/// -- A quick change of the end date: days or months, positive to extend, negative to reduce.
class XPlanDateOption {
  const XPlanDateOption(this.label, {this.days, this.months});

  final String label;
  final int? days, months;

  DateTime apply(DateTime end) => months != null ? XPlanDates.addMonths(end, months!) : XPlanDates.addDays(end, days!);
}

const extendOptions = [
  XPlanDateOption('+7 days', days: 7),
  XPlanDateOption('+1 month', months: 1),
  XPlanDateOption('+2 months', months: 2),
];
const reduceOptions = [XPlanDateOption('−7 days', days: -7), XPlanDateOption('−1 month', months: -1)];

/// -- Administration > library > "Change plan dates": extend or reduce a plan (or trial) by hand. No payment or
/// refund; extra seats follow the new end date; the owner is notified and the change is in the activity log.
class XPlanDatesSheet {
  XPlanDatesSheet._();

  static Future<void> show(BuildContext context, AdminLibraryModel library) {
    return XDialogs.sheet(
      context,
      title: 'Change plan dates',
      child: _PlanDatesForm(library: library),
    );
  }
}

class _PlanDatesForm extends ConsumerStatefulWidget {
  const _PlanDatesForm({required this.library});

  final AdminLibraryModel library;

  @override
  ConsumerState<_PlanDatesForm> createState() => _PlanDatesFormState();
}

class _PlanDatesFormState extends ConsumerState<_PlanDatesForm> {
  final _note = TextEditingController();
  late final DateTime _oldStart = XPlanDates.istDay(widget.library.startsAt ?? widget.library.createdAt);
  late final DateTime _oldEnd = XPlanDates.istDay(widget.library.accessUntil);
  late DateTime _start = _oldStart;
  late DateTime _end = _oldEnd;
  String? _chosen;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _setEnd(DateTime end, String? label) => setState(() {
    _end = end;
    _chosen = label;
  });

  /// "+ days…" / "− days…": ask how many days.
  Future<void> _customDays({required bool extend}) async {
    final days = await showDialog<int>(
      context: context,
      builder: (context) => _DaysDialog(title: extend ? 'Extend by days' : 'Reduce by days'),
    );
    if (days == null || days <= 0) return;
    _setEnd(XPlanDates.addDays(_oldEnd, extend ? days : -days), '${extend ? '+' : '−'}$days days');
  }

  Future<void> _pickDate({required bool start}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? _start : _end,
      firstDate: DateTime(2020),
      lastDate: DateTime(XPlanDates.istDay(DateTime.now()).year + 10),
      helpText: start ? 'Start date' : 'End date',
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
        _chosen = null;
      }
    });
  }

  Future<void> _save() async {
    final today = XPlanDates.istDay(DateTime.now());
    if (_end.isBefore(today)) {
      final ok = await XDialogs.confirm(
        context,
        title: 'End date is in the past',
        message:
            'The plan will already have ended on ${XPlanDates.format(_end)}. The library loses normal access at '
            'once: it becomes read-only for the grace period, then sees only the Reactivate screen.',
        confirmLabel: 'Save anyway',
      );
      if (!ok) return;
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await ref
        .read(administrationRepositoryProvider)
        .setPlanDates(widget.library.id, start: _start, end: _end, note: _note.text);
    ref.invalidate(adminLibrariesProvider);
    ref.invalidate(subscriptionHistoryProvider(widget.library.id));
    ref.invalidate(subscriptionOrdersProvider(widget.library.id));
    ref.invalidate(adminDashboardProvider);
    ref.invalidate(adminAuditLogProvider);
    XLoaders.successSnackBar(
      title: 'Plan dates saved',
      message: '${XPlanDates.format(_start)} to ${XPlanDates.format(_end)}. The owner was notified.',
    );
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final l = widget.library;
    final today = XPlanDates.istDay(DateTime.now());
    final daysLeft = XPlanDates.daysBetween(today, _oldEnd);
    final diff = XPlanDates.daysBetween(_oldEnd, _end);
    final changed = _start != _oldStart || _end != _oldEnd;
    final invalid = _end.isBefore(_start);
    final color = diff < 0 ? XColors.warning : XColors.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        /// Current plan
        XRoundedContainer(
          showBorder: true,
          child: Column(
            children: [
              XInfoRow(label: 'Plan', value: l.isTrial ? 'Free trial' : (l.planName ?? 'Plan'), icon: Iconsax.crown_1),
              XInfoRow(label: 'Start date', value: XPlanDates.format(_oldStart), icon: Iconsax.calendar_1),
              XInfoRow(label: 'End date', value: XPlanDates.format(_oldEnd), icon: Iconsax.calendar_tick),
              XInfoRow(
                label: 'Days left',
                value: daysLeft >= 0 ? '$daysLeft' : 'Ended ${-daysLeft} day${daysLeft == -1 ? '' : 's'} ago',
                icon: Iconsax.timer_1,
              ),
              if (l.extraSeats > 0)
                XInfoRow(
                  label: 'Extra seats',
                  value: '${l.extraSeats} (follow the end date)',
                  icon: Iconsax.add_square,
                ),
            ],
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Extend
        Text('Extend', style: textTheme.titleMedium),
        const SizedBox(height: XSizes.xs),
        Wrap(
          spacing: XSizes.sm,
          runSpacing: XSizes.sm,
          children: [
            for (final o in extendOptions)
              ChoiceChip(
                key: ValueKey('plan_${o.label}'),
                label: Text(o.label),
                selected: _chosen == o.label,
                onSelected: (_) => _setEnd(o.apply(_oldEnd), o.label),
              ),
            ActionChip(
              key: const ValueKey('plan_extend_days'),
              avatar: const Icon(Iconsax.add, size: 16),
              label: const Text('Days…'),
              onPressed: () => _customDays(extend: true),
            ),
          ],
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Reduce
        Text('Reduce', style: textTheme.titleMedium),
        const SizedBox(height: XSizes.xs),
        Wrap(
          spacing: XSizes.sm,
          runSpacing: XSizes.sm,
          children: [
            for (final o in reduceOptions)
              ChoiceChip(
                key: ValueKey('plan_${o.label}'),
                label: Text(o.label),
                selected: _chosen == o.label,
                onSelected: (_) => _setEnd(o.apply(_oldEnd), o.label),
              ),
            ActionChip(
              key: const ValueKey('plan_reduce_days'),
              avatar: const Icon(Iconsax.minus, size: 16),
              label: const Text('Days…'),
              onPressed: () => _customDays(extend: false),
            ),
          ],
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Dates
        Text('Or choose the dates', style: textTheme.titleMedium),
        const SizedBox(height: XSizes.xs),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('plan_pick_start'),
                onPressed: () => _pickDate(start: true),
                icon: const Icon(Iconsax.calendar_1, size: 18),
                label: FittedBox(child: Text('Start ${XPlanDates.format(_start)}')),
              ),
            ),
            const SizedBox(width: XSizes.sm),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('plan_pick_end'),
                onPressed: () => _pickDate(start: false),
                icon: const Icon(Iconsax.calendar_tick, size: 18),
                label: FittedBox(child: Text('End ${XPlanDates.format(_end)}')),
              ),
            ),
          ],
        ),
        const SizedBox(height: XSizes.spaceBtwItems),
        TextField(
          controller: _note,
          decoration: const InputDecoration(prefixIcon: Icon(Iconsax.note), labelText: 'Reason / note (optional)'),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),

        /// Preview
        if (invalid)
          XRoundedContainer(
            key: const ValueKey('plan_dates_error'),
            backgroundColor: XColors.error.withValues(alpha: 0.12),
            child: Text('The end date cannot be before the start date.', style: textTheme.titleSmall),
          )
        else if (changed)
          XRoundedContainer(
            key: const ValueKey('plan_dates_preview'),
            backgroundColor: color.withValues(alpha: 0.12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'End: ${XPlanDates.format(_oldEnd)} → ${XPlanDates.format(_end)} (${XPlanDates.change(diff)})',
                  style: textTheme.titleSmall,
                ),
                if (_start != _oldStart)
                  Text(
                    'Start: ${XPlanDates.format(_oldStart)} → ${XPlanDates.format(_start)}',
                    style: textTheme.titleSmall,
                  ),
                if (_end.isBefore(today))
                  Padding(
                    padding: const EdgeInsets.only(top: XSizes.xs),
                    child: Text(
                      'This end date is in the past: the library loses normal access at once.',
                      style: textTheme.labelMedium?.copyWith(color: XColors.warning),
                    ),
                  ),
                Text('No payment or refund. The owner gets a notification.', style: textTheme.labelSmall),
              ],
            ),
          ),
        const SizedBox(height: XSizes.spaceBtwSections),
        XAsyncButton(
          key: const ValueKey('plan_dates_save'),
          label: 'Save dates',
          icon: Iconsax.calendar_tick,
          errorTitle: 'Could not save the dates',
          onPressed: !changed || invalid ? null : _save,
        ),
      ],
    );
  }
}

/// -- "How many days?" for the custom extend / reduce. Owns its text field (disposed after the dialog closes).
class _DaysDialog extends StatefulWidget {
  const _DaysDialog({required this.title});

  final String title;

  @override
  State<_DaysDialog> createState() => _DaysDialogState();
}

class _DaysDialogState extends State<_DaysDialog> {
  final _days = TextEditingController();

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('custom_days'),
        controller: _days,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
        decoration: const InputDecoration(labelText: 'Number of days'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, int.tryParse(_days.text)), child: const Text('OK')),
      ],
    );
  }
}
