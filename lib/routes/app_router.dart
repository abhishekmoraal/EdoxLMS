import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/repositories/guest/guest_mode.dart';
import '../features/administration/models/admin_control_models.dart';
import '../features/administration/screens/audit/audit_log.dart';
import '../features/administration/screens/backup/admin_backup.dart';
import '../features/administration/screens/biometric/admin_biometric.dart';
import '../features/administration/screens/dashboard/dashboard.dart';
import '../features/administration/screens/libraries/libraries.dart';
import '../features/administration/screens/libraries/library_detail.dart';
import '../features/administration/screens/messages/admin_messages.dart';
import '../features/administration/screens/messages/message_owners.dart';
import '../features/administration/screens/plans/plan_form.dart';
import '../features/administration/screens/plans/plan_offers.dart';
import '../features/administration/screens/plans/plans.dart';
import '../features/administration/screens/revenue/revenue.dart';
import '../features/administration/screens/settings/admin_settings.dart';
import '../features/administration/screens/team/admin_team.dart';
import '../features/app_control/controllers/app_config_controller.dart';
import '../features/app_control/models/app_config.dart';
import '../features/app_control/screens/app_status.dart';
import '../features/attendance/screens/attendance/attendance.dart';
import '../features/authentication/controllers/auth_controller.dart';
import '../features/authentication/screens/check_email/check_email.dart';
import '../features/authentication/screens/complete_profile/complete_profile.dart';
import '../features/authentication/screens/login/login.dart';
import '../features/authentication/screens/password/password_screens.dart';
import '../features/authentication/screens/roles/choose_role.dart';
import '../features/authentication/screens/signup/signup.dart';
import '../features/authentication/screens/start/start.dart';
import '../features/authentication/screens/status/status_screens.dart';
import '../features/biometric/screens/biometric/biometric.dart';
import '../features/dashboard/screens/home/home.dart';
import '../features/dashboard/screens/notifications/notifications.dart';
import '../features/expenses/screens/expenses.dart';
import '../features/insights/screens/insights.dart';
import '../features/library/controllers/library_controller.dart';
import '../features/library/models/library_model.dart';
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
import '../features/seats/screens/seat_details/seat_details.dart';
import '../features/seats/screens/seat_group/seat_group.dart';
import '../features/seats/screens/seats/seats.dart';
import '../features/seats/screens/shifts/shifts.dart';
import '../features/subscription/models/plan_models.dart';
import '../features/subscription/screens/payment/payment_status.dart';
import '../features/subscription/screens/payment/web_pay.dart';
import '../features/subscription/screens/plans/plans.dart';
import '../features/subscription/screens/reactivate/reactivate.dart';
import '../navigation_menu.dart';
import '../utils/constants/enums.dart';
import 'routes.dart';

/// -- Every screen of the app and the path that opens it. [_redirect] decides where a user may be.
final appRouterProvider = Provider<GoRouter>((ref) {
  // Re-run the redirect whenever login, roles, the chosen role, libraries or Administration settings change.
  final refresh = ValueNotifier<int>(0);
  // Run after Riverpod has finished updating, so derived values (the chosen role, the open library) are current.
  void bump() => scheduleMicrotask(() => refresh.value++);
  ref.listen(currentUserIdProvider, (_, _) => bump());
  ref.listen(myRolesProvider, (_, _) => bump());
  ref.listen(resolvedRoleProvider, (_, _) => bump());
  ref.listen(myLibrariesProvider, (_, _) => bump());
  ref.listen(currentLibraryProvider, (_, _) => bump());
  ref.listen(appConfigProvider, (_, _) => bump());
  ref.listen(updateRequiredProvider, (_, _) => bump());
  ref.listen(onboardingLibraryProvider, (_, _) => bump());
  ref.listen(passwordRecoveryProvider, (_, _) => bump());

  final memory = _RedirectMemory();
  final router = GoRouter(
    initialLocation: XRoutes.start,
    refreshListenable: refresh,
    redirect: (context, state) => _redirect(
      ref,
      state.matchedLocation,
      addingLibrary: state.uri.queryParameters['add'] == '1',
      fullLocation: state.uri.toString(),
      memory: memory,
    ),
    routes: [
      /// Start and Login
      GoRoute(path: XRoutes.start, builder: (context, state) => const StartScreen()),
      GoRoute(path: XRoutes.login, builder: (context, state) => const LoginScreen()),
      GoRoute(path: XRoutes.emailLogin, builder: (context, state) => const EmailLoginScreen()),
      GoRoute(path: XRoutes.emailForgotPassword, builder: (context, state) => const EmailForgotPasswordScreen()),
      GoRoute(path: XRoutes.moveToMobile, builder: (context, state) => const MoveToMobileScreen()),
      GoRoute(path: XRoutes.signUp, builder: (context, state) => const SignUpScreen()),
      GoRoute(path: XRoutes.completeProfile, builder: (context, state) => const CompleteProfileScreen()),
      GoRoute(path: XRoutes.forgotPassword, builder: (context, state) => const ForgotPasswordScreen()),
      GoRoute(
        path: XRoutes.checkEmail,
        builder: (context, state) => CheckEmailScreen(args: state.extra as CheckEmailArgs? ?? const CheckEmailArgs()),
      ),
      GoRoute(path: XRoutes.resetPassword, builder: (context, state) => const ResetPasswordScreen()),
      GoRoute(path: XRoutes.changePassword, builder: (context, state) => const ChangePasswordScreen()),
      GoRoute(path: XRoutes.chooseRole, builder: (context, state) => const ChooseRoleScreen()),
      GoRoute(path: XRoutes.maintenance, builder: (context, state) => const MaintenanceScreen()),
      GoRoute(path: XRoutes.updateRequired, builder: (context, state) => const UpdateRequiredScreen()),

      /// Payments
      GoRoute(
        path: '/payment/:id',
        builder: (context, state) => PaymentStatusScreen(
          orderId: state.pathParameters['id']!,
          failedMessage: state.uri.queryParameters['failed'],
          fromApp: state.uri.queryParameters['from'] == 'app',
        ),
      ),
      GoRoute(
        path: XRoutes.webPay,
        builder: (context, state) => WebPayScreen(token: state.uri.queryParameters['token']),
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
            builder: (context, state) =>
                AdminLibrariesScreen(group: LibraryGroup.fromName(state.uri.queryParameters['group'])),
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
              GoRoute(
                path: 'offers',
                // Opened without a plan (e.g. after a web refresh): back to the plan list.
                redirect: (context, state) => state.extra is SubscriptionPlanModel ? null : XRoutes.adminPlans,
                builder: (context, state) => AdminPlanOffersScreen(plan: state.extra! as SubscriptionPlanModel),
              ),
            ],
          ),
          GoRoute(path: 'support', builder: (context, state) => const AdminSupportScreen()),
          GoRoute(path: 'announce', builder: (context, state) => const AdminAnnounceScreen()),
          GoRoute(path: 'settings', builder: (context, state) => const AdminSettingsScreen()),
          GoRoute(path: 'biometric', builder: (context, state) => const AdminBiometricScreen()),
          GoRoute(path: 'revenue', builder: (context, state) => const AdminRevenueScreen()),
          GoRoute(
            path: 'message-owners',
            builder: (context, state) =>
                AdminMessageOwnersScreen(group: LibraryGroup.fromName(state.uri.queryParameters['group'])),
          ),
          GoRoute(path: 'team', builder: (context, state) => const AdminTeamScreen()),
          GoRoute(path: 'audit', builder: (context, state) => const AdminAuditLogScreen()),
          GoRoute(path: 'backup', builder: (context, state) => const AdminBackupScreen()),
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
                  GoRoute(
                    path: 'seats',
                    builder: (context, state) => const SeatsScreen(),
                    routes: [
                      GoRoute(
                        path: 'group/:name',
                        builder: (context, state) => SeatGroupScreen(name: state.pathParameters['name']!),
                      ),
                      GoRoute(
                        path: ':id',
                        builder: (context, state) => SeatDetailsScreen(seatId: state.pathParameters['id']!),
                      ),
                    ],
                  ),
                  GoRoute(path: 'lockers', builder: (context, state) => const LockersScreen()),
                  GoRoute(path: 'reminders', builder: (context, state) => const RemindersScreen()),
                  GoRoute(path: 'announcements', builder: (context, state) => const AnnouncementsScreen()),
                  GoRoute(path: 'attendance', builder: (context, state) => const AttendanceScreen()),
                  GoRoute(path: 'biometric', builder: (context, state) => const BiometricScreen()),
                ],
              ),
            ],
          ),

          /// Insights
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: XRoutes.insights,
                // ?month=2026-10 opens that month; ?period=day opens today (links from Home).
                builder: (context, state) => InsightsScreen(
                  month: state.uri.queryParameters['month'],
                  period: state.uri.queryParameters['period'],
                ),
              ),
            ],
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

/// -- The page that was open (e.g. after a web refresh or a deep link) while the app was still loading, so it can
/// be reopened once loading is done instead of going to Home.
class _RedirectMemory {
  String? resumeAt;
}

/// Guest mode: the screens of the demo library (and the plans), never Administration or the library setup.
bool _guestMayOpen(String location) => XRoutes.isLibraryRoute(location) || location == XRoutes.plans;

/// Entry screens that are never "resumed".
bool _isEntry(String location) =>
    XRoutes.publicRoutes.contains(location) ||
    location == XRoutes.loading ||
    location == XRoutes.onboarding ||
    location == XRoutes.accessDenied ||
    location == XRoutes.reactivate ||
    location == XRoutes.chooseRole ||
    location == XRoutes.completeProfile ||
    location == XRoutes.moveToMobile ||
    location == XRoutes.resetPassword ||
    location == XRoutes.maintenance ||
    location == XRoutes.updateRequired;

/// Screens that work in any role once signed in (payments, the role picker).
bool _alwaysAllowed(String location) =>
    location == XRoutes.chooseRole ||
    location == XRoutes.changePassword ||
    location == XRoutes.webPay ||
    location.startsWith('/payment/');

/// Owner-only pages (subscription, plans, payments to EDOX, team, library profile, shifts, bin, setup) and pages that
/// need a permission. Staff are sent Home from them; the database refuses the actions anyway.
bool _staffMayOpen(LibraryModel library, String location) {
  const ownerOnly = [
    XRoutes.subscription,
    XRoutes.team,
    XRoutes.libraryProfile,
    XRoutes.shifts,
    XRoutes.bin,
    XRoutes.plans,
    XRoutes.onboarding,
    XRoutes.biometric,
    '/payment/',
  ];
  if (ownerOnly.any(location.startsWith)) return false;
  if (location.startsWith(XRoutes.insights)) return library.canSee(StaffPermission.viewInsights);
  if (location.startsWith(XRoutes.expenses)) return library.canSee(StaffPermission.manageExpenses);
  if (location.startsWith(XRoutes.reminders) || location.startsWith(XRoutes.announcements)) {
    return library.canSee(StaffPermission.sendAnnouncements);
  }
  if (location == XRoutes.memberNew) return library.canSee(StaffPermission.addMembers);
  return true;
}

/// -- The redirect rule, for tests: where a user at [location] is sent (null = stays).
@visibleForTesting
String? appRedirect(Ref ref, String location, {bool addingLibrary = false}) =>
    _redirect(ref, location, addingLibrary: addingLibrary);

/// -- Where the user may be right now. Returns a new location, or null to stay.
/// [addingLibrary]: the library setup screen was opened from "Add New Library".
String? _redirect(
  Ref ref,
  String location, {
  bool addingLibrary = false,
  String? fullLocation,
  _RedirectMemory? memory,
}) {
  String? goTo(String target) => location == target ? null : target;

  /// While loading, remember the page that was asked for.
  String? wait() {
    if (memory != null && !_isEntry(location)) memory.resumeAt = fullLocation ?? location;
    return goTo(XRoutes.loading);
  }

  /// After loading, reopen the remembered page (if it is allowed in this app).
  // The remembered page stays until another page is opened (a late refresh may run on /loading once more).
  String? resume(bool Function(String) allowed) {
    final target = memory?.resumeAt;
    return target != null && allowed(target) ? target : null;
  }

  if (memory?.resumeAt != null && !_isEntry(location) && (fullLocation ?? location) != memory!.resumeAt) {
    memory.resumeAt = null;
  }

  /// The website's payment page signs the user in itself (one-time token from the app).
  if (location == XRoutes.webPay) return null;

  /// Signed out: Guest mode. The demo library opens straight away (no login wall); the sign-in screens stay open.
  if (ref.read(currentUserIdProvider) == null) {
    final public = XRoutes.publicRoutes.contains(location);
    if (!ref.read(guestModeProvider)) {
      memory?.resumeAt = null;
      return public ? null : XRoutes.start;
    }
    if (public && location != XRoutes.start) {
      memory?.resumeAt = null;
      return null;
    }
    // The demo library loads first (screens need the open library). Signing out lands on Home (XGuestGate).
    if (ref.read(currentLibraryProvider) == null) return wait();
    if (location == XRoutes.loading) return resume(_guestMayOpen) ?? XRoutes.home;
    return _guestMayOpen(location) ? null : goTo(XRoutes.home);
  }

  /// A password reset link was opened: set the new password first.
  if (ref.read(passwordRecoveryProvider)) return goTo(XRoutes.resetPassword);

  /// Android / iOS older than the minimum version set by Administration.
  if (ref.read(updateRequiredProvider)) return goTo(XRoutes.updateRequired);
  if (location == XRoutes.updateRequired) return XRoutes.start;

  /// The library setup steps stay open until "Finish" (the library already exists after step 1, and the roles
  /// reload meanwhile).
  if (location == XRoutes.onboarding && ref.read(onboardingLibraryProvider) != null) return null;

  /// Roles of this account (one login for everyone).
  final roles = ref.read(myRolesProvider);
  // Right after login the roles reload (the account changed) and still hold the signed-out (empty) value: wait for
  // the real one. A plain refresh (app back to the front, e.g. after the location permission popup) keeps the
  // screen: sending it to /loading would throw away what the user was typing (library setup).
  // Coming from Guest mode the old value is the demo role: wait for the real one too.
  if (!roles.hasValue ||
      roles.value!.isDemo ||
      (roles.isReloading && roles.value!.isEmpty && !roles.value!.needsMobile && !roles.value!.needsPhoneLogin)) {
    return wait();
  }

  /// An old email / Google account moves to mobile login first (mobile number + password; its data stays).
  if (roles.value!.needsPhoneLogin) {
    memory?.resumeAt = null;
    return goTo(XRoutes.moveToMobile);
  }
  if (location == XRoutes.moveToMobile) return XRoutes.start;

  /// A new Google account adds its mobile number first ("Create your ID").
  if (roles.value!.needsMobile) {
    memory?.resumeAt = null;
    return goTo(XRoutes.completeProfile);
  }

  /// Maintenance closes the library app (owners and staff); Administration keeps working.
  final config = ref.read(appConfigProvider).value ?? AppConfig.fallback;
  if (roles.value!.isEmpty) {
    // No role: "Create your library" (and a note for staff whose owner has not added them yet).
    memory?.resumeAt = null;
    ref.read(guestReturnProvider.notifier).clear(); // a new account starts with the library setup
    return goTo(config.maintenanceMode ? XRoutes.maintenance : XRoutes.onboarding);
  }
  if (location == XRoutes.onboarding && addingLibrary) return null; // "Add New Library"
  if (_alwaysAllowed(location)) return null;

  final role = ref.read(resolvedRoleProvider);
  if (role == null) {
    // Several roles and none chosen yet: the role picker.
    return goTo(XRoutes.chooseRole);
  }

  /// Administration app.
  if (role.isAdministration) {
    final inAdministration = location.startsWith(XRoutes.administration);
    if (inAdministration) return null;
    if (ref.read(supportLibraryProvider) != null && XRoutes.isLibraryRoute(location)) return null;
    if (location == XRoutes.loading) {
      final again = resume((t) => t.startsWith(XRoutes.administration));
      if (again != null) return again;
    }
    return XRoutes.administration;
  }

  /// Library app (owner or staff).
  if (config.maintenanceMode) return goTo(XRoutes.maintenance);
  if (location == XRoutes.maintenance) return XRoutes.home;

  final libraries = ref.read(myLibrariesProvider);
  final library = ref.read(currentLibraryProvider);
  // Still loading (or reloading without the open library yet): wait, keeping the page that was asked for.
  if (!libraries.hasValue || (libraries.isLoading && library == null)) return wait();
  if (library == null) return goTo(XRoutes.chooseRole); // the remembered library is gone

  if (library.isSuspended) {
    memory?.resumeAt = null;
    return goTo(XRoutes.reactivate);
  }
  // After the grace period only the Reactivate screen (and plans) can be used. During the grace period the app
  // opens read-only (nothing can be changed; the database refuses it too) and the owner can pay.
  if (library.isLocked(config.graceDays)) {
    memory?.resumeAt = null;
    return location == XRoutes.reactivate || location == XRoutes.plans ? null : XRoutes.reactivate;
  }
  if (library.isStaff && !_staffMayOpen(library, location)) return XRoutes.home;
  final atEntry = _isEntry(location) || location.startsWith(XRoutes.administration);

  /// Just signed in from Guest mode: back to the screen where the guest was asked to create an account. It is
  /// forgotten once the user opens another page (a late refresh may still run on /loading once it is open).
  final back = ref.read(guestReturnProvider);
  if (back != null) {
    final allowed = XRoutes.isLibraryRoute(back) && !(library.isStaff && !_staffMayOpen(library, back));
    if (atEntry && allowed) return back;
    if (!allowed || (!atEntry && location != back)) ref.read(guestReturnProvider.notifier).clear();
  }
  if (!atEntry) return null;
  if (location == XRoutes.loading) {
    final again = resume((t) => !t.startsWith(XRoutes.administration));
    if (again != null) return again;
  }
  return XRoutes.home;
}
