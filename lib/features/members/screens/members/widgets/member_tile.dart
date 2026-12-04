import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/form/form_fields.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../models/member_model.dart';

/// -- Colour of a member status.
Color memberStatusColor(MemberStatus status) => switch (status) {
  MemberStatus.active => XColors.success,
  MemberStatus.expiringSoon => XColors.warning,
  MemberStatus.expired => XColors.error,
};

class XMemberTile extends StatelessWidget {
  const XMemberTile({super.key, required this.member, this.onTap, this.trailing});

  final MemberModel member;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = memberStatusColor(member.status);
    final place = member.placeLabel;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
      child: XRoundedContainer(
        padding: const EdgeInsets.all(XSizes.sm + 2),
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: XColors.primary.withValues(alpha: 0.15),
              child: Text(
                member.fullName.isEmpty ? '?' : member.fullName[0].toUpperCase(),
                style: const TextStyle(color: XColors.primary, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: XSizes.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(member.fullName, style: textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(XHelperFunctions.formatPhone(member.mobile), style: textTheme.labelMedium),
                  Text(place, style: textTheme.labelMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                  if (member.planEnd != null)
                    Text(
                      member.isActive
                          ? 'Valid till ${XHelperFunctions.getFormattedDate(member.planEnd!)}'
                          : 'Expired on ${XHelperFunctions.getFormattedDate(member.planEnd!)}',
                      style: textTheme.labelMedium,
                    ),
                ],
              ),
            ),
            trailing ??
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    XStatusChip(label: member.status.label, color: color),
                    if (member.lockerLabel != null) ...[
                      const SizedBox(height: XSizes.xs),
                      Row(
                        children: [
                          const Icon(Iconsax.lock_1, size: 14),
                          Text(' ${member.lockerLabel}', style: textTheme.labelMedium),
                        ],
                      ),
                    ],
                  ],
                ),
          ],
        ),
      ),
    );
  }
}
