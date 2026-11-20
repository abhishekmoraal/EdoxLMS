import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/form/form_fields.dart';
import '../../../../data/repositories/members/member_repository.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';

/// -- What is chosen in the plan part of Add Member / Renew.
class PlanDraft {
  PlanDraft({required this.defaultStart});

  /// Payment date (today) for new members; the day after the current plan for renewals.
  final DateTime defaultStart;
  int months = 1;
  bool customMonths = false;
  PaymentMethod method = PaymentMethod.cash;
  double? feeOverride;
  DateTime? startOverride, endOverride;

  DateTime get start => startOverride ?? defaultStart;
  DateTime get end => endOverride ?? XHelperFunctions.planEndDate(start, months);
  double fee(double feePerMonth) => feeOverride ?? feePerMonth * months;

  /// Only changed values are sent; the database computes the rest the same way.
  PlanInput toInput() => PlanInput(
    months: months,
    method: method,
    planLabel: durationLabel(months),
    fee: feeOverride,
    start: startOverride,
    end: endOverride,
  );
}

/// -- Plan length, fee, dates and payment method. Fee is auto-filled from the shifts' monthly fees.
class XPlanFields extends StatefulWidget {
  const XPlanFields({
    super.key,
    required this.draft,
    required this.feePerMonth,
    required this.canEditFee,
    required this.canEditDates,
    required this.onChanged,
  });

  final PlanDraft draft;
  final double feePerMonth;
  final bool canEditFee, canEditDates;
  final VoidCallback onChanged;

  @override
  State<XPlanFields> createState() => _XPlanFieldsState();
}

class _XPlanFieldsState extends State<XPlanFields> {
  final _fee = TextEditingController();
  final _customMonths = TextEditingController(text: '2');

  PlanDraft get _draft => widget.draft;

  @override
  void initState() {
    super.initState();
    _syncFee();
  }

  @override
  void didUpdateWidget(covariant XPlanFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFee();
  }

  @override
  void dispose() {
    _fee.dispose();
    _customMonths.dispose();
    super.dispose();
  }

  /// Keep the fee box showing the computed fee until the user types their own.
  void _syncFee() {
    if (_draft.feeOverride != null) return;
    final text = _draft.fee(widget.feePerMonth).toStringAsFixed(0);
    if (_fee.text != text) _fee.text = text;
  }

  void _setMonths(int months, {bool custom = false}) {
    _draft
      ..months = months
      ..customMonths = custom
      ..feeOverride = null
      ..endOverride = null;
    _syncFee();
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        /// Plan length
        Text('Plan', style: textTheme.titleMedium),
        const SizedBox(height: XSizes.sm),
        Wrap(
          spacing: XSizes.sm,
          runSpacing: XSizes.sm,
          children: [
            for (final months in planDurations)
              ChoiceChip(
                label: Text(durationLabel(months)),
                selected: !_draft.customMonths && _draft.months == months,
                onSelected: (_) => _setMonths(months),
              ),
            ChoiceChip(
              label: const Text('Custom'),
              selected: _draft.customMonths,
              onSelected: (_) => _setMonths(int.tryParse(_customMonths.text) ?? 2, custom: true),
            ),
          ],
        ),
        if (_draft.customMonths) ...[
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextFormField(
            controller: _customMonths,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.calendar_2), labelText: 'Number of months'),
            validator: (value) => (int.tryParse(value ?? '') ?? 0) < 1 || (int.tryParse(value ?? '') ?? 0) > 24
                ? 'Enter 1 to 24 months.'
                : null,
            onChanged: (value) {
              final months = int.tryParse(value);
              if (months != null && months >= 1 && months <= 24) _setMonths(months, custom: true);
            },
          ),
        ],
        const SizedBox(height: XSizes.spaceBtwInputFields),

        /// Fee
        TextFormField(
          controller: _fee,
          enabled: widget.canEditFee,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(
            prefixIcon: const Icon(Iconsax.money_recive),
            prefixText: '₹ ',
            labelText: 'Fee',
            helperText: widget.canEditFee
                ? 'From the shifts: ${XHelperFunctions.formatRupees(widget.feePerMonth)} per month'
                : 'Fee from the shifts (you cannot change it)',
          ),
          validator: (value) => double.tryParse(value ?? '') == null ? 'Enter the fee.' : null,
          onChanged: (value) {
            final fee = double.tryParse(value);
            _draft.feeOverride = fee == null || fee == _draft.months * widget.feePerMonth ? null : fee;
            widget.onChanged();
          },
        ),
        const SizedBox(height: XSizes.spaceBtwInputFields),

        /// Dates
        Row(
          children: [
            Expanded(
              child: XDateField(
                label: 'Start date',
                date: _draft.start,
                enabled: widget.canEditDates,
                onChanged: (date) {
                  _draft
                    ..startOverride = date == _draft.defaultStart ? null : date
                    ..endOverride = null;
                  widget.onChanged();
                },
              ),
            ),
            const SizedBox(width: XSizes.sm),
            Expanded(
              child: XDateField(
                label: 'Valid till',
                date: _draft.end,
                enabled: widget.canEditDates,
                firstDate: _draft.start,
                onChanged: (date) {
                  _draft.endOverride = date == XHelperFunctions.planEndDate(_draft.start, _draft.months) ? null : date;
                  widget.onChanged();
                },
              ),
            ),
          ],
        ),
        if (!widget.canEditDates) ...[
          const SizedBox(height: XSizes.xs),
          Text('Only the owner can change plan dates.', style: textTheme.labelMedium),
        ],
        const SizedBox(height: XSizes.spaceBtwInputFields),

        /// Payment method
        Text('Payment method', style: textTheme.titleMedium),
        const SizedBox(height: XSizes.sm),
        SegmentedButton<PaymentMethod>(
          segments: [
            for (final method in PaymentMethod.values) ButtonSegment(value: method, label: Text(method.label)),
          ],
          selected: {_draft.method},
          onSelectionChanged: (selection) {
            _draft.method = selection.first;
            widget.onChanged();
          },
        ),
      ],
    );
  }
}
