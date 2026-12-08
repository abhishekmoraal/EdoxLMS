/// -- Route paths used across the app.
class XRoutes {
  XRoutes._();

  /// Start, login and app state
  static const String start = '/';
  static const String login = '/login';

  /// "Old account? Login with email" (IDs made with an email before mobile login) and its email reset link.
  static const String emailLogin = '/login/email';
  static const String emailForgotPassword = '/forgot-password/email';

  /// An old email account adds its mobile number and a password before the app opens.
  static const String moveToMobile = '/move-to-mobile';
  static const String signUp = '/signup';
  static const String completeProfile = '/complete-profile';
  static const String forgotPassword = '/forgot-password';
  static const String checkEmail = '/check-email';

  /// Opened by the password reset link (signed in only to set the new password).
  static const String resetPassword = '/reset-password';

  /// Settings > Change password (any role).
  static const String changePassword = '/account/password';
  static const String chooseRole = '/choose-role';
  static const String maintenance = '/maintenance';
  static const String updateRequired = '/update-required';
  static const String loading = '/loading';
  static const String accessDenied = '/access-denied';
  static const String onboarding = '/onboarding';
  static const String reactivate = '/reactivate';
  static const String plans = '/plans';

  /// Payments: the status of one order, and the website's page opened from the app ("Payment on web").
  static String payment(String orderId, {String? failed, bool fromApp = false}) {
    final query = {'failed': ?failed, if (fromApp) 'from': 'app'};
    return Uri(path: '/payment/$orderId', queryParameters: query.isEmpty ? null : query).toString();
  }

  static const String webPay = '/pay';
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
  static String seat(String id) => '/manage/seats/$id';
  static String seatGroup(String name) => '/manage/seats/group/${Uri.encodeComponent(name)}';
  static const String lockers = '/manage/lockers';
  static const String reminders = '/manage/reminders';
  static const String announcements = '/manage/announcements';
  static const String attendance = '/manage/attendance';
  static const String biometric = '/manage/biometric';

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

  /// The library list filtered to a group (LibraryGroup.name, e.g. 'expired').
  static String adminLibrariesIn(String group) => '$adminLibraries?group=$group';
  static const String adminPlans = '/administration/plans';
  static const String adminPlanEdit = '/administration/plans/edit';

  /// A plan's offers (the plan is passed as `extra`).
  static const String adminPlanOffers = '/administration/plans/offers';
  static const String adminSupport = '/administration/support';
  static const String adminAnnounce = '/administration/announce';
  static const String adminSettings = '/administration/settings';
  static const String adminBiometric = '/administration/biometric';
  static const String adminRevenue = '/administration/revenue';
  static const String adminMessageOwners = '/administration/message-owners';
  static const String adminTeam = '/administration/team';
  static const String adminAudit = '/administration/audit';
  static const String adminBackup = '/administration/backup';

  /// Routes reachable before signing in.
  static const publicRoutes = {
    start,
    login,
    emailLogin,
    signUp,
    forgotPassword,
    emailForgotPassword,
    checkEmail,
    webPay,
  };

  /// Deep link back into the app after paying on the website ("Back to app").
  static const String appSubscriptionLink = 'edoxlibrary://app/settings/subscription';

  /// Routes of the Library Admin app (also opened read-only by Administration for support).
  static bool isLibraryRoute(String location) =>
      [home, manage, insights, expenses, settings, notifications].any(location.startsWith);
}
