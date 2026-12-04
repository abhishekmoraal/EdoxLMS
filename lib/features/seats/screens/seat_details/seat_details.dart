import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/seat_controller.dart';
import '../../models/seat_models.dart';
import '../seats/widgets/seat_card.dart';

/// -- Complete details of one seat: who sits here in each shift today, every member booked on it
/// (current, upcoming and expired), and maintenance / delete for the owner.
class SeatDetailsScreen extends ConsumerWidget {
  const SeatDetailsScreen({super.key, required this.seatId});

  final String seatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seats = ref.watch(seatsProvider);
    return XAsyncView<List<SeatModel>>(
      value: seats,
      onRetry: () => ref.invalidate(seatsProvider),
      builder: (list) {
        final seat = list.where((s) => s.id == seatId).firstOrNull;
        if (seat == null) {
          return const Scaffold(
            appBar: XAppBar(showBackArrow: true),
            body: XEmptyState(icon: Iconsax.element_3, title: 'Seat not found', subTitle: 'It may have been deleted.'),
          );
        }
        return _SeatDetails(seat: seat);
      },
    );
  }
}

class _SeatDetails extends ConsumerWidget {
  const _SeatDetails({required this.seat});

  final SeatModel seat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
    final allShifts = ref.watch(allShiftsProvider).value ?? const <ShiftModel>[];
    final assignments = ref.watch(assignmentsProvider).value ?? const <SeatAssignment>[];
    final textTheme = Theme.of(context).textTheme;
    final shiftById = {for (final s in allShifts) s.id: s};
    final today = XHelperFunctions.todayInIndia();
    final canEdit = library.canManage;

    // Today, shift by shift: Booked (that exact shift), Not valid (overlaps a booked shift) or Free.
    final rows = [...shifts]..sort((a, b) => a.type.index.compareTo(b.type.index));
    final statuses = seatShiftStatuses(
      seatId: seat.id,
      shifts: rows,
      allShifts: allShifts,
      assignments: assignments,
      from: today,
      to: today,
    );
    final freeCount = rows.where((s) => statuses[s.id]?.isFree ?? true).length;
    final onSeat = assignments.where((a) => a.seatId == seat.id).toList()
      ..sort((a, b) => b.endDate.compareTo(a.endDate));

    final statusColor = seat.underMaintenance
        ? XColors.warning
        : freeCount == 0 && shifts.isNotEmpty
        ? XColors.darkGrey
        : XColors.success;

    return Scaffold(
      appBar: XAppBar(title: Text('Seat ${seat.label}'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(seatsProvider);
          return ref.refresh(assignmentsProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          children: [
            /// Summary
            XRoundedContainer(
              backgroundColor: statusColor.withValues(alpha: 0.12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: statusColor,
                    child: Text(
                      seat.label,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                  const SizedBox(width: XSizes.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          seat.underMaintenance
                              ? 'Under maintenance'
                              : freeCount == shifts.length
                              ? 'Free in every shift'
                              : freeCount == 0
                              ? 'Full today'
                              : 'Free in $freeCount of ${shifts.length} shifts',
                          style: textTheme.headlineSmall,
                        ),
                        Text(
                          '${onSeat.where((a) => !a.endDate.isBefore(today)).length} current or upcoming booking(s)',
                          style: textTheme.labelMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            /// Today, shift by shift
            const XSectionHeading(title: 'Today', showActionButton: false),
            const SizedBox(height: XSizes.sm),
            if (shifts.isEmpty) Text('No shifts are turned on.', style: textTheme.labelMedium),
            for (final shift in rows) ...[
              _ShiftRow(
                shift: shift,
                status: statuses[shift.id] ?? const SeatShiftStatus(SeatShiftState.free),
                maintenance: seat.underMaintenance,
              ),
              const SizedBox(height: XSizes.sm),
            ],
            const SizedBox(height: XSizes.spaceBtwSections),

            /// Every booking on this seat
            const XSectionHeading(title: 'All bookings on this seat', showActionButton: false),
            if (onSeat.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: XSizes.sm),
                child: Text('Nobody has booked this seat.', style: textTheme.labelMedium),
              ),
            for (final a in onSeat)
              Builder(
                builder: (context) {
                  final status = a.endDate.isBefore(today)
                      ? ('Expired', XColors.error)
                      : a.startDate.isAfter(today)
                      ? ('Starts ${XHelperFunctions.getFormattedDate(a.startDate)}', XColors.info)
                      : ('Active', XColors.success);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: XColors.primary.withValues(alpha: 0.15),
                      child: Text(
                        a.memberName.isEmpty ? '?' : a.memberName[0].toUpperCase(),
                        style: const TextStyle(color: XColors.primary, fontWeight: FontWeight.bold),
                      ),
                    ),
                    title: Text(a.memberName),
                    subtitle: Text(
                      '${shiftById[a.shiftId]?.name ?? 'Shift'} · ${XHelperFunctions.getFormattedDate(a.startDate)} - '
                      '${XHelperFunctions.getFormattedDate(a.endDate)}',
                    ),
                    trailing: XStatusChip(label: status.$1, color: status.$2),
                    onTap: () => context.push(XRoutes.member(a.memberId)),
                  );
                },
              ),

            /// Owner actions
            if (canEdit) ...[
              const SizedBox(height: XSizes.spaceBtwSections),
              const XSectionHeading(title: 'Seat settings', showActionButton: false),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: seat.underMaintenance,
                title: const Text('Under maintenance'),
                subtitle: const Text('The seat cannot be assigned in any shift'),
                onChanged: (value) => xRun(
                  () => ref.read(seatControllerProvider).setMaintenance(seat.id, value),
                  errorTitle: 'Could not change',
                ),
              ),
              const SizedBox(height: XSizes.spaceBtwItems),
              XAsyncButton(
                label: 'Delete seat',
                icon: Iconsax.trash,
                outlined: true,
                errorTitle: 'Could not delete the seat',
                onPressed: () async {
                  final ok = await XDialogs.confirm(
                    context,
                    title: 'Delete seat ${seat.label}?',
                    message: onSeat.isEmpty
                        ? 'No member sits here. The seat moves to the Bin for 1 month.'
                        : 'These members will become unassigned (no seat):',
                    content: onSeat.isEmpty
                        ? null
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final a in onSeat) Text('• ${a.memberName} (${shiftById[a.shiftId]?.name ?? ''})'),
                            ],
                          ),
                  );
                  if (!ok) return;
                  final unassigned = await ref.read(seatControllerProvider).deleteSeat(seat.id);
                  XLoaders.successSnackBar(
                    title: 'Seat ${seat.label} deleted',
                    message: unassigned == 0 ? '' : '$unassigned member shift${unassigned == 1 ? '' : 's'} unassigned',
                  );
                  if (context.mounted) context.pop();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// -- One shift today: Booked (the member who booked this shift, with plan dates and contact), Not valid (overlaps
/// a booked shift; no name), Free, or maintenance.
class _ShiftRow extends StatelessWidget {
  const _ShiftRow({required this.shift, required this.status, required this.maintenance});

  final ShiftModel shift;
  final SeatShiftStatus status;
  final bool maintenance;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final h = maintenance ? null : status.booking;
    final color = maintenance ? XColors.warning : seatShiftColor(status.state);
    final daysLeft = h?.endDate.difference(XHelperFunctions.todayInIndia()).inDays;

    return InkWell(
      onTap: h == null ? null : () => context.push(XRoutes.member(h.memberId)),
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        showBorder: true,
        borderColor: color,
        child: Row(
          children: [
            Container(width: 4, height: 44, color: color),
            const SizedBox(width: XSizes.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${shift.name} · ${shift.timeLabel}', style: textTheme.labelMedium),
                  Text(
                    maintenance
                        ? 'Under maintenance'
                        : switch (status.state) {
                            SeatShiftState.booked => h!.memberName,
                            SeatShiftState.notValid => 'Not valid',
                            SeatShiftState.free => 'Free',
                          },
                    style: textTheme.titleLarge!.copyWith(color: h == null ? color : null),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (h != null)
                    Text(
                      '${XHelperFunctions.getFormattedDate(h.startDate)} - ${XHelperFunctions.getFormattedDate(h.endDate)}'
                      ' · ${daysLeft == 0 ? 'last day' : '$daysLeft days left'}',
                      style: textTheme.labelMedium,
                    ),
                ],
              ),
            ),
            if (h?.memberMobile != null) ...[
              IconButton(
                tooltip: 'Call',
                onPressed: () => XLauncher.call(h!.memberMobile!),
                icon: const Icon(Iconsax.call),
              ),
              IconButton(
                tooltip: 'WhatsApp',
                onPressed: () => XLauncher.whatsApp(h!.memberMobile!, ''),
                icon: const Icon(Iconsax.message),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
