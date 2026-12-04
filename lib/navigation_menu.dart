import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import 'data/repositories/guest/guest_mode.dart';
import 'features/app_control/controllers/app_config_controller.dart';
import 'features/authentication/screens/guest/guest_widgets.dart';
import 'features/dashboard/screens/notifications/widgets/notification_prompt.dart';
import 'features/library/controllers/library_controller.dart';
import 'features/library/models/library_model.dart';
import 'routes/routes.dart';
import 'utils/constants/colors.dart';
import 'utils/constants/enums.dart';
import 'utils/constants/sizes.dart';
import 'utils/helpers/helper_function.dart';

/// -- Library Admin app frame: bottom navigation on phones, a side rail on wide screens (tablets and web).
/// The screens of each tab come from the router (StatefulShellRoute in routes/app_router.dart).
class NavigationMenu extends ConsumerWidget {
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

  /// Branch numbers of the tabs this login may see (Insights and Expenses need their permission).
  static List<int> visibleBranches(LibraryModel? library) => [
    0,
    1,
    if (library == null || library.canSee(StaffPermission.viewInsights)) 2,
    if (library == null || library.canSee(StaffPermission.manageExpenses)) 3,
    4,
  ];

  void onDestinationSelected(List<int> branches, int index) {
    final branch = branches[index];
    navigationShell.goBranch(branch, initialLocation: branch == navigationShell.currentIndex);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      XNotificationGate(trackLibrary: true, child: _screen(context, ref));

  Widget _screen(BuildContext context, WidgetRef ref) {
    final dark = XHelperFunctions.isDarkMode(context);
    final width = XHelperFunctions.screenSize(context).width;
    final backgroundColor = dark ? XColors.darkBackground : XColors.white;
    final indicatorColor = XColors.primary.withValues(alpha: 0.18);
    final library = ref.watch(currentLibraryProvider);
    final graceDays = ref.watch(appConfigProvider).value?.graceDays ?? 3;
    final branches = visibleBranches(library);
    final selected = branches.indexOf(navigationShell.currentIndex).clamp(0, branches.length - 1);

    /// Screen Content (with a banner in the grace period: read-only, pay to continue)
    final inGrace = library != null && !library.isReadOnly && library.inGrace(graceDays);
    final Widget shell = inGrace
        ? Column(
            children: [
              MaterialBanner(
                key: const ValueKey('grace_banner'),
                backgroundColor: XColors.warning.withValues(alpha: 0.15),
                leading: const Icon(Iconsax.timer_pause, color: XColors.warning),
                content: Text(
                  library.isOwner
                      ? 'Read-only: ${library.isTrial ? 'the free trial' : 'your plan'} ended on '
                            '${XHelperFunctions.formatInIndia(library.accessUntil, 'dd MMM')}. Pay by '
                            '${XHelperFunctions.formatInIndia(library.graceEndsAt(graceDays), 'dd MMM')} to keep '
                            'using it.'
                      : 'Read-only for now. Ask the library owner to renew.',
                ),
                actions: [
                  if (library.isOwner)
                    TextButton(onPressed: () => context.push(XRoutes.subscription), child: const Text('Pay now')),
                  if (!library.isOwner) const SizedBox.shrink(),
                ],
              ),
              Expanded(child: navigationShell),
            ],
          )
        : navigationShell;

    /// Screen Content (with a banner in the Administration read-only view)
    final content = library != null && library.isReadOnly
        ? Column(
            children: [
              MaterialBanner(
                backgroundColor: XColors.info.withValues(alpha: 0.15),
                leading: const Icon(Iconsax.eye, color: XColors.info),
                content: Text('Read-only view of ${library.name}'),
                actions: [
                  TextButton(
                    onPressed: () {
                      ref.read(supportLibraryProvider.notifier).close();
                      context.go(XRoutes.adminLibrary(library.id));
                    },
                    child: const Text('Exit'),
                  ),
                ],
              ),
              Expanded(child: navigationShell),
            ],
          )
        : shell;

    /// Screen Content (with the Guest mode banner: "Create your account to start using your library")
    final page = ref.watch(guestModeProvider)
        ? Column(
            children: [
              const XGuestBanner(),
              Expanded(child: content),
            ],
          )
        : content;

    /// Side Rail (tablets and web)
    if (width >= _railBreakpoint) {
      final extended = width >= 1200;
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                extended: extended,
                backgroundColor: backgroundColor,
                indicatorColor: indicatorColor,
                selectedIndex: selected,
                onDestinationSelected: (i) => onDestinationSelected(branches, i),
                labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: XSizes.md),
                  child: Icon(Iconsax.book_1, color: XColors.primary, size: extended ? 32 : 28),
                ),
                destinations: [
                  for (final (icon, selectedIcon, label) in branches.map((b) => _destinations[b]))
                    NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selectedIcon), label: Text(label)),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: page),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      /// Bottom Navigation Bar
      bottomNavigationBar: NavigationBar(
        height: 76,
        elevation: 0,
        selectedIndex: selected,
        onDestinationSelected: (i) => onDestinationSelected(branches, i),
        backgroundColor: backgroundColor,
        indicatorColor: indicatorColor,
        destinations: [
          for (final (icon, selectedIcon, label) in branches.map((b) => _destinations[b]))
            NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selectedIcon), label: label),
        ],
      ),

      /// Screen Content
      body: page,
    );
  }
}
