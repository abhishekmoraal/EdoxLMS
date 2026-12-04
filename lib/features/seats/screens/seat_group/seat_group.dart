import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/seat_controller.dart';
import '../../models/seat_group.dart';
import '../../models/seat_models.dart';
import '../seats/seats.dart';
import '../seats/widgets/seat_card.dart';
import '../seats/widgets/seat_group_widgets.dart';

/// -- One seat group's seats (e.g. Boys-1 to Boys-50) with each seat's status in every shift today, the shift chips
/// at the top, and Add seats / Rename / Delete for the group.
class SeatGroupScreen extends ConsumerWidget {
  const SeatGroupScreen({super.key, required this.name});

  /// The group's prefix (any case).
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final seats = ref.watch(seatsProvider);
    final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
    final allShifts = ref.watch(allShiftsProvider).value ?? const <ShiftModel>[];
    final assignments = ref.watch(assignmentsProvider).value ?? const <SeatAssignment>[];
    final shown = shownShifts(shifts, ref.watch(seatShiftFilterProvider));
    final canEdit = library.canManage;
    final group = XSeatGroups.find(seats.value ?? const [], name);
    final title = group?.name ?? name;

    return Scaffold(
      appBar: XAppBar(
        title: Text(title),
        showBackArrow: true,
        actions: [
          if (canEdit && group != null) ...[
            IconButton(
              key: const ValueKey('group_add_seats'),
              tooltip: 'Add seats to $title',
              onPressed: () => addSeats(context, ref, series: group.name),
              icon: const Icon(Iconsax.add_square),
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Iconsax.more),
              onSelected: (value) async {
                if (value == 'rename') {
                  final renamed = await XSeatGroupActions.rename(context, group, seats.value ?? const []);
                  if (renamed != null && context.mounted) context.replace(XRoutes.seatGroup(renamed));
                } else if (await XSeatGroupActions.delete(context, ref, group) && context.mounted) {
                  context.pop();
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'rename',
                  child: ListTile(leading: Icon(Iconsax.edit), title: Text('Rename')),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Iconsax.trash, color: XColors.error),
                    title: Text('Delete group', style: TextStyle(color: XColors.error)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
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
            if (group == null) {
              return ListView(
                padding: const EdgeInsets.all(XSizes.defaultSpace),
                children: [
                  XEmptyState(
                    icon: Iconsax.element_3,
                    title: 'No seats in $name',
                    subTitle: 'This group was renamed or deleted.',
                    action: SizedBox(
                      width: 220,
                      child: ElevatedButton(
                        onPressed: () => context.go(XRoutes.seats),
                        child: const Text('All groups'),
                      ),
                    ),
                  ),
                ],
              );
            }
            final today = XHelperFunctions.todayInIndia();
            return ListView(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              children: [
                /// Shift filter (with timings)
                XSeatShiftChips(shifts: shifts),
                const SizedBox(height: XSizes.spaceBtwItems),

                /// Stats for this group
                XSeatStats(
                  counts: SeatCounts.of(group.seats, shown: shown, allShifts: allShifts, assignments: assignments),
                  allShifts: shown.length != 1,
                ),
                const SizedBox(height: XSizes.sm),
                Text('${group.name} has ${group.rangesLabel}', style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: XSizes.spaceBtwItems),

                /// Legend
                Wrap(
                  spacing: XSizes.md,
                  runSpacing: XSizes.xs,
                  children: const [
                    XSeatLegend(color: XColors.success, label: 'Free'),
                    XSeatLegend(color: XColors.darkGrey, label: 'Occupied'),
                    XSeatLegend(color: XColors.warning, label: 'Maintenance'),
                    XSeatLegend(color: XColors.primary, label: 'Tap a seat for full details'),
                  ],
                ),
                const SizedBox(height: XSizes.spaceBtwItems),

                /// Seats (cards fill the width: about 230 px each, and at least two per row on phones)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = (constraints.maxWidth / 230).floor().clamp(2, 8);
                    final cardWidth = (constraints.maxWidth - XSizes.sm * (columns - 1)) / columns;
                    return Wrap(
                      spacing: XSizes.sm,
                      runSpacing: XSizes.sm,
                      children: [
                        for (var i = 0; i < group.seats.length; i++)
                          XSeatCard(
                            index: i,
                            width: cardWidth,
                            seat: group.seats[i],
                            shifts: shown,
                            statuses: seatShiftStatuses(
                              seatId: group.seats[i].id,
                              shifts: shown,
                              allShifts: allShifts,
                              assignments: assignments,
                              from: today,
                              to: today,
                            ),
                            onTap: () => context.push(XRoutes.seat(group.seats[i].id)),
                            onMemberTap: (memberId) => context.push(XRoutes.member(memberId)),
                          ),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
