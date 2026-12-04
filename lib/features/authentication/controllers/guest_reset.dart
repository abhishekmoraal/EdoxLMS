import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../attendance/controllers/attendance_controller.dart';
import '../../biometric/controllers/biometric_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../expenses/controllers/expense_controller.dart';
import '../../insights/controllers/insights_controller.dart';
import '../../library/controllers/library_controller.dart';
import '../../members/controllers/member_controller.dart';
import '../../personalization/controllers/support_controller.dart';
import '../../seats/controllers/seat_controller.dart';
import '../../subscription/controllers/subscription_controller.dart';

/// -- Demo data and real data never mix. Riverpod keeps a provider's last value while it reloads, so when Guest
/// mode turns off (sign in / sign up) or on (sign out), every library data provider is rebuilt right away: at that
/// moment no library is open, so each one holds "nothing" instead of the other mode's data. (Also clears the real
/// library's data from memory after sign out.)
class XGuestReset {
  XGuestReset._();

  /// Library data that is rebuilt now (they read the open library, which is none during the switch).
  static final List<ProviderBase<Object?>> libraryData = [
    dashboardProvider,
    notificationsProvider,
    membersProvider,
    deletedMembersProvider,
    allShiftsProvider,
    shiftsProvider,
    seatsProvider,
    deletedSeatsProvider,
    assignmentsProvider,
    lockersProvider,
    lockerHoldersProvider,
    attendanceTodayProvider,
    attendanceQrProvider,
    staffProvider,
    salaryStaffProvider,
    salaryPaymentsProvider,
    customCategoriesProvider,
    supportMessagesProvider,
    announcementsProvider,
    currentSubscriptionProvider,
    scheduledChangeProvider,
    libraryOffersProvider,
    activePlansProvider,
    biometricDeviceProvider,
  ];

  /// Families keyed by a member, a month or a period: dropped (their demo keys never come back).
  static final List<ProviderOrFamily> families = [
    memberProvider,
    memberPaymentsProvider,
    memberHistoryProvider,
    memberBiometricProvider,
    attendanceDeviceProvider,
    expenseMonthsProvider,
    insightsProvider,
    subscriptionHistoryProvider,
  ];

  static void clear(WidgetRef ref) {
    for (final family in families) {
      ref.invalidate(family);
    }
    for (final provider in libraryData) {
      ref.invalidate(provider);
      ref.read(provider);
    }
  }
}
