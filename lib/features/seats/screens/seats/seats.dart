import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/seat_controller.dart';
import '../../models/seat_group.dart';
import '../../models/seat_models.dart';
import '../../../subscription/screens/widgets/seat_limit_dialog.dart';
import 'widgets/add_seats_form.dart';
import 'widgets/seat_group_widgets.dart';

/// -- Seat groups: one card per prefix (A, B, Boys, Girls) with its total, free (for the chosen shift), occupied
/// and maintenance seats. Tapping a card opens that group's seats.
class SeatsScreen extends ConsumerWidget {
  const SeatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final seats = ref.watch(seatsProvider);
    final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
    final allShifts = ref.watch(allShiftsProvider).value ?? const <ShiftModel>[];
    final assignments = ref.watch(assignmentsProvider).value ?? const <SeatAssignment>[];
    final shown = shownShifts(shifts, ref.watch(seatShiftFilterProvider));
    final canEdit = library.canManage;

    return Scaffold(
      appBar: XAppBar(title: const Text('Seats'), showBackArrow: true),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              key: const ValueKey('add_seats'),
              onPressed: () => addSeats(context, ref),
              icon: const Icon(Iconsax.add),
              label: const Text('Add seats'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(assignmentsProvider);
          ref.invalidate(allShiftsProvider);
          return ref.refresh(seatsProvider.future);
        },
        child: XAsyncView<List<SeatModel>>(
          value: seats,
          onRetry: () => ref.invalidate(seatsProvider),
          builder: (list) {
            final groups = XSeatGroups.groupsOf(list);
            SeatCounts countsOf(List<SeatModel> s) =>
                SeatCounts.of(s, shown: shown, allShifts: allShifts, assignments: assignments);
            return ListView(
              padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.defaultSpace, XSizes.defaultSpace, 96),
              children: [
                /// Shift filter
                XSeatShiftChips(shifts: shifts),
                const SizedBox(height: XSizes.spaceBtwItems),

                /// Stats for every group
                XSeatStats(counts: countsOf(list), allShifts: shown.length != 1),
                if (library.seatLimit != null) ...[
                  const SizedBox(height: XSizes.sm),
                  Text(
                    '${list.length} of ${library.seatLimit} seats in your plan',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
                const SizedBox(height: XSizes.spaceBtwSections),

                if (groups.isEmpty)
                  XEmptyState(
                    icon: Iconsax.element_3,
                    title: 'No seats yet',
                    subTitle: canEdit ? 'Add seats with a prefix, e.g. A 1 to 10 or Boys 1 to 50.' : null,
                    action: canEdit
                        ? SizedBox(
                            width: 220,
                            child: ElevatedButton(
                              onPressed: () => addSeats(context, ref),
                              child: const Text('Add seats'),
                            ),
                          )
                        : null,
                  )
                else ...[
                  Text('Seat groups', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: XSizes.sm),

                  /// Group cards (two in a row on phones)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = (constraints.maxWidth / 300).floor().clamp(1, 4);
                      final width = (constraints.maxWidth - XSizes.sm * (columns - 1)) / columns;
                      return Wrap(
                        spacing: XSizes.sm,
                        runSpacing: XSizes.sm,
                        children: [
                          for (final group in groups)
                            SizedBox(
                              width: width,
                              child: XSeatGroupCard(
                                group: group,
                                counts: countsOf(group.seats),
                                onTap: () => context.push(XRoutes.seatGroup(group.name)),
                                onRename: canEdit ? () => XSeatGroupActions.rename(context, group, list) : null,
                                onDelete: canEdit ? () => XSeatGroupActions.delete(context, ref, group) : null,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// -- Add seats: a new group or more seats in one ([series] fixes the prefix, inside a group).
Future<void> addSeats(BuildContext context, WidgetRef ref, {String? series}) {
  return XDialogs.sheet(
    context,
    title: series == null ? 'Add seats' : 'Add seats to $series',
    child: XAddSeatsForm(
      fixedSeries: series,
      onSeatLimit: (needed) => XSeatLimitDialog.show(context, ref, seatsAfter: needed),
    ),
  );
}

class XSeatLegend extends StatelessWidget {
  const XSeatLegend({super.key, required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    // Text.rich so a long label wraps on narrow phones.
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(right: XSizes.xs),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
            ),
          ),
          TextSpan(text: label),
        ],
      ),
      style: Theme.of(context).textTheme.labelMedium,
    );
  }
}

/// -- Short shift name for the seat cards: "Morning" -> "M", "Night Phase 1" -> "NP1".
String shiftShortName(ShiftModel shift) => switch (shift.type) {
  ShiftType.complete => 'C',
  ShiftType.day => 'D',
  ShiftType.morning => 'M',
  ShiftType.evening => 'E',
  ShiftType.night => 'N',
  ShiftType.nightPhase1 => 'N1',
  ShiftType.nightPhase2 => 'N2',
};
