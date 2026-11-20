import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import 'widgets/manage_menu_tile.dart';

/// -- One section under the Manage tab.
class XManageSection {
  const XManageSection(this.title, this.subTitle, this.route, this.icon, this.color);

  final String title, subTitle, route;
  final IconData icon;
  final Color color;
}

const manageSections = [
  XManageSection('Members', 'Add, renew and search members', XRoutes.members, Iconsax.people, XColors.members),
  XManageSection('Seats', 'Seat grid, availability and maintenance', XRoutes.seats, Iconsax.element_3, XColors.seats),
  XManageSection('Lockers', 'Create lockers and see who has them', XRoutes.lockers, Iconsax.lock_1, XColors.lockers),
  XManageSection(
    'Reminders',
    'WhatsApp reminders before plans expire',
    XRoutes.reminders,
    Iconsax.alarm,
    XColors.pending,
  ),
  XManageSection(
    'Announcements',
    'Send a message to all members',
    XRoutes.announcements,
    Iconsax.volume_high,
    XColors.primary,
  ),
];

class ManageScreen extends StatelessWidget {
  const ManageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const XAppBar(title: Text('Manage')),
      body: ListView.separated(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        itemCount: manageSections.length,
        separatorBuilder: (_, _) => const SizedBox(height: XSizes.spaceBtwItems),
        itemBuilder: (context, index) {
          final section = manageSections[index];
          return XManageMenuTile(section: section, onTap: () => context.push(section.route));
        },
      ),
    );
  }
}
