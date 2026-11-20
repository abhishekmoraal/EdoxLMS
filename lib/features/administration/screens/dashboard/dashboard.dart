import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/coming_soon/coming_soon.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/text_strings.dart';

/// -- Platform owner's app. Built out in the Administration build step.
class AdministrationDashboardScreen extends StatelessWidget {
  const AdministrationDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: XAppBar(
        title: const Text('Administration'),
        actions: [
          IconButton(
            tooltip: XTexts.xSignOut,
            onPressed: () => context.go(XRoutes.start),
            icon: const Icon(Iconsax.logout),
          ),
        ],
      ),
      body: const XComingSoon(title: 'Administration dashboard', icon: Iconsax.security_user),
    );
  }
}
