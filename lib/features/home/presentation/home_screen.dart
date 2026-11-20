import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';

/// Dashboard layout. Numbers show "—" until the data build steps connect
/// them to Supabase.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static const _stats = [
    ('Monthly revenue', Icons.calendar_month_outlined),
    ("Today's revenue", Icons.today_outlined),
    ('Pending fees', Icons.pending_actions_outlined),
    ('Total members', Icons.groups_outlined),
    ('Active members', Icons.how_to_reg_outlined),
    ('Total seats', Icons.event_seat_outlined),
    ('Expired plans', Icons.event_busy_outlined),
  ];

  static const _quickActions = [
    ('Assign Seat', Icons.event_seat_outlined),
    ('Collect Fee', Icons.currency_rupee),
    ('Renew Plan', Icons.autorenew),
    ('Add Member', Icons.person_add_alt_1_outlined),
  ];

  void _comingSoon(BuildContext context, String what) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$what is coming in a later build step.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              greetingFor(nowInIndia()),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _comingSoon(context, 'Library switcher'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Your library', style: theme.textTheme.titleLarge),
                  const Icon(Icons.arrow_drop_down),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            icon: const Icon(Icons.notifications_none_rounded),
            onPressed: () => _comingSoon(context, 'Notifications'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 900
                  ? 4
                  : constraints.maxWidth >= 600
                      ? 3
                      : 2;
              const spacing = 12.0;
              final cardWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final (label, icon) in _stats)
                    SizedBox(
                      width: cardWidth,
                      child: _StatCard(label: label, icon: icon),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Text('Quick actions', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, icon) in _quickActions)
                ActionChip(
                  avatar: Icon(icon, size: 18),
                  label: Text(label),
                  onPressed: () => _comingSoon(context, label),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(height: 12),
            Text('—', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
