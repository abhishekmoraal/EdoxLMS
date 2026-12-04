import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/loaders/async_view.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../library/controllers/library_controller.dart';
import '../../../../seats/controllers/seat_controller.dart';
import '../../../../seats/models/seat_models.dart';
import '../../../../seats/screens/widgets/shift_chips.dart';
import '../../../../seats/screens/widgets/shift_seat_picker.dart';
import '../../../controllers/invoice_controller.dart';
import '../../../controllers/member_controller.dart';
import '../../../models/member_model.dart';
import '../../invoices/widgets/invoice_sheets.dart';
import '../../members/widgets/member_tile.dart';
import '../../widgets/plan_fields.dart';

/// -- Bottom sheets used from member details and Home quick actions.
class XMemberSheets {
  XMemberSheets._();

  /// Collect fee / renew: pick which shifts to renew (each keeps its own dates).
  static Future<void> renew(BuildContext context, MemberModel member, {Set<String>? only}) {
    return XDialogs.sheet(
      context,
      title: 'Renew - ${member.fullName}',
      child: _RenewForm(member: member, only: only),
    );
  }

  /// Change the seat and/or shift of one member shift without deleting the member.
  static Future<void> changeShift(BuildContext context, MemberModel member, MemberShiftModel assignment) {
    return XDialogs.sheet(
      context,
      title: '${assignment.shift.name} - ${member.fullName}',
      child: _ChangeShiftForm(member: member, assignment: assignment),
    );
  }

  /// Add another shift (with its own plan and payment).
  static Future<void> addShift(BuildContext context, MemberModel member) {
    return XDialogs.sheet(
      context,
      title: 'Add shift - ${member.fullName}',
      child: _AddShiftForm(member: member),
    );
  }

  /// Pick a member (for quick actions). [where] filters the list.
  static Future<MemberModel?> pick(BuildContext context, {required String title, bool Function(MemberModel)? where}) {
    return showModalBottomSheet<MemberModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MemberPicker(title: title, where: where),
    );
  }

  /// Pick one of a member's shifts (when there is more than one).
  static Future<MemberShiftModel?> pickShift(
    BuildContext context,
    List<MemberShiftModel> shifts, {
    required String title,
  }) {
    if (shifts.length == 1) return Future.value(shifts.first);
    return showDialog<MemberShiftModel>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final s in shifts)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, s),
              child: Text('${s.shift.name} · ${s.seatLabel ?? 'no seat'}'),
            ),
        ],
      ),
    );
  }
}

/// Closes the payment sheet, then shows "Payment Successful" with the invoice of the payment just saved.
Future<void> _showPaymentSuccess(WidgetRef ref, NavigatorState navigator, String memberId) async {
  final invoice = await ref.read(invoiceControllerProvider).latestFor(memberId);
  if (!navigator.mounted) return;
  navigator.pop();
  if (invoice != null) unawaited(XInvoiceSheets.paymentSuccess(navigator.context, invoice));
}

class _RenewForm extends ConsumerStatefulWidget {
  const _RenewForm({required this.member, this.only});

  final MemberModel member;
  final Set<String>? only;

  @override
  ConsumerState<_RenewForm> createState() => _RenewFormState();
}

class _RenewFormState extends ConsumerState<_RenewForm> {
  final _formKey = GlobalKey<FormState>();
  late Set<String> _selected = widget.only ?? {for (final s in widget.member.shifts) s.id};
  late PlanDraft _plan = _draftFor(_selected);

  /// An active plan continues from the day after it ends; an expired one starts today.
  PlanDraft _draftFor(Set<String> ids, {int months = 1}) {
    final today = XHelperFunctions.todayInIndia();
    final chosen = widget.member.shifts.where((s) => ids.contains(s.id));
    final starts = chosen.map((s) => s.endDate.isBefore(today) ? today : s.endDate.add(const Duration(days: 1)));
    final start = starts.isEmpty ? today : starts.reduce((a, b) => a.isBefore(b) ? a : b);
    return PlanDraft(defaultStart: start)..months = months;
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final shifts = widget.member.shifts;
    if (shifts.isEmpty) return const Text('This member has no shift. Use "Add shift" first.');
    final chosen = shifts.where((s) => _selected.contains(s.id)).toList();
    final feePerMonth = chosen.fold<double>(0, (sum, s) => sum + s.shift.defaultFee);
    final sameEnd = chosen.map((s) => s.endDate).toSet().length <= 1;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Shifts to renew', style: Theme.of(context).textTheme.titleMedium),
          for (final s in shifts)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _selected.contains(s.id),
              title: Text('${s.shift.name} (${s.shift.timeLabel})'),
              subtitle: Text(
                '${s.isActive ? 'Valid till' : 'Expired on'} ${XHelperFunctions.getFormattedDate(s.endDate)}'
                ' · ${XHelperFunctions.formatRupees(s.shift.defaultFee)}/month',
              ),
              onChanged: (value) => setState(() {
                _selected = value == true ? {..._selected, s.id} : ({..._selected}..remove(s.id));
                _plan = _draftFor(_selected, months: _plan.months);
              }),
            ),
          if (!sameEnd)
            Text(
              'These shifts end on different dates; each continues from its own end date.',
              style: Theme.of(context).textTheme.labelMedium,
            ),
          const SizedBox(height: XSizes.spaceBtwItems),
          XPlanFields(
            key: ValueKey(_selected.join()),
            draft: _plan,
            feePerMonth: feePerMonth,
            canEditFee: library.can(StaffPermission.editFees),
            canEditDates: library.isOwner && sameEnd,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Collect ${XHelperFunctions.formatRupees(_plan.fee(feePerMonth))}',
            errorTitle: 'Could not renew',
            onPressed: _selected.isEmpty
                ? null
                : () async {
                    if (!_formKey.currentState!.validate()) return;
                    final navigator = Navigator.of(context);
                    final lost = await ref
                        .read(memberControllerProvider)
                        .renewShifts(widget.member.id, _selected.toList(), _plan.toInput());
                    XLoaders.successSnackBar(
                      title: 'Plan renewed',
                      message: lost.isEmpty ? '' : 'Seat was taken meanwhile, now Unassigned: ${lost.join(', ')}',
                    );
                    await _showPaymentSuccess(ref, navigator, widget.member.id);
                  },
          ),
        ],
      ),
    );
  }
}

class _ChangeShiftForm extends ConsumerStatefulWidget {
  const _ChangeShiftForm({required this.member, required this.assignment});

  final MemberModel member;
  final MemberShiftModel assignment;

  @override
  ConsumerState<_ChangeShiftForm> createState() => _ChangeShiftFormState();
}

class _ChangeShiftFormState extends ConsumerState<_ChangeShiftForm> {
  late Set<String> _shift = {widget.assignment.shift.id};
  late Map<String, String?> _seat = {widget.assignment.shift.id: widget.assignment.seatId};

  @override
  Widget build(BuildContext context) {
    final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
    final others = widget.member.shifts.where((s) => s.id != widget.assignment.id).map((s) => s.shift).toList();
    final chosen = shifts.where((s) => _shift.contains(s.id)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Shift', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: XSizes.sm),
        XShiftChips(
          shifts: shifts,
          selected: _shift,
          held: others,
          single: true,
          onChanged: (ids) => setState(() {
            _shift = ids;
            _seat = {for (final id in ids) id: _seat.values.firstOrNull};
          }),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),
        XShiftSeatPicker(
          shifts: chosen,
          from: widget.assignment.startDate,
          to: widget.assignment.endDate,
          seatByShift: _seat,
          exceptAssignmentIds: {widget.assignment.id},
          onChanged: (value) => setState(() => _seat = value),
        ),
        const SizedBox(height: XSizes.sm),
        Text(
          'Dates and payment stay the same (till ${XHelperFunctions.getFormattedDate(widget.assignment.endDate)}).',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
        XAsyncButton(
          label: 'Save',
          errorTitle: 'Could not change',
          onPressed: () async {
            if (_shift.isEmpty) throw 'Choose a shift.';
            await ref
                .read(memberControllerProvider)
                .changeShift(
                  widget.member.id,
                  widget.assignment.id,
                  shiftId: _shift.first,
                  seatId: _seat[_shift.first],
                );
            XLoaders.successSnackBar(title: 'Shift and seat saved');
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ],
    );
  }
}

class _AddShiftForm extends ConsumerStatefulWidget {
  const _AddShiftForm({required this.member});

  final MemberModel member;

  @override
  ConsumerState<_AddShiftForm> createState() => _AddShiftFormState();
}

class _AddShiftFormState extends ConsumerState<_AddShiftForm> {
  final _formKey = GlobalKey<FormState>();
  Set<String> _shift = {};
  Map<String, String?> _seat = {};
  final _plan = PlanDraft(defaultStart: XHelperFunctions.todayInIndia());

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
    final held = widget.member.activeShifts.map((s) => s.shift).toList();
    final chosen = shifts.where((s) => _shift.contains(s.id)).toList();
    final feePerMonth = chosen.fold<double>(0, (sum, s) => sum + s.defaultFee);

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          XShiftChips(
            shifts: shifts,
            selected: _shift,
            held: held,
            single: true,
            onChanged: (ids) => setState(() {
              _shift = ids;
              _seat = {for (final id in ids) id: null};
              _plan.feeOverride = null;
            }),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
          XPlanFields(
            draft: _plan,
            feePerMonth: feePerMonth,
            canEditFee: library.can(StaffPermission.editFees),
            canEditDates: library.isOwner,
            onChanged: () => setState(() {}),
          ),
          if (library.can(StaffPermission.assignSeats)) ...[
            const SizedBox(height: XSizes.spaceBtwItems),
            XShiftSeatPicker(
              shifts: chosen,
              from: _plan.start,
              to: _plan.end,
              seatByShift: _seat,
              onChanged: (value) => setState(() => _seat = value),
            ),
          ],
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Add shift and collect ${XHelperFunctions.formatRupees(_plan.fee(feePerMonth))}',
            errorTitle: 'Could not add the shift',
            onPressed: () async {
              if (!_formKey.currentState!.validate()) return;
              if (_shift.isEmpty) throw 'Choose a shift.';
              final navigator = Navigator.of(context);
              await ref
                  .read(memberControllerProvider)
                  .addShift(
                    widget.member.id,
                    shiftId: _shift.first,
                    seatId: _seat[_shift.first],
                    plan: _plan.toInput(),
                  );
              XLoaders.successSnackBar(title: 'Shift added');
              await _showPaymentSuccess(ref, navigator, widget.member.id);
            },
          ),
        ],
      ),
    );
  }
}

class _MemberPicker extends ConsumerStatefulWidget {
  const _MemberPicker({required this.title, this.where});

  final String title;
  final bool Function(MemberModel)? where;

  @override
  ConsumerState<_MemberPicker> createState() => _MemberPickerState();
}

class _MemberPickerState extends ConsumerState<_MemberPicker> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(membersProvider);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scrollController) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: XSizes.defaultSpace),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: XSizes.spaceBtwItems),
            TextField(
              autofocus: true,
              onChanged: (value) => setState(() => _search = value),
              decoration: const InputDecoration(prefixIcon: Icon(Iconsax.search_normal), hintText: 'Search members'),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            Expanded(
              child: XAsyncView<List<MemberModel>>(
                value: members,
                builder: (list) {
                  final shown = list.where((m) => (widget.where?.call(m) ?? true) && m.matchesSearch(_search)).toList();
                  if (shown.isEmpty) return const XEmptyState(icon: Iconsax.people, title: 'No members found');
                  return ListView.separated(
                    controller: scrollController,
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
                    itemBuilder: (context, index) =>
                        XMemberTile(member: shown[index], onTap: () => Navigator.pop(context, shown[index])),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
