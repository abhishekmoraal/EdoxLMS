import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/exceptions/exception_handler.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../../utils/validators/validation.dart';
import '../../../controllers/seat_controller.dart';
import '../../../models/seat_group.dart';
import '../../../models/seat_models.dart';

enum _Mode { range, single }

/// -- Add seats to a group: a range (Boys, 1 to 50 adds Boys-1 to Boys-50) or one seat (Boys, 51 adds Boys-51).
/// A new prefix makes a new group; an existing one (any case) joins it. Seats that already exist are refused with
/// their numbers, here and on the server. With [fixedSeries] (opened inside a group) the prefix cannot change.
/// [onSeatLimit] gets the seat count the library would have when the plan's seat limit is reached.
class XAddSeatsForm extends ConsumerStatefulWidget {
  const XAddSeatsForm({super.key, required this.onSeatLimit, this.fixedSeries});

  final Future<void> Function(int seatsNeeded) onSeatLimit;
  final String? fixedSeries;

  @override
  ConsumerState<XAddSeatsForm> createState() => _XAddSeatsFormState();
}

class _XAddSeatsFormState extends ConsumerState<XAddSeatsForm> {
  final _formKey = GlobalKey<FormState>();
  _Mode _mode = _Mode.range;
  late final _series = TextEditingController(text: widget.fixedSeries ?? 'A');
  final _from = TextEditingController();
  final _to = TextEditingController();
  final _number = TextEditingController();

  /// The library's seats (watched in build), for the group's numbers.
  List<SeatModel> _seats = const [];

  /// The prefix the next numbers were filled for (so they are filled again only when the group changes).
  String? _filledFor;

  String get _typed => _series.text.trim();
  SeatGroup? get _group => XSeatGroups.find(_seats, _typed);
  String get _name => XSeatGroups.storedName(_seats, _typed);

  @override
  void initState() {
    super.initState();
    _seats = ref.read(seatsProvider).value ?? const [];
    _fillNext();
  }

  @override
  void dispose() {
    for (final c in [_series, _from, _to, _number]) {
      c.dispose();
    }
    super.dispose();
  }

  /// From, To and the single number start after the group's highest seat.
  void _fillNext({bool force = false}) {
    final key = _typed.toLowerCase();
    if (!force && _filledFor == key) return;
    _filledFor = key;
    final next = _group?.nextNumber ?? 1;
    _from.text = '$next';
    _to.text = '${next + 9}';
    _number.text = '$next';
  }

  /// One seat: from = to = the number.
  (int, int) get _range => _mode == _Mode.single
      ? (int.parse(_number.text), int.parse(_number.text))
      : (int.parse(_from.text), int.parse(_to.text));

  Future<void> _add() async {
    if (!_formKey.currentState!.validate()) return;
    final navigator = Navigator.of(context);
    final (from, to) = _range;
    final name = _name;
    try {
      final added = await ref.read(seatControllerProvider).addSeats(name, from, to);
      XLoaders.successSnackBar(
        title: _mode == _Mode.single
            ? 'Seat ${XSeatGroups.label(name, from)} added'
            : '$added seat${added == 1 ? '' : 's'} added to $name',
      );
      if (navigator.mounted) navigator.pop();
    } catch (e) {
      if (!XExceptionHandler.isSeatLimit(e)) rethrow;
      final needed = _seats.where((s) => s.deletedAt == null).length + (to - from + 1);
      if (navigator.mounted) navigator.pop();
      await widget.onSeatLimit(needed);
    }
  }

  /// Range: valid numbers, To after From, at most 500, and none already in the group.
  String? _validateRange() {
    final from = int.tryParse(_from.text), to = int.tryParse(_to.text);
    if (from == null || to == null) return null; // the field validators say it
    if (to < from) return 'To must be $from or more.';
    if (to - from >= 500) return 'Add at most 500 seats at once.';
    final taken = XSeatGroups.taken(_group, from, to);
    return taken.isEmpty ? null : XSeatGroups.existsMessage(_name, taken);
  }

  @override
  Widget build(BuildContext context) {
    // Seats that load after the sheet opened: fill the next numbers for them.
    ref.listen(seatsProvider, (previous, next) {
      if (previous?.hasValue != true && next.hasValue) {
        _seats = next.value!;
        setState(() => _fillNext(force: true));
      }
    });
    _seats = ref.watch(seatsProvider).value ?? const [];
    final textTheme = Theme.of(context).textTheme;
    final single = _mode == _Mode.single;
    final group = _group;
    final validPrefix = XSeatGroups.prefixError(_typed) == null;
    final from = int.tryParse(_from.text), to = int.tryParse(_to.text), number = int.tryParse(_number.text);

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          /// Prefix
          if (widget.fixedSeries == null) ...[
            TextFormField(
              key: const ValueKey('seat_prefix'),
              controller: _series,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
                LengthLimitingTextInputFormatter(5),
              ],
              onChanged: (_) => setState(_fillNext),
              validator: XSeatGroups.prefixError,
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.text),
                labelText: 'Seat prefix',
                hintText: 'A, B, Boys, Girls',
              ),
            ),
            const SizedBox(height: XSizes.sm),
          ],

          /// What the group has
          if (validPrefix)
            Text(
              group == null
                  ? 'New group $_name. Seats will be ${XSeatGroups.label(_name, 1)}, ${XSeatGroups.label(_name, 2)} ...'
                  : '${group.name} has ${group.rangesLabel}',
              key: const ValueKey('group_has'),
              style: textTheme.labelLarge!.apply(color: group == null ? XColors.darkGrey : XColors.primary),
            ),
          const SizedBox(height: XSizes.spaceBtwItems),

          /// Range or one seat
          SegmentedButton<_Mode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _Mode.range, label: Text('Range'), icon: Icon(Iconsax.element_3)),
              ButtonSegment(value: _Mode.single, label: Text('One seat'), icon: Icon(Iconsax.element_equal)),
            ],
            selected: {_mode},
            onSelectionChanged: (selection) => setState(() => _mode = selection.first),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),

          if (single) ...[
            TextFormField(
              key: const ValueKey('seat_number'),
              controller: _number,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              validator: (v) =>
                  XValidator.validateInt('Seat number', v, 1, 9999) ??
                  ((group?.has(int.parse(v!)) ?? false) ? XSeatGroups.existsMessage(_name, [int.parse(v!)]) : null),
              decoration: InputDecoration(
                prefixIcon: const Icon(Iconsax.hashtag),
                labelText: 'Seat number',
                helperText: number == null || !validPrefix ? null : 'Adds seat ${XSeatGroups.label(_name, number)}',
              ),
            ),

            /// Missing numbers (tap to fill)
            if (group != null && group.missing.isNotEmpty) ...[
              const SizedBox(height: XSizes.spaceBtwItems),
              Text('Missing numbers in ${group.name}', style: textTheme.labelMedium),
              const SizedBox(height: XSizes.xs),
              Wrap(
                spacing: XSizes.xs,
                runSpacing: XSizes.xs,
                children: [
                  for (final n in group.missing.take(30))
                    ActionChip(
                      key: ValueKey('missing_$n'),
                      label: Text('$n'),
                      onPressed: () => setState(() => _number.text = '$n'),
                    ),
                  if (group.missing.length > 30)
                    Chip(label: Text('+${group.missing.length - 30} more', style: textTheme.labelSmall)),
                ],
              ),
            ],
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    key: const ValueKey('seat_from'),
                    controller: _from,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() {}),
                    validator: (v) => XValidator.validateInt('From', v, 1, 9999),
                    decoration: const InputDecoration(labelText: 'From'),
                  ),
                ),
                const SizedBox(width: XSizes.sm),
                Expanded(
                  child: TextFormField(
                    key: const ValueKey('seat_to'),
                    controller: _to,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() {}),
                    validator: (v) => XValidator.validateInt('To', v, 1, 9999) ?? _validateRange(),
                    decoration: const InputDecoration(labelText: 'To'),
                  ),
                ),
              ],
            ),
            if (from != null && to != null && to >= from && validPrefix) ...[
              const SizedBox(height: XSizes.sm),
              Text(
                'Adds ${to - from + 1} seat${to == from ? '' : 's'}: '
                '${XSeatGroups.label(_name, from)}${to == from ? '' : ' to ${XSeatGroups.label(_name, to)}'}',
                style: textTheme.labelMedium,
              ),
            ],
          ],
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(label: single ? 'Add seat' : 'Add seats', onPressed: _add),
        ],
      ),
    );
  }
}
