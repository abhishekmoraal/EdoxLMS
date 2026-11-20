import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/administration/screens/dashboard/dashboard.dart';
import '../features/administration/screens/libraries/libraries.dart';
import '../features/administration/screens/libraries/library_detail.dart';
import '../features/administration/screens/messages/admin_messages.dart';
import '../features/administration/screens/plans/plan_form.dart';
import '../features/administration/screens/plans/plans.dart';
import '../features/authentication/controllers/auth_controller.dart';
import '../features/authentication/screens/login/login.dart';
import '../features/authentication/screens/otp/otp.dart';
import '../features/authentication/screens/start/start.dart';
import '../features/authentication/screens/status/status_screens.dart';
import '../features/dashboard/screens/home/home.dart';
import '../features/dashboard/screens/notifications/notifications.dart';
import '../features/expenses/screens/expenses.dart';
import '../features/insights/screens/insights.dart';
import '../features/library/controllers/library_controller.dart';
import '../features/library/screens/onboarding/onboarding.dart';
import '../features/manage/screens/manage/manage.dart';
import '../features/members/screens/member_details/member_details.dart';
import '../features/members/screens/member_form/member_form.dart';
import '../features/members/screens/members/members.dart';
import '../features/messaging/screens/announcements/announcements.dart';
import '../features/messaging/screens/reminders/reminders.dart';
import '../features/personalization/screens/bin/bin.dart';
import '../features/personalization/screens/library_profile/library_profile.dart';
import '../features/personalization/screens/settings/settings.dart';
import '../features/personalization/screens/subscription/subscription.dart';
import '../features/personalization/screens/support/support.dart';
import '../features/personalization/screens/team/team.dart';
import '../features/seats/screens/lockers/lockers.dart';
import '../features/seats/screens/seats/seats.dart';
import '../features/seats/screens/shifts/shifts.dart';
import '../features/subscription/models/plan_models.dart';
import '../features/subscription/screens/plans/plans.dart';
import '../features/subscription/screens/reactivate/reactivate.dart';
import '../navigation_menu.dart';
import '../utils/constants/enums.dart';
import 'routes.dart';

/// -- Every screen of the app and the path that opens it. [_redirect] decides where a user may be.
final appRouterProvider = Provider<GoRouter>((ref) {
  // Re-run the redirect whenever login, mode, libraries or the open library change.
  final refresh = ValueNotifier<int>(0);
  void bump() => refresh.value++;
  ref.listen(currentUserIdProvider, (_, _) => bump());
  ref.listen(appModeProvider, (_, _) => bump());
  ref.listen(myLibrariesProvider, (_, _) => bump());
  ref.listen(currentLibraryProvider, (_, _) => bump());
  ref.listen(isPlatformAdminProvider, (_, _) => bump());

  final router = GoRouter(
    initialLocation: XRoutes.start,
    refreshListenable: refresh,
    redirect: (context, state) => _redirect(ref, state.matchedLocation),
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
      GoRoute(
        path: XRoutes.otp,
        builder: (context, state) => OtpScreen(
          args: state.extra as OtpArgs? ?? const OtpArgs(mobile: '', role: LoginRole.admin),
        ),
      ),
      GoRoute(path: XRoutes.loading, builder: (context, state) => const LoadingScreen()),
      GoRoute(path: XRoutes.accessDenied, builder: (context, state) => const AccessDeniedScreen()),

      /// Library setup and subscription
      GoRoute(path: XRoutes.onboarding, builder: (context, state) => const OnboardingScreen()),
      GoRoute(path: XRoutes.reactivate, builder: (context, state) => const ReactivateScreen()),
      GoRoute(
        path: XRoutes.plans,
        builder: (context, state) => PlansScreen(reason: state.extra as String?),
      ),
      GoRoute(path: XRoutes.notifications, builder: (context, state) => const NotificationsScreen()),

      /// Administration app
      GoRoute(
        path: XRoutes.administration,
        builder: (context, state) => const AdministrationDashboardScreen(),
        routes: [
          GoRoute(
            path: 'libraries',
            builder: (context, state) => const AdminLibrariesScreen(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (context, state) => AdminLibraryDetailScreen(libraryId: state.pathParameters['id']!),
              ),
            ],
          ),
          GoRoute(
            path: 'plans',
            builder: (context, state) => const AdminPlansScreen(),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (context, state) => AdminPlanFormScreen(plan: state.extra as SubscriptionPlanModel?),
              ),
            ],
          ),
          GoRoute(path: 'support', builder: (context, state) => const AdminSupportScreen()),
          GoRoute(path: 'announce', builder: (context, state) => const AdminAnnounceScreen()),
          GoRoute(path: 'settings', builder: (context, state) => const AdminSettingsScreen()),
        ],
      ),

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
                  GoRoute(
                    path: 'members',
                    builder: (context, state) => const MembersScreen(),
                    routes: [
                      GoRoute(path: 'new', builder: (context, state) => const MemberFormScreen()),
                      GoRoute(
                        path: ':id',
                        builder: (context, state) => MemberDetailsScreen(memberId: state.pathParameters['id']!),
                        routes: [
                          GoRoute(
                            path: 'edit',
                            builder: (context, state) => MemberFormScreen(memberId: state.pathParameters['id']),
                          ),
                        ],
                      ),
                    ],
                  ),
                  GoRoute(path: 'seats', builder: (context, state) => const SeatsScreen()),
                  GoRoute(path: 'lockers', builder: (context, state) => const LockersScreen()),
                  GoRoute(path: 'reminders', builder: (context, state) => const RemindersScreen()),
                  GoRoute(path: 'announcements', builder: (context, state) => const AnnouncementsScreen()),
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
            routes: [
              GoRoute(
                path: XRoutes.settings,
                builder: (context, state) => const SettingsScreen(),
                routes: [
                  GoRoute(path: 'profile', builder: (context, state) => const LibraryProfileScreen()),
                  GoRoute(path: 'shifts', builder: (context, state) => const ShiftsScreen()),
                  GoRoute(path: 'team', builder: (context, state) => const TeamScreen()),
                  GoRoute(path: 'subscription', builder: (context, state) => const SubscriptionScreen()),
                  GoRoute(path: 'bin', builder: (context, state) => const BinScreen()),
                  GoRoute(path: 'support', builder: (context, state) => const SupportScreen()),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// -- Where the user may be right now. Returns a new location, or null to stay.
String? _redirect(Ref ref, String location) {
  String? goTo(String target) => location == target ? null : target;

  /// Signed out: only the start and login screens.
  if (ref.read(currentUserIdProvider) == null) {
    return XRoutes.publicRoutes.contains(location) ? null : XRoutes.start;
  }

  /// Administration app: only numbers in platform_admins.
  if (ref.read(appModeProvider) == LoginRole.administration) {
    final admin = ref.read(isPlatformAdminProvider);
    if (!admin.hasValue) return goTo(XRoutes.loading);
    if (admin.value != true) return goTo(XRoutes.accessDenied);
    final inAdministration = location.startsWith(XRoutes.administration) && location != XRoutes.administrationLogin;
    if (inAdministration) return null;
    if (ref.read(supportLibraryProvider) != null && XRoutes.isLibraryRoute(location)) return null;
    return XRoutes.administration;
  }

  /// Library Admin app.
  final libraries = ref.read(myLibrariesProvider);
  if (!libraries.hasValue) return goTo(XRoutes.loading);
  if (location == XRoutes.onboarding) return null; // first library, or "Add New Library"
  if (libraries.value!.isEmpty) return XRoutes.onboarding;

  final library = ref.read(currentLibraryProvider)!;
  if (!library.isActive) {
    // After the trial / subscription ends only the Reactivate screen (and plans) can be used.
    return location == XRoutes.reactivate || location == XRoutes.plans ? null : XRoutes.reactivate;
  }
  final atEntry =
      XRoutes.publicRoutes.contains(location) ||
      location == XRoutes.loading ||
      location == XRoutes.accessDenied ||
      location == XRoutes.reactivate ||
      location.startsWith(XRoutes.administration);
  return atEntry ? XRoutes.home : null;
}
