import 'package:edoxlms/utils/constants/enums.dart';
import 'package:edoxlms/features/dashboard/models/dashboard_models.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/members/models/member_model.dart';
import 'package:edoxlms/features/members/screens/widgets/plan_fields.dart';
import 'package:edoxlms/features/subscription/models/plan_models.dart';
import 'package:edoxlms/utils/helpers/helper_function.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> shiftRow(String type, int daysLeft, {String? seat}) {
  final today = XHelperFunctions.todayInIndia();
  return {
    'id': 'ms-$type',
    'shift_id': type,
    'seat_id': seat == null ? null : 'seat-$seat',
    'seat': seat == null ? null : {'label': seat},
    'start_date': XHelperFunctions.toDbDate(today.subtract(const Duration(days: 20))),
    'end_date': XHelperFunctions.toDbDate(today.add(Duration(days: daysLeft))),
    'plan_label': 'Monthly',
    'shift': {
      'type': type,
      'name': type == 'morning' ? 'Morning' : 'Evening',
      'start_time': type == 'morning' ? '07:00:00' : '14:00:00',
      'end_time': type == 'morning' ? '14:00:00' : '19:00:00',
      'default_fee': 500,
      'enabled': true,
    },
  };
}

MemberModel member({List<Map<String, dynamic>> shifts = const []}) => MemberModel.fromJson({
  'id': 'm1',
  'full_name': 'Rahul Sharma',
  'mobile': '9876500001',
  'gender': 'male',
  'member_shifts': shifts,
  'created_at': '2026-11-01T10:00:00Z',
});

void main() {
  group('MemberModel status and filters (per shift)', () {
    test('active, expiring within 7 days, expired', () {
      expect(member(shifts: [shiftRow('morning', 20)]).status, MemberStatus.active);
      expect(member(shifts: [shiftRow('morning', 7)]).status, MemberStatus.expiringSoon);
      expect(member(shifts: [shiftRow('morning', 0)]).status, MemberStatus.expiringSoon);
      expect(member(shifts: [shiftRow('morning', -1)]).status, MemberStatus.expired);
    });

    test('each shift has its own dates: one expired, one active', () {
      final m = member(
        shifts: [
          shiftRow('morning', -2, seat: 'A1'),
          shiftRow('evening', 15, seat: 'A1'),
        ],
      );
      expect(m.status, MemberStatus.active);
      expect(m.matches(MemberFilter.expired), isTrue);
      expect(m.matches(MemberFilter.active), isTrue);
      expect(m.matches(MemberFilter.expiringSoon), isFalse);
      expect(m.shifts.map((s) => s.shift.name), ['Morning', 'Evening']);
    });

    test('unassigned = an active shift without a seat', () {
      expect(member(shifts: [shiftRow('morning', 10)]).matches(MemberFilter.unassigned), isTrue);
      expect(member(shifts: [shiftRow('morning', 10, seat: 'A1')]).matches(MemberFilter.unassigned), isFalse);
      expect(member(shifts: [shiftRow('morning', -3)]).matches(MemberFilter.unassigned), isFalse);
    });

    test('search by name, mobile, seat or shift; place label', () {
      final m = member(
        shifts: [
          shiftRow('morning', 5, seat: 'A1'),
          shiftRow('evening', 5),
        ],
      );
      expect(m.matchesSearch('rahul'), isTrue);
      expect(m.matchesSearch('98765'), isTrue);
      expect(m.matchesSearch('a1'), isTrue);
      expect(m.matchesSearch('evening'), isTrue);
      expect(m.matchesSearch('priya'), isFalse);
      expect(m.placeLabel, 'Morning · A1, Evening · no seat');
    });
  });

  test('withMobile finds the student who already has a number (not the one being edited)', () {
    final asha = member(shifts: [shiftRow('morning', 5)]);
    expect(MemberModel.withMobile([asha], '9876500001')?.fullName, 'Rahul Sharma');
    expect(MemberModel.withMobile([asha], '9876500001', exceptId: asha.id), isNull);
    expect(MemberModel.withMobile([asha], '9000000000'), isNull);
  });

  group('LibraryModel permissions', () {
    LibraryModel library(String role, Map<String, bool> permissions) => LibraryModel.fromJson({
      'id': 'lib',
      'name': 'Shiv Library',
      'address': 'Main Road',
      'is_trial': true,
      'access_until': DateTime.now().add(const Duration(days: 10)).toUtc().toIso8601String(),
      'role': role,
      'permissions': permissions,
    });

    test('owner can do everything, staff only what was given', () {
      final owner = library('owner', {});
      final staff = library('staff', {'collect_fees': true});
      expect(owner.can(StaffPermission.editFees), isTrue);
      expect(staff.can(StaffPermission.collectFees), isTrue);
      expect(staff.can(StaffPermission.editFees), isFalse);
      expect(owner.isActive, isTrue);
    });

    test('Administration support view is read-only', () {
      final support = library('owner', {}).copyWith(role: LibraryRole.support);
      expect(support.isReadOnly, isTrue);
      expect(support.can(StaffPermission.addMembers), isFalse);
    });
  });

  test('PlanDraft computes fee and end date, and sends only changed values', () {
    final draft = PlanDraft(defaultStart: DateTime(2026, 11, 15))..months = 3;
    expect(draft.fee(500), 1500);
    expect(draft.end, DateTime(2027, 2, 14));
    final input = draft.toInput();
    expect(input.fee, isNull);
    expect(input.start, isNull);
    expect(input.planLabel, 'Quarterly');

    draft.feeOverride = 1200;
    expect(draft.fee(500), 1200);
    expect(draft.toInput().fee, 1200);
  });

  test('DashboardSummary reads the RPC result', () {
    final summary = DashboardSummary.fromJson({
      'can_see_money': true,
      'monthly_revenue': 3300,
      'today_revenue': 800.5,
      'pending_fees': 500,
      'total_members': 3,
      'active_members': 2,
      'total_seats': 30,
      'expired_plans': 1,
      'revenue_by_month': [
        {'month': '2026-10', 'amount': 1000},
        {'month': '2026-11', 'amount': 3300},
      ],
      'expired_with_seat': [
        {'id': 'm1', 'full_name': 'Rahul', 'seat': 'A1', 'plan_end': '2026-11-01'},
      ],
      'recent_activities': [
        {
          'kind': 'payment',
          'details': {'amount': 500, 'months': 1},
          'actor_name': 'Ravi',
          'created_at': '2026-11-20T10:00:00Z',
          'member_name': 'Rahul',
          'member_id': 'm1',
        },
      ],
    });
    expect(summary.monthlyRevenue, 3300);
    expect(summary.todayRevenue, 800.5);
    expect(summary.revenueByMonth.last.shortLabel, 'Nov');
    expect(summary.expiredWithSeat.single.seat, 'A1');
    expect(summary.recentActivities.single.title, 'Paid ₹500 for 1 month');
  });

  test('SubscriptionPlanModel round-trips included seats, prices and the extra-seat fee', () {
    final plan = SubscriptionPlanModel.fromJson({
      'id': 'p1',
      'name': 'Basic',
      'prices': {'1': 149, '12': 1499},
      'included_seats': 50,
      'allow_extra_seats': true,
      'extra_seat_fee': 2,
      'max_extra_seats': null,
      'is_active': true,
      'sort_order': 0,
    });
    expect(plan.durations, [1, 12]);
    expect(plan.maxSeats, isNull); // no cap on extra seats
    expect(plan.summary, '50 seats included · ₹2 per extra seat per month');
    expect(plan.toJson()['prices'], {'1': 149.0, '12': 1499.0});
    expect(plan.toJson()['included_seats'], 50);
  });
}
