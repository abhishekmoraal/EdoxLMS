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
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../attendance/controllers/attendance_controller.dart';
import '../../../attendance/models/attendance_models.dart';
import '../../../attendance/screens/widgets/attendance_calendar.dart';
import '../../../biometric/screens/widgets/member_biometric_card.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../library/models/library_model.dart';
import '../../controllers/invoice_controller.dart';
import '../../controllers/member_controller.dart';
import '../../models/invoice_model.dart';
import '../../models/member_model.dart';
import '../invoices/widgets/invoice_card.dart';
import '../invoices/widgets/invoice_sheets.dart';
import '../members/widgets/member_card.dart';
import '../members/widgets/member_tile.dart';
import 'widgets/member_sheets.dart';

/// -- Full member details, actions, payments and history timeline.
class MemberDetailsScreen extends ConsumerWidget {
  const MemberDetailsScreen({super.key, required this.memberId});

  final String memberId;

  /// Reminder text for WhatsApp: library name, member name, seat and days left (for one shift).
  static String reminderMessage(LibraryModel library, MemberModel member, MemberShiftModel shift) {
    final days = shift.daysLeft;
    final end = XHelperFunctions.getFormattedDate(shift.endDate);
    final when = days < 0
        ? 'expired on $end'
        : days == 0
        ? 'ends today'
        : 'ends in $days day${days == 1 ? '' : 's'} ($end)';
    return 'Hello ${member.fullName}, your ${shift.shift.name} plan at ${library.name}'
        '${shift.seatLabel != null ? ' (seat ${shift.seatLabel})' : ''} $when. Please renew to keep your seat. Thank you!';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member = ref.watch(memberProvider(memberId));
    final library = ref.watch(currentLibraryProvider)!;

    return XAsyncView<MemberModel>(
      value: member,
      onRetry: () => ref.invalidate(memberProvider(memberId)),
      builder: (m) => Scaffold(
        appBar: XAppBar(
          title: Text(m.fullName),
          showBackArrow: true,
          actions: [
            IconButton(
              tooltip: 'WhatsApp',
              onPressed: () => XLauncher.whatsApp(m.mobile, ''),
              icon: const Icon(Iconsax.message),
            ),
            IconButton(tooltip: 'Call', onPressed: () => XLauncher.call(m.mobile), icon: const Icon(Iconsax.call)),
            if (library.can(StaffPermission.editMembers))
              IconButton(
                tooltip: 'Edit details',
                onPressed: () => context.push(XRoutes.memberEdit(m.id)),
                icon: const Icon(Iconsax.edit),
              ),
            // Move to the Bin (restorable for a month): owner, or staff with "Delete members".
            if (library.can(StaffPermission.deleteMembers) && m.deletedAt == null)
              IconButton(
                key: const ValueKey('member_details_delete'),
                tooltip: 'Move to Bin',
                onPressed: () async {
                  if (await XMemberDelete.run(context, ref, m) && context.mounted) context.pop();
                },
                icon: const Icon(Iconsax.trash, color: XColors.error),
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: () {
            ref.invalidate(memberPaymentsProvider(memberId));
            ref.invalidate(memberHistoryProvider(memberId));
            ref.invalidate(memberInvoicesProvider(memberId));
            ref.invalidate(memberAttendanceProvider);
            ref.invalidate(attendanceDeviceProvider(memberId));
            return ref.refresh(memberProvider(memberId).future);
          },
          child: ListView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            children: [
              /// Shifts (each with its own seat and dates)
              XSectionHeading(
                title: 'Shifts',
                buttonTitle: 'Add shift',
                showActionButton: library.can(StaffPermission.collectFees),
                onPressed: () => XMemberSheets.addShift(context, m),
              ),
              const SizedBox(height: XSizes.sm),
              if (m.shifts.isEmpty) Text('No shift. Use "Add shift".', style: Theme.of(context).textTheme.labelMedium),
              for (final shift in m.shifts) ...[
                _ShiftCard(member: m, assignment: shift),
                const SizedBox(height: XSizes.sm),
              ],
              if (library.can(StaffPermission.collectFees) && m.shifts.isNotEmpty) ...[
                const SizedBox(height: XSizes.sm),
                XAsyncButton(
                  label: m.shifts.length > 1 ? 'Renew shifts / collect fee' : 'Renew plan / collect fee',
                  icon: Iconsax.money_recive,
                  onPressed: () => XMemberSheets.renew(context, m),
                ),
              ],
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Details
              const XSectionHeading(title: 'Details', showActionButton: false),
              XInfoRow(label: 'Mobile', value: XHelperFunctions.formatPhone(m.mobile), icon: Iconsax.mobile),
              XInfoRow(
                label: 'Alternate',
                value: m.altMobile == null ? null : XHelperFunctions.formatPhone(m.altMobile!),
                icon: Iconsax.call,
              ),
              XInfoRow(label: 'Gender', value: m.gender.label, icon: Iconsax.user),
              XInfoRow(label: 'Email', value: m.email, icon: Iconsax.direct_right),
              XInfoRow(label: 'Address', value: m.address, icon: Iconsax.location),
              XInfoRow(
                label: 'Aadhaar',
                value: m.aadhaar == null ? null : 'XXXX XXXX ${m.aadhaar!.substring(m.aadhaar!.length - 4)}',
                icon: Iconsax.personalcard,
              ),
              XInfoRow(label: 'Locker', value: m.lockerLabel, icon: Iconsax.lock_1),
              XInfoRow(label: 'Joined', value: XHelperFunctions.formatDateTime(m.createdAt), icon: Iconsax.calendar_1),
              XInfoRow(label: 'Notes', value: m.notes, icon: Iconsax.note),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Biometric machine (only when the library uses one)
              XMemberBiometricCard(memberId: m.id, canEdit: library.can(StaffPermission.editMembers)),

              /// Attendance (green = present; tap a day for in / out times)
              const XSectionHeading(title: 'Attendance', showActionButton: false),
              const SizedBox(height: XSizes.sm),
              XAttendanceCalendar(memberId: memberId),
              const SizedBox(height: XSizes.sm),
              _AttendancePhone(memberId: memberId, canReset: library.can(StaffPermission.editMembers)),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Invoices (one per payment, newest first; kept from the payment time, also for expired members)
              const XSectionHeading(title: 'Invoices', showActionButton: false),
              const SizedBox(height: XSizes.sm),
              _Invoices(memberId: memberId),
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Payments
              if (library.can(StaffPermission.collectFees) ||
                  library.can(StaffPermission.viewInsights) ||
                  library.isReadOnly) ...[
                const XSectionHeading(title: 'Payments', showActionButton: false),
                _Payments(memberId: memberId),
                const SizedBox(height: XSizes.spaceBtwSections),
              ],

              /// History
              const XSectionHeading(title: 'History', showActionButton: false),
              _History(memberId: memberId),
            ],
          ),
        ),
      ),
    );
  }
}

/// -- One shift of the member: status, dates, seat, and what can be done with it.
class _ShiftCard extends ConsumerWidget {
  const _ShiftCard({required this.member, required this.assignment});

  final MemberModel member;
  final MemberShiftModel assignment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final textTheme = Theme.of(context).textTheme;
    final a = assignment;
    final color = memberStatusColor(a.status);
    final days = a.daysLeft;

    Future<void> onAction(String action) async {
      switch (action) {
        case 'renew':
          await XMemberSheets.renew(context, member, only: {a.id});
        case 'change':
          await XMemberSheets.changeShift(context, member, a);
        case 'unseat':
          final ok = await XDialogs.confirm(
            context,
            title: 'Remove from seat ${a.seatLabel}?',
            message: '${member.fullName} stays in ${a.shift.name} without a seat (Unassigned). The plan stays.',
            confirmLabel: 'Remove',
          );
          if (ok) {
            await xRun(
              () => ref.read(memberControllerProvider).changeShift(member.id, a.id, shiftId: a.shift.id),
              errorTitle: 'Could not remove the seat',
            );
          }
        case 'stop':
          final ok = await XDialogs.confirm(
            context,
            title: 'Stop ${a.shift.name} for ${member.fullName}?',
            message: 'The plan of this shift ends now and its seat becomes free. The member and their payments stay.',
            confirmLabel: 'Stop shift',
          );
          if (ok) {
            await xRun(
              () => ref.read(memberControllerProvider).removeShift(member.id, a.id),
              errorTitle: 'Could not stop',
            );
          }
        case 'remind':
          await XLauncher.whatsApp(member.mobile, MemberDetailsScreen.reminderMessage(library, member, a));
      }
    }

    return XRoundedContainer(
      backgroundColor: color.withValues(alpha: 0.10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Iconsax.timer_1, size: 18),
              const SizedBox(width: XSizes.xs),
              Expanded(
                child: Text(
                  '${a.shift.name} · ${a.shift.timeLabel}${a.shift.enabled ? '' : ' (turned off)'}',
                  style: textTheme.titleLarge,
                ),
              ),
              XStatusChip(label: a.status.label, color: color),
              if (!library.isReadOnly)
                PopupMenuButton<String>(
                  onSelected: onAction,
                  itemBuilder: (_) => [
                    if (library.can(StaffPermission.collectFees))
                      const PopupMenuItem(value: 'renew', child: Text('Renew this shift')),
                    if (library.can(StaffPermission.assignSeats)) ...[
                      const PopupMenuItem(value: 'change', child: Text('Change seat / shift')),
                      if (a.hasSeat) const PopupMenuItem(value: 'unseat', child: Text('Remove from seat')),
                      const PopupMenuItem(value: 'stop', child: Text('Stop this shift')),
                    ],
                    if (library.can(StaffPermission.sendAnnouncements))
                      const PopupMenuItem(value: 'remind', child: Text('Send reminder on WhatsApp')),
                  ],
                ),
            ],
          ),
          const SizedBox(height: XSizes.xs),
          Text(
            days < 0
                ? 'Expired ${-days} day${days == -1 ? '' : 's'} ago'
                : days == 0
                ? 'Last day today'
                : '$days day${days == 1 ? '' : 's'} left',
            style: textTheme.headlineSmall,
          ),
          Text(
            '${XHelperFunctions.getFormattedDate(a.startDate)} - ${XHelperFunctions.getFormattedDate(a.endDate)}'
            '${a.planLabel != null ? ' · ${a.planLabel}' : ''}',
            style: textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.sm),
          _Fact(icon: Iconsax.element_3, text: a.seatLabel == null ? 'No seat (Unassigned)' : 'Seat ${a.seatLabel}'),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16),
        const SizedBox(width: 4),
        Text(text, style: Theme.of(context).textTheme.bodyLarge),
      ],
    );
  }
}

class _Payments extends ConsumerWidget {
  const _Payments({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return XAsyncView<List<PaymentModel>>(
      value: ref.watch(memberPaymentsProvider(memberId)),
      builder: (payments) => Column(
        children: [
          if (payments.isEmpty) const Padding(padding: EdgeInsets.all(XSizes.sm), child: Text('No payments.')),
          for (final p in payments)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Iconsax.receipt_2, color: XColors.revenue),
              title: Text('${XHelperFunctions.formatRupees(p.amount)} · ${p.method.label}'),
              subtitle: Text(
                '${p.kind == 'new' ? 'Admission' : 'Renewal'}: ${XHelperFunctions.getFormattedDate(p.periodStart)} - '
                '${XHelperFunctions.getFormattedDate(p.periodEnd)}\n'
                'Collected by ${p.collectedByName ?? '—'} on ${XHelperFunctions.formatDateTime(p.paidAt)}',
              ),
              isThreeLine: true,
            ),
        ],
      ),
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.memberId});

  final String memberId;

  /// The invoice of a payment entry: both are written in the same transaction, so they have the same time.
  static InvoiceModel? _invoiceOf(MemberEventModel event, List<InvoiceModel> invoices) {
    if (!const {'payment', 'renewal', 'shift_added'}.contains(event.kind)) return null;
    for (final invoice in invoices) {
      if (invoice.invoiceDate.isAtSameMomentAs(event.createdAt)) return invoice;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final invoices = ref.watch(memberInvoicesProvider(memberId)).value ?? const <InvoiceModel>[];
    return XAsyncView<List<MemberEventModel>>(
      value: ref.watch(memberHistoryProvider(memberId)),
      builder: (events) => Column(
        children: [
          for (var i = 0; i < events.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  /// Timeline dot and line
                  Column(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        margin: const EdgeInsets.only(top: 4),
                        decoration: const BoxDecoration(color: XColors.primary, shape: BoxShape.circle),
                      ),
                      if (i < events.length - 1)
                        Expanded(child: Container(width: 2, color: XColors.primary.withValues(alpha: 0.3))),
                    ],
                  ),
                  const SizedBox(width: XSizes.md),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: XSizes.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(events[i].title, style: textTheme.titleMedium),
                          Text(
                            '${XHelperFunctions.formatDateTime(events[i].createdAt)}'
                            '${events[i].actorName != null ? ' · by ${events[i].actorName}' : ''}',
                            style: textTheme.labelMedium,
                          ),
                          if (_invoiceOf(events[i], invoices) case final invoice?)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => XInvoiceSheets.view(context, invoice),
                              icon: const Icon(Iconsax.receipt_2, size: 16),
                              label: const Text('View Invoice'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// -- The member's invoices, newest first. A new one shows as soon as a payment is saved.
class _Invoices extends ConsumerWidget {
  const _Invoices({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return XAsyncView<List<InvoiceModel>>(
      value: ref.watch(memberInvoicesProvider(memberId)),
      onRetry: () => ref.invalidate(memberInvoicesProvider(memberId)),
      builder: (invoices) => Column(
        children: [
          if (invoices.isEmpty) const Padding(padding: EdgeInsets.all(XSizes.sm), child: Text('No invoices.')),
          for (final invoice in invoices) ...[XInvoiceCard(invoice: invoice), const SizedBox(height: XSizes.sm)],
        ],
      ),
    );
  }
}

/// -- The phone registered for QR attendance (one per member). A new phone needs a reset here first.
class _AttendancePhone extends ConsumerWidget {
  const _AttendancePhone({required this.memberId, required this.canReset});

  final String memberId;
  final bool canReset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(attendanceDeviceProvider(memberId)).value;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        const Icon(Iconsax.mobile, size: 20),
        const SizedBox(width: XSizes.sm),
        Expanded(
          child: Text(
            device == null
                ? 'QR attendance phone: not registered yet (the first scan registers it)'
                : 'QR attendance phone: ${device.model ?? 'registered'} · since '
                      '${XHelperFunctions.getFormattedDate(XHelperFunctions.toIndiaTime(device.boundAt))}',
            style: textTheme.labelMedium,
          ),
        ),
        if (device != null && canReset)
          TextButton(
            key: const ValueKey('reset_attendance_phone'),
            onPressed: () => _reset(context, ref, device),
            child: const Text('Reset'),
          ),
      ],
    );
  }

  Future<void> _reset(BuildContext context, WidgetRef ref, AttendanceDevice device) async {
    final ok = await XDialogs.confirm(
      context,
      title: 'Reset the attendance phone?',
      message: 'The member can then mark QR attendance from a new phone. The old phone stops working.',
      confirmLabel: 'Reset',
    );
    if (!ok) return;
    await xRun(
      () => ref.read(attendanceControllerProvider).resetDevice(memberId),
      errorTitle: 'Could not reset',
      success: 'Attendance phone reset',
    );
  }
}
