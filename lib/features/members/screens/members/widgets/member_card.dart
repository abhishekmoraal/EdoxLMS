import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/form/form_fields.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/exceptions/exception_handler.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../controllers/member_controller.dart';
import '../../../models/member_model.dart';
import 'member_tile.dart';

/// -- A member on the Members grid: name, mobile, seat, shifts, plan status and end date, and (for the owner and
/// staff with "Delete members") a red delete button that moves the member to the Bin.
class XMemberCard extends StatelessWidget {
  const XMemberCard({super.key, required this.member, this.onTap, this.onDelete});

  final MemberModel member;
  final VoidCallback? onTap;

  /// Null hides the delete button.
  final VoidCallback? onDelete;

  /// "Boys-12, A3" or "No seat".
  static String seatsLabel(MemberModel member) {
    final seats = {
      for (final s in member.shifts)
        if (s.seatLabel != null) s.seatLabel!,
    };
    return seats.isEmpty ? 'No seat' : seats.join(', ');
  }

  /// "Morning, Evening" or "No shift".
  static String shiftsLabel(MemberModel member) =>
      member.shifts.isEmpty ? 'No shift' : {for (final s in member.shifts) s.shift.name}.join(', ');

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dark = XHelperFunctions.isDarkMode(context);
    final end = member.planEnd;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('member_card_${member.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
        child: XRoundedContainer(
          showBorder: true,
          borderColor: dark ? XColors.darkerGrey : XColors.grey,
          backgroundColor: dark ? XColors.dark : XColors.white,
          padding: const EdgeInsets.fromLTRB(XSizes.sm + 4, XSizes.sm, XSizes.xs, XSizes.sm + 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              /// Name and delete
              Row(
                children: [
                  Expanded(
                    child: Text(
                      member.fullName,
                      style: textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onDelete != null)
                    IconButton(
                      key: ValueKey('member_delete_${member.id}'),
                      tooltip: 'Move to Bin',
                      visualDensity: VisualDensity.compact,
                      onPressed: onDelete,
                      icon: const Icon(Iconsax.trash, color: XColors.error, size: 20),
                    )
                  else
                    const SizedBox(height: 40),
                ],
              ),

              /// Mobile, seat and shifts
              Padding(
                padding: const EdgeInsets.only(right: XSizes.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Line(icon: Iconsax.call, text: XHelperFunctions.formatPhone(member.mobile)),
                    _Line(icon: Iconsax.element_3, text: seatsLabel(member)),
                    _Line(icon: Iconsax.clock, text: shiftsLabel(member)),
                    if (member.lockerLabel != null) _Line(icon: Iconsax.lock_1, text: 'Locker ${member.lockerLabel}'),
                    const SizedBox(height: XSizes.sm),

                    /// Plan status and end date
                    Wrap(
                      spacing: XSizes.xs,
                      runSpacing: XSizes.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        XStatusChip(label: member.status.label, color: memberStatusColor(member.status)),
                        if (end != null)
                          Text(
                            '${member.isActive ? 'Till' : 'Ended'} ${XHelperFunctions.getFormattedDate(end)}',
                            style: textTheme.labelMedium,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(icon, size: 14, color: XColors.darkGrey),
          const SizedBox(width: XSizes.xs),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// -- Move a member to the Bin, after asking.
class XMemberDelete {
  XMemberDelete._();

  /// Asks "Move Arnav to Bin?" (the member's name). [onConfirmed] runs right after the yes (to hide the card at
  /// once). Returns true when the member is in the Bin.
  static Future<bool> run(BuildContext context, WidgetRef ref, MemberModel member, {VoidCallback? onConfirmed}) async {
    final seats = member.shifts.where((s) => s.hasSeat).length;
    final frees = [if (seats > 0) 'seat${seats == 1 ? '' : 's'}', if (member.lockerLabel != null) 'locker'];
    final ok = await XDialogs.confirm(
      context,
      title: 'Move ${member.fullName} to Bin?',
      message:
          '${frees.isEmpty ? '' : 'Their ${frees.join(' and ')} will be freed for others. '}'
          'You can restore ${member.fullName} from Settings > Bin within 1 month.',
      confirmLabel: 'Move to Bin',
    );
    if (!ok) return false;
    onConfirmed?.call();
    try {
      await ref.read(memberControllerProvider).deleteMember(member.id);
      XLoaders.successSnackBar(
        title: '${member.fullName} moved to Bin',
        message: 'Restore within 1 month from Settings > Bin.',
      );
      return true;
    } catch (e) {
      XLoaders.errorSnackBar(title: 'Could not delete', message: XExceptionHandler.message(e));
      return false;
    }
  }
}
