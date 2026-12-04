import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/layouts/menu_grid.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../library/controllers/library_controller.dart';

/// -- One section under the Manage tab.
class XManageSection {
  const XManageSection(this.title, this.subTitle, this.route, this.icon, this.color, {this.permission});

  final String title, subTitle, route;
  final IconData icon;
  final Color color;

  /// Staff see the section only with this permission (null = every login).
  final StaffPermission? permission;
}

const manageSections = [
  XManageSection('Members', 'Add, renew and search members', XRoutes.members, Iconsax.people, XColors.members),
  XManageSection('Seats', 'Seat grid, availability and maintenance', XRoutes.seats, Iconsax.element_3, XColors.seats),
  XManageSection('Lockers', 'Create lockers and see who has them', XRoutes.lockers, Iconsax.lock_1, XColors.lockers),
  XManageSection(
    'Attendance',
    'Who is in today, QR code, manual and biometric',
    XRoutes.attendance,
    Iconsax.user_tick,
    XColors.success,
  ),
  XManageSection(
    'Reminders',
    'WhatsApp reminders before plans expire',
    XRoutes.reminders,
    Iconsax.alarm,
    XColors.pending,
    permission: StaffPermission.sendAnnouncements,
  ),
  XManageSection(
    'Announcements',
    'Send a message to all members',
    XRoutes.announcements,
    Iconsax.volume_high,
    XColors.primary,
    permission: StaffPermission.sendAnnouncements,
  ),
];

class ManageScreen extends ConsumerWidget {
  const ManageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Biometric setup is a tab of Attendance (owner only, while Administration allows it).
    final library = ref.watch(currentLibraryProvider);
    final sections = [
      for (final s in manageSections)
        if (s.permission == null || library == null || library.canSee(s.permission!)) s,
    ];
    return Scaffold(
      appBar: const XAppBar(title: Text('Manage')),
      body: XMenuGrid(
        scrollable: true,
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        items: [
          for (final section in sections)
            XMenuGridItem(
              key: ValueKey('manage_${section.title}'),
              icon: section.icon,
              title: section.title,
              subTitle: section.subTitle,
              color: section.color,
              onTap: () => context.push(section.route),
            ),
        ],
      ),
    );
  }
}
