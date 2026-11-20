import 'package:flutter/material.dart';

import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../utils/constants/sizes.dart';
import 'widgets/home_header.dart';
import 'widgets/home_quick_actions.dart';
import 'widgets/home_stats.dart';

/// -- Library dashboard. Numbers show "—" until the data build steps connect them to Supabase.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          children: const [
            /// Header
            XHomeHeader(),
            SizedBox(height: XSizes.spaceBtwSections),

            /// Revenue and members at a glance
            XHomeStats(),
            SizedBox(height: XSizes.spaceBtwSections),

            /// Quick Actions
            XSectionHeading(title: 'Quick actions', showActionButton: false),
            SizedBox(height: XSizes.spaceBtwItems),
            XHomeQuickActions(),
          ],
        ),
      ),
    );
  }
}
