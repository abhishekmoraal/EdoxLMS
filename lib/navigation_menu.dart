import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import 'utils/constants/colors.dart';
import 'utils/helpers/helper_function.dart';

/// -- Library Admin app frame: bottom navigation on phones, a side rail on wide screens (tablets and web).
/// The screens of each tab come from the router (StatefulShellRoute in routes/app_router.dart).
class NavigationMenu extends StatelessWidget {
  const NavigationMenu({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const double _railBreakpoint = 840;

  static const _destinations = <(IconData, IconData, String)>[
    /// Home
    (Iconsax.home, Iconsax.home_15, 'Home'),

    /// Manage
    (Iconsax.element_3, Iconsax.element_35, 'Manage'),

    /// Insights
    (Iconsax.chart_2, Iconsax.chart_215, 'Insights'),

    /// Expenses
    (Iconsax.wallet_2, Iconsax.wallet_25, 'Expenses'),

    /// Settings
    (Iconsax.setting_2, Iconsax.setting_25, 'Settings'),
  ];

  void onDestinationSelected(int index) {
    navigationShell.goBranch(index, initialLocation: index == navigationShell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final dark = XHelperFunctions.isDarkMode(context);
    final width = XHelperFunctions.screenSize(context).width;
    final backgroundColor = dark ? XColors.darkBackground : XColors.white;
    final indicatorColor = XColors.primary.withValues(alpha: 0.18);

    /// Side Rail (tablets and web)
    if (width >= _railBreakpoint) {
      final extended = width >= 1200;
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              extended: extended,
              backgroundColor: backgroundColor,
              indicatorColor: indicatorColor,
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: onDestinationSelected,
              labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
              destinations: [
                for (final (icon, selectedIcon, label) in _destinations)
                  NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selectedIcon), label: Text(label)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: navigationShell),
          ],
        ),
      );
    }

    return Scaffold(
      /// Bottom Navigation Bar
      bottomNavigationBar: NavigationBar(
        height: 76,
        elevation: 0,
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: onDestinationSelected,
        backgroundColor: backgroundColor,
        indicatorColor: indicatorColor,
        destinations: [
          for (final (icon, selectedIcon, label) in _destinations)
            NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selectedIcon), label: label),
        ],
      ),

      /// Screen Content
      body: navigationShell,
    );
  }
}
