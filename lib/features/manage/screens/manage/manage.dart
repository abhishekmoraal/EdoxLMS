import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import 'widgets/manage_menu_tile.dart';

/// -- One section under the Manage tab. Also used by the router to build its routes.
class XManageSection {
  const XManageSection(this.title, this.subTitle, this.path, this.icon, this.color);

  final String title, subTitle, path;
  final IconData icon;
  final Color color;
}

const manageSections = [
  XManageSection('Members', 'Add, renew and search members', 'members', Iconsax.people, XColors.members),
  XManageSection('Seats', 'Seat grid, availability and maintenance', 'seats', Iconsax.element_3, XColors.seats),
  XManageSection('Lockers', 'Create lockers and see who has them', 'lockers', Iconsax.lock_1, XColors.lockers),
  XManageSection('Reminders', 'WhatsApp reminders before plans expire', 'reminders', Iconsax.alarm, XColors.pending),
  XManageSection(
    'Announcements',
    'Send a message to all members',
    'announcements',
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
          return XManageMenuTile(section: section, onTap: () => context.go('${XRoutes.manage}/${section.path}'));
        },
      ),
    );
  }
}
