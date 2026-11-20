import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../shared/widgets/coming_soon.dart';

/// Platform owner's app. Built out in the Administration build step.
class AdministrationHomeScreen extends StatelessWidget {
  const AdministrationHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Administration'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => context.go(AppRoutes.start),
          ),
        ],
      ),
      body: const ComingSoon(
        title: 'Administration dashboard',
        icon: Icons.admin_panel_settings_outlined,
      ),
    );
  }
}
