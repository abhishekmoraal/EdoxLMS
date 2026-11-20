import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';

/// A section under the Manage tab, also used to build its routes.
class ManageSection {
  const ManageSection(this.title, this.subtitle, this.path, this.icon);

  final String title;
  final String subtitle;
  final String path;
  final IconData icon;
}

const manageSections = [
  ManageSection('Members', 'Add, renew and search members', 'members',
      Icons.groups_outlined),
  ManageSection('Seats', 'Seat grid, availability and maintenance', 'seats',
      Icons.event_seat_outlined),
  ManageSection('Lockers', 'Create lockers and see who has them', 'lockers',
      Icons.lock_outline),
  ManageSection('Reminders', 'WhatsApp reminders before plans expire',
      'reminders', Icons.alarm_outlined),
  ManageSection('Announcements', 'Send a message to all members',
      'announcements', Icons.campaign_outlined),
];

class ManageScreen extends StatelessWidget {
  const ManageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Manage')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final section in manageSections)
            ListTile(
              leading: Icon(section.icon),
              title: Text(section.title),
              subtitle: Text(section.subtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('${AppRoutes.manage}/${section.path}'),
            ),
        ],
      ),
    );
  }
}
