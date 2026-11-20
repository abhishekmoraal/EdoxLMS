import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../common/widgets/coming_soon/coming_soon.dart';
import '../features/administration/screens/dashboard/dashboard.dart';
import '../features/authentication/screens/login/login.dart';
import '../features/authentication/screens/start/start.dart';
import '../features/dashboard/screens/home/home.dart';
import '../features/expenses/screens/expenses.dart';
import '../features/insights/screens/insights.dart';
import '../features/manage/screens/manage/manage.dart';
import '../features/personalization/screens/settings/settings.dart';
import '../navigation_menu.dart';
import '../utils/constants/enums.dart';
import 'routes.dart';

/// -- Every screen of the app and the path that opens it.
final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: XRoutes.start,
    routes: [
      /// Start and Login
      GoRoute(path: XRoutes.start, builder: (context, state) => const StartScreen()),
      GoRoute(
        path: XRoutes.adminLogin,
        builder: (context, state) => const LoginScreen(role: LoginRole.admin),
      ),
      GoRoute(
        path: XRoutes.administrationLogin,
        builder: (context, state) => const LoginScreen(role: LoginRole.administration),
      ),

      /// Administration app
      GoRoute(path: XRoutes.administration, builder: (context, state) => const AdministrationDashboardScreen()),

      /// Library Admin app (bottom navigation)
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => NavigationMenu(navigationShell: navigationShell),
        branches: [
          /// Home
          StatefulShellBranch(
            routes: [GoRoute(path: XRoutes.home, builder: (context, state) => const HomeScreen())],
          ),

          /// Manage
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: XRoutes.manage,
                builder: (context, state) => const ManageScreen(),
                routes: [
                  for (final section in manageSections)
                    GoRoute(
                      path: section.path,
                      builder: (context, state) =>
                          XComingSoonScreen(title: section.title, icon: section.icon, showBackArrow: true),
                    ),
                ],
              ),
            ],
          ),

          /// Insights
          StatefulShellBranch(
            routes: [GoRoute(path: XRoutes.insights, builder: (context, state) => const InsightsScreen())],
          ),

          /// Expenses
          StatefulShellBranch(
            routes: [GoRoute(path: XRoutes.expenses, builder: (context, state) => const ExpensesScreen())],
          ),

          /// Settings
          StatefulShellBranch(
            routes: [GoRoute(path: XRoutes.settings, builder: (context, state) => const SettingsScreen())],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
