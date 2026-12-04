import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../library/controllers/library_controller.dart';
import '../../../../members/models/member_model.dart';
import '../../../../members/screens/member_details/widgets/member_sheets.dart';
import '../../../../reports/screens/widgets/report_sheet.dart';

/// -- Assign Seat, Collect Fee, Renew Plan, Add Member, Add Expense, Send Reminder, Announcement, Download Report
/// (each shown only with the right permission).
class XHomeQuickActions extends ConsumerWidget {
  const XHomeQuickActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider);
    if (library == null) return const SizedBox.shrink();

    Future<void> assignSeat() async {
      bool unassigned(MemberShiftModel s) => s.isActive && !s.hasSeat;
      final member = await XMemberSheets.pick(context, title: 'Assign seat to', where: (m) => m.shifts.any(unassigned));
      if (member == null || !context.mounted) return;
      final shift = await XMemberSheets.pickShift(
        context,
        member.shifts.where(unassigned).toList(),
        title: 'Which shift?',
      );
      if (shift != null && context.mounted) await XMemberSheets.changeShift(context, member, shift);
    }

    Future<void> collectFee({required bool expiredOnly}) async {
      final member = await XMemberSheets.pick(
        context,
        title: expiredOnly ? 'Renew plan of' : 'Collect fee from',
        where: expiredOnly ? (m) => !m.isActive : null,
      );
      if (member != null && context.mounted) await XMemberSheets.renew(context, member);
    }

    final actions = <(IconData, String, VoidCallback)>[
      if (library.can(StaffPermission.assignSeats)) (Iconsax.element_3, 'Assign Seat', assignSeat),
      if (library.can(StaffPermission.collectFees)) ...[
        (Iconsax.money_recive, 'Collect Fee', () => collectFee(expiredOnly: false)),
        (Iconsax.repeat, 'Renew Plan', () => collectFee(expiredOnly: true)),
      ],
      if (library.can(StaffPermission.addMembers))
        (Iconsax.user_add, 'Add Member', () => context.push(XRoutes.memberNew)),
      if (library.can(StaffPermission.manageExpenses))
        (Iconsax.wallet_minus, 'Add Expense', () => context.go(XRoutes.expenses)),
      if (library.can(StaffPermission.sendAnnouncements)) ...[
        (Iconsax.alarm, 'Send Reminder', () => context.push(XRoutes.reminders)),
        (Iconsax.volume_high, 'Announcement', () => context.push(XRoutes.announcements)),
      ],
      if (library.canManage)
        (Iconsax.document_download, 'Download Report', () => XReportSheet.show(context, libraryId: library.id)),
    ];
    if (actions.isEmpty) return Text('No actions for your login.', style: Theme.of(context).textTheme.labelMedium);

    return LayoutBuilder(
      builder: (context, constraints) => GridView.count(
        crossAxisCount: constraints.maxWidth >= 600 ? 4 : 2,
        // 2 per row on phones (4 on wide screens); up to 8 actions.
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: XSizes.gridViewSpacing,
        crossAxisSpacing: XSizes.gridViewSpacing,
        childAspectRatio: 1.6,
        children: [
          for (final (icon, label, onTap) in actions)
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
              child: XRoundedContainer(
                padding: const EdgeInsets.all(XSizes.sm),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: XColors.primary, size: XSizes.iconLg),
                    const SizedBox(height: XSizes.sm),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelLarge,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
