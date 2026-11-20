/// -- Route paths used across the app.
class XRoutes {
  XRoutes._();

  /// Start, login and app state
  static const String start = '/';
  static const String adminLogin = '/login';
  static const String administrationLogin = '/administration/login';
  static const String otp = '/otp';
  static const String loading = '/loading';
  static const String accessDenied = '/access-denied';
  static const String onboarding = '/onboarding';
  static const String reactivate = '/reactivate';
  static const String plans = '/plans';
  static const String notifications = '/notifications';

  /// Library Admin tabs
  static const String home = '/home';
  static const String manage = '/manage';
  static const String insights = '/insights';
  static const String expenses = '/expenses';
  static const String settings = '/settings';

  /// Manage
  static const String members = '/manage/members';
  static const String memberNew = '/manage/members/new';
  static String member(String id) => '/manage/members/$id';
  static String memberEdit(String id) => '/manage/members/$id/edit';
  static const String seats = '/manage/seats';
  static const String lockers = '/manage/lockers';
  static const String reminders = '/manage/reminders';
  static const String announcements = '/manage/announcements';

  /// Settings
  static const String libraryProfile = '/settings/profile';
  static const String shifts = '/settings/shifts';
  static const String team = '/settings/team';
  static const String subscription = '/settings/subscription';
  static const String bin = '/settings/bin';
  static const String support = '/settings/support';

  /// Administration app
  static const String administration = '/administration';
  static const String adminLibraries = '/administration/libraries';
  static String adminLibrary(String id) => '/administration/libraries/$id';
  static const String adminPlans = '/administration/plans';
  static const String adminPlanEdit = '/administration/plans/edit';
  static const String adminSupport = '/administration/support';
  static const String adminAnnounce = '/administration/announce';
  static const String adminSettings = '/administration/settings';

  /// Routes reachable before signing in.
  static const publicRoutes = {start, adminLogin, administrationLogin, otp};

  /// Routes of the Library Admin app (also opened read-only by Administration for support).
  static bool isLibraryRoute(String location) =>
      [home, manage, insights, expenses, settings, notifications].any(location.startsWith);
}
