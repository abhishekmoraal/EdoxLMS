import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../routes/routes.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../members/models/member_model.dart';

/// -- Latest member events (joined, payments, seat changes ...).
class XHomeActivity extends StatelessWidget {
  const XHomeActivity({super.key, required this.events});

  final List<MemberEventModel> events;

  static IconData _icon(String kind) => switch (kind) {
    'joined' => Iconsax.user_add,
    'payment' || 'renewal' => Iconsax.money_recive,
    'seat_changed' || 'seat_unassigned' => Iconsax.element_3,
    'slot_changed' => Iconsax.timer_1,
    'locker_changed' => Iconsax.lock_1,
    'deleted' => Iconsax.trash,
    _ => Iconsax.edit,
  };

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) {
      return Text('No activity yet. Add your first member.', style: Theme.of(context).textTheme.labelMedium);
    }
    return Column(
      children: [
        for (final event in events)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: XColors.primary.withValues(alpha: 0.12),
              child: Icon(_icon(event.kind), color: XColors.primary, size: 20),
            ),
            title: Text(
              '${event.memberName ?? 'Member'}: ${event.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${XHelperFunctions.formatDateTime(event.createdAt)}${event.actorName != null ? ' · ${event.actorName}' : ''}',
            ),
            onTap: event.memberId == null ? null : () => context.push(XRoutes.member(event.memberId!)),
          ),
      ],
    );
  }
}
