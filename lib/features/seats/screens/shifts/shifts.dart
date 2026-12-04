import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/seat_controller.dart';
import '../../models/seat_models.dart';

/// -- Colour of each shift type in the timeline.
Color shiftColor(ShiftType type) => switch (type) {
  ShiftType.complete => XColors.primary,
  ShiftType.day => XColors.secondary,
  ShiftType.morning => XColors.pending,
  ShiftType.evening => XColors.expired,
  ShiftType.night => XColors.members,
  ShiftType.nightPhase1 => XColors.lockers,
  ShiftType.nightPhase2 => XColors.info,
};

/// -- Settings > Shifts: the 7 fixed shift types in three groups. Turn on the ones you use, rename them, and set
/// timings and fees. Seats are shared only between shifts whose timings don't overlap.
class ShiftsScreen extends ConsumerWidget {
  const ShiftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: const XAppBar(title: Text('Shifts'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(allShiftsProvider.future),
        child: ListView(padding: const EdgeInsets.all(XSizes.defaultSpace), children: const [XShiftSetup()]),
      ),
    );
  }
}

/// -- The shift setup of the open library (timeline and the three groups). Shared by Settings > Shifts and the
/// library setup steps.
class XShiftSetup extends ConsumerWidget {
  const XShiftSetup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shifts = ref.watch(allShiftsProvider);
    final canEdit = ref.watch(currentLibraryProvider)?.canManage ?? false;

    return XAsyncView<List<ShiftModel>>(
      value: shifts,
      onRetry: () => ref.invalidate(allShiftsProvider),
      builder: (list) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Turn on only the shifts you use. Two shifts can share a seat only if their timings do not overlap.',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.spaceBtwItems),

          /// 24-hour timeline
          XShiftTimeline(shifts: list.where((s) => s.enabled).toList()),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Groups
          for (final group in ShiftGroup.values) ...[
            _GroupCard(group: group, shifts: list.where((s) => s.type.group == group).toList(), canEdit: canEdit),
            const SizedBox(height: XSizes.spaceBtwItems),
          ],
        ],
      ),
    );
  }
}

class _GroupCard extends ConsumerWidget {
  const _GroupCard({required this.group, required this.shifts, required this.canEdit});

  final ShiftGroup group;
  final List<ShiftModel> shifts;
  final bool canEdit;

  Future<void> _toggle(BuildContext context, WidgetRef ref, ShiftModel shift, bool on) async {
    if (!on) {
      final assignments = ref.read(assignmentsProvider).value ?? const <SeatAssignment>[];
      final members = assignments.where((a) => a.shiftId == shift.id).map((a) => a.memberName).toSet().toList();
      if (members.isNotEmpty) {
        final ok = await XDialogs.confirm(
          context,
          title: 'Turn off ${shift.name}?',
          message: 'These members will become Unassigned in ${shift.name}. Their plan and payments stay.',
          confirmLabel: 'Turn off',
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final name in members) Text('• $name')],
          ),
        );
        if (!ok) return;
      }
    }
    await xRun(() async {
      final released = await ref.read(seatControllerProvider).setShiftEnabled(shift.id, on);
      XLoaders.successSnackBar(
        title: '${shift.name} turned ${on ? 'on' : 'off'}',
        message: released == 0 ? '' : '$released seat${released == 1 ? '' : 's'} released',
      );
    }, errorTitle: 'Could not change ${shift.name}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return XRoundedContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(group.label, style: textTheme.headlineSmall)),
              if (canEdit)
                TextButton.icon(
                  onPressed: () => XDialogs.sheet(
                    context,
                    title: 'Edit ${group.label} shifts',
                    child: _GroupEditor(group: group),
                  ),
                  icon: const Icon(Iconsax.edit, size: 18),
                  label: const Text('Edit'),
                ),
            ],
          ),
          for (final shift in shifts)
            Padding(
              padding: EdgeInsets.only(left: shift.type.isChild ? XSizes.lg : 0, top: XSizes.xs),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 36,
                    decoration: BoxDecoration(
                      color: shift.enabled ? shiftColor(shift.type) : XColors.grey,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: XSizes.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shift.name == shift.type.defaultName
                              ? shift.name
                              : '${shift.name} (${shift.type.defaultName})',
                          style: textTheme.titleLarge,
                        ),
                        Text(
                          '${shift.timeLabel} · ${XHelperFunctions.formatRupees(shift.defaultFee)}/month',
                          style: textTheme.labelMedium,
                        ),
                      ],
                    ),
                  ),
                  Switch(value: shift.enabled, onChanged: canEdit ? (on) => _toggle(context, ref, shift, on) : null),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// -- Edit a whole group at once (e.g. Day, Morning, Evening), so shortening Day and Evening together works.
class _GroupEditor extends ConsumerStatefulWidget {
  const _GroupEditor({required this.group});

  final ShiftGroup group;

  @override
  ConsumerState<_GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends ConsumerState<_GroupEditor> {
  late final List<ShiftModel> _all = ref.read(allShiftsProvider).value ?? const [];
  late final Map<String, ShiftModel> _edits = {
    for (final s in _all.where((s) => s.type.group == widget.group)) s.id: s,
  };
  late final Map<String, TextEditingController> _names = {
    for (final s in _edits.values) s.id: TextEditingController(text: s.name),
  };
  late final Map<String, TextEditingController> _fees = {
    for (final s in _edits.values) s.id: TextEditingController(text: s.defaultFee.toStringAsFixed(0)),
  };

  @override
  void dispose() {
    for (final c in [..._names.values, ..._fees.values]) {
      c.dispose();
    }
    super.dispose();
  }

  List<ShiftModel> get _edited => [
    for (final s in _edits.values)
      s.copyWith(name: _names[s.id]!.text, defaultFee: double.tryParse(_fees[s.id]!.text) ?? s.defaultFee),
  ];

  @override
  Widget build(BuildContext context) {
    // Instant warning: check the timings with these edits applied to every shift of the library.
    final merged = [for (final s in _all) _edits[s.id] ?? s];
    final error = ShiftRules.timingError(merged);
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final shift in _edits.values) ...[
          Text(shift.type.defaultName, style: textTheme.titleMedium),
          const SizedBox(height: XSizes.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _names[shift.id],
                  decoration: const InputDecoration(labelText: 'Display name'),
                ),
              ),
              const SizedBox(width: XSizes.sm),
              SizedBox(
                width: 130,
                child: TextField(
                  controller: _fees[shift.id],
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: const InputDecoration(prefixText: '₹ ', labelText: 'Fee / month'),
                ),
              ),
            ],
          ),
          const SizedBox(height: XSizes.sm),
          if (shift.type == ShiftType.complete)
            Text('Always 24 hours', style: textTheme.labelMedium)
          else
            Row(
              children: [
                Expanded(
                  child: XTimeField(
                    label: 'From',
                    time: shift.startTime,
                    onChanged: (t) => setState(() => _edits[shift.id] = _edits[shift.id]!.copyWith(startTime: t)),
                  ),
                ),
                const SizedBox(width: XSizes.sm),
                Expanded(
                  child: XTimeField(
                    label: 'To',
                    time: shift.endTime,
                    onChanged: (t) => setState(() => _edits[shift.id] = _edits[shift.id]!.copyWith(endTime: t)),
                  ),
                ),
              ],
            ),
          const SizedBox(height: XSizes.spaceBtwItems),
        ],
        if (error != null) ...[
          XRoundedContainer(
            backgroundColor: XColors.error.withValues(alpha: 0.12),
            child: Row(
              children: [
                const Icon(Iconsax.warning_2, color: XColors.error),
                const SizedBox(width: XSizes.sm),
                Expanded(child: Text(error)),
              ],
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
        ],
        XAsyncButton(
          label: 'Save',
          errorTitle: 'Could not save the shifts',
          onPressed: error != null
              ? null
              : () async {
                  for (final s in _edited) {
                    if (s.name.trim().isEmpty) throw 'Give every shift a name.';
                    if (s.type != ShiftType.complete && s.startTime == s.endTime) {
                      throw '${s.name}: start and end time cannot be the same.';
                    }
                  }
                  await ref.read(seatControllerProvider).saveShifts(_edited);
                  XLoaders.successSnackBar(title: '${widget.group.label} shifts saved');
                  if (context.mounted) Navigator.pop(context);
                },
        ),
      ],
    );
  }
}

/// -- 24-hour bar per enabled shift (night shifts wrap past midnight), so overlaps are easy to see.
class XShiftTimeline extends StatelessWidget {
  const XShiftTimeline({super.key, required this.shifts});

  final List<ShiftModel> shifts;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    if (shifts.isEmpty) {
      return Text('No shifts are on yet.', style: textTheme.labelMedium);
    }
    return XRoundedContainer(
      child: Column(
        children: [
          for (final shift in shifts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(shift.name, style: textTheme.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final width = constraints.maxWidth;
                        final start = XHelperFunctions.timeToMinutes(shift.startTime);
                        final end = XHelperFunctions.timeToMinutes(shift.endTime);
                        final segments = start == end
                            ? [(0, 1440)]
                            : end > start
                            ? [(start, end)]
                            : [(start, 1440), (0, end)];
                        return SizedBox(
                          height: 12,
                          child: Stack(
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: XColors.grey.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                              for (final (from, to) in segments)
                                Positioned(
                                  left: width * from / 1440,
                                  width: width * (to - from) / 1440,
                                  top: 0,
                                  bottom: 0,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: shiftColor(shift.type),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: XSizes.xs),
          Row(
            children: [
              const SizedBox(width: 96),
              // Each label sits at its point of the day (0, 6, 12, 18, 24 h), so narrow phones never overflow.
              Expanded(
                child: SizedBox(
                  height: 16,
                  child: Stack(
                    children: [
                      for (final (i, h) in const ['12 AM', '6 AM', '12 PM', '6 PM', '12 AM'].indexed)
                        Align(
                          alignment: Alignment(-1 + i * 0.5, 0),
                          child: Text(h, maxLines: 1, style: textTheme.labelSmall),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
