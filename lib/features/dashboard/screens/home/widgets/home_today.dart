import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../../utils/helpers/launcher_helper.dart';
import '../../../../library/controllers/library_controller.dart';
import '../../../../library/models/library_model.dart';
import '../../../../members/controllers/member_controller.dart';
import '../../../../members/screens/member_details/member_details.dart';
import '../../../../members/screens/member_details/widgets/member_sheets.dart';
import '../../../models/home_today.dart';

/// -- "Today": plans ending today and in 3 days, members without a seat, and fees due, each with one-tap actions
/// (Remind on WhatsApp, Renew, Assign seat). Tap a name to open the member.
class XHomeToday extends ConsumerWidget {
  const XHomeToday({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider);
    final members = ref.watch(membersProvider).value;
    if (library == null || members == null) return const SizedBox.shrink();
    final todo = HomeTodo.from(members);
    final textTheme = Theme.of(context).textTheme;

    if (todo.isEmpty) {
      return XRoundedContainer(
        backgroundColor: XColors.success.withValues(alpha: 0.10),
        child: Row(
          children: [
            const Icon(Iconsax.tick_circle, color: XColors.success),
            const SizedBox(width: XSizes.sm),
            Expanded(child: Text('All caught up. Nothing needs your attention today.', style: textTheme.titleSmall)),
          ],
        ),
      );
    }

    return XRoundedContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Iconsax.task_square, color: XColors.primary),
              const SizedBox(width: XSizes.sm),
              Expanded(child: Text('Today', style: textTheme.titleLarge)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: XColors.primary, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  '${todo.total} to do',
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          XHomeTodoGroup(
            title: 'Plans ending today',
            icon: Iconsax.timer_1,
            color: XColors.error,
            items: todo.endingToday,
            library: library,
            renew: true,
            remind: true,
          ),
          XHomeTodoGroup(
            title: 'Ending in the next 3 days',
            icon: Iconsax.calendar_1,
            color: XColors.warning,
            items: todo.endingSoon,
            library: library,
            renew: true,
            remind: true,
          ),
          XHomeTodoGroup(
            title: 'No seat yet',
            icon: Iconsax.element_3,
            color: XColors.seats,
            items: todo.unassigned,
            library: library,
            assign: true,
          ),
          XHomeTodoGroup(
            title: 'Fees due (plan ended)',
            icon: Iconsax.money_time,
            color: XColors.pending,
            items: todo.feesDue,
            library: library,
            renew: true,
            remind: true,
          ),
        ],
      ),
    );
  }
}

/// -- One group of the to-do card: up to 3 rows, then "See all".
class XHomeTodoGroup extends StatelessWidget {
  const XHomeTodoGroup({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.items,
    required this.library,
    this.renew = false,
    this.remind = false,
    this.assign = false,
  });

  final String title;
  final IconData icon;
  final Color color;
  final List<HomeTodoItem> items;
  final LibraryModel library;
  final bool renew, remind, assign;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    Widget row(HomeTodoItem item, {bool inSheet = false}) =>
        XHomeTodoRow(item: item, library: library, renew: renew, remind: remind, assign: assign, inSheet: inSheet);

    return Padding(
      padding: const EdgeInsets.only(top: XSizes.spaceBtwItems),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: XSizes.xs),
              Expanded(
                child: Text('$title · ${items.length}', style: textTheme.titleSmall!.copyWith(color: color)),
              ),
              if (items.length > 3)
                TextButton(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => XDialogs.sheet(
                    context,
                    title: '$title · ${items.length}',
                    child: Column(children: [for (final i in items) row(i, inSheet: true)]),
                  ),
                  child: const Text('See all'),
                ),
            ],
          ),
          for (final item in items.take(3)) row(item),
        ],
      ),
    );
  }
}

/// -- Member, shift and date, with the actions this login is allowed to use.
class XHomeTodoRow extends StatelessWidget {
  const XHomeTodoRow({
    super.key,
    required this.item,
    required this.library,
    this.renew = false,
    this.remind = false,
    this.assign = false,
    this.inSheet = false,
  });

  final HomeTodoItem item;
  final LibraryModel library;
  final bool renew, remind, assign;

  /// Shown in the "See all" sheet: close it before opening the member.
  final bool inSheet;

  String get _when {
    final d = item.shift.daysLeft;
    if (d == 0) return 'ends today';
    if (d > 0) return 'ends in $d day${d == 1 ? '' : 's'}';
    return 'ended ${XHelperFunctions.getFormattedDate(item.shift.endDate)}';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final m = item.member;
    final s = item.shift;
    final actions = <Widget>[
      if (remind && library.can(StaffPermission.sendAnnouncements))
        IconButton(
          tooltip: 'Remind on WhatsApp',
          visualDensity: VisualDensity.compact,
          onPressed: () => XLauncher.whatsApp(m.mobile, MemberDetailsScreen.reminderMessage(library, m, s)),
          icon: const Icon(Iconsax.message, size: 20, color: XColors.success),
        ),
      if (renew && library.can(StaffPermission.collectFees))
        TextButton(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          onPressed: () => XMemberSheets.renew(context, m, only: {s.id}),
          child: const Text('Renew'),
        ),
      if (assign && library.can(StaffPermission.assignSeats))
        TextButton(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          onPressed: () => XMemberSheets.changeShift(context, m, s),
          child: const Text('Assign seat'),
        ),
    ];

    return InkWell(
      onTap: () {
        final router = GoRouter.of(context);
        if (inSheet) Navigator.pop(context);
        router.push(XRoutes.member(m.id));
      },
      borderRadius: BorderRadius.circular(XSizes.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.fullName, style: textTheme.bodyLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    '${s.shift.name}${s.seatLabel != null ? ' · ${s.seatLabel}' : ''} · $_when',
                    style: textTheme.labelMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}
