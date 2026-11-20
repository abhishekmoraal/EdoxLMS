import '../../../utils/helpers/helper_function.dart';
import '../../members/models/member_model.dart';

/// -- Numbers for the Home dashboard (from the library_dashboard RPC).
class DashboardSummary {
  const DashboardSummary({
    required this.canSeeMoney,
    this.monthlyRevenue,
    this.todayRevenue,
    this.pendingFees,
    required this.totalMembers,
    required this.activeMembers,
    required this.totalSeats,
    required this.expiredPlans,
    this.revenueByMonth = const [],
    this.expiredWithSeat = const [],
    this.recentActivities = const [],
  });

  final bool canSeeMoney;
  final double? monthlyRevenue, todayRevenue, pendingFees;
  final int totalMembers, activeMembers, totalSeats, expiredPlans;
  final List<MonthAmount> revenueByMonth;
  final List<ExpiredSeatHolder> expiredWithSeat;
  final List<MemberEventModel> recentActivities;

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    double? money(String key) => (json[key] as num?)?.toDouble();
    List<Map<String, dynamic>> list(String key) => ((json[key] as List?) ?? const []).cast<Map<String, dynamic>>();
    return DashboardSummary(
      canSeeMoney: json['can_see_money'] as bool? ?? false,
      monthlyRevenue: money('monthly_revenue'),
      todayRevenue: money('today_revenue'),
      pendingFees: money('pending_fees'),
      totalMembers: json['total_members'] as int? ?? 0,
      activeMembers: json['active_members'] as int? ?? 0,
      totalSeats: json['total_seats'] as int? ?? 0,
      expiredPlans: json['expired_plans'] as int? ?? 0,
      revenueByMonth: list('revenue_by_month').map(MonthAmount.fromJson).toList(),
      expiredWithSeat: list('expired_with_seat').map(ExpiredSeatHolder.fromJson).toList(),
      recentActivities: list('recent_activities').map(MemberEventModel.fromJson).toList(),
    );
  }
}

/// -- An amount for a month ("2026-11").
class MonthAmount {
  const MonthAmount({required this.month, required this.amount, this.secondAmount = 0});

  final String month;
  final double amount;

  /// Expenses, in the income vs expenses chart.
  final double secondAmount;

  /// "Nov"
  String get shortLabel => XHelperFunctions.getFormattedDate(DateTime.parse('$month-01'), format: 'MMM');

  factory MonthAmount.fromJson(Map<String, dynamic> json) {
    return MonthAmount(
      month: json['month'] as String,
      amount: ((json['amount'] ?? json['income']) as num?)?.toDouble() ?? 0,
      secondAmount: (json['expenses'] as num?)?.toDouble() ?? 0,
    );
  }
}

class ExpiredSeatHolder {
  const ExpiredSeatHolder({required this.id, required this.fullName, required this.seat, this.planEnd});

  final String id, fullName, seat;
  final DateTime? planEnd;

  factory ExpiredSeatHolder.fromJson(Map<String, dynamic> json) {
    return ExpiredSeatHolder(
      id: json['id'] as String,
      fullName: json['full_name'] as String,
      seat: json['seat'] as String,
      planEnd: XHelperFunctions.parseDbDate(json['plan_end']),
    );
  }
}

/// -- In-app notification (daily summary, Administration announcements, replies ...).
class NotificationModel {
  const NotificationModel({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.readAt,
  });

  final String id, kind, title, body;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get isRead => readAt != null;

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    return NotificationModel(
      id: json['id'] as String,
      kind: json['kind'] as String,
      title: json['title'] as String,
      body: json['body'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      readAt: json['read_at'] == null ? null : DateTime.parse(json['read_at'] as String),
    );
  }
}
