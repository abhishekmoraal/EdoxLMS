import '../../dashboard/models/dashboard_models.dart';

/// -- One day's numbers plus monthly income vs expenses (from the library_insights RPC).
class InsightsSummary {
  const InsightsSummary({
    required this.membersJoined,
    required this.feesCollected,
    required this.renewals,
    required this.expiries,
    required this.expiringMembers,
    required this.incomeVsExpenses,
  });

  final int membersJoined, renewals, expiries;
  final double feesCollected;
  final List<String> expiringMembers;
  final List<MonthAmount> incomeVsExpenses;

  factory InsightsSummary.fromJson(Map<String, dynamic> json) {
    return InsightsSummary(
      membersJoined: json['members_joined'] as int? ?? 0,
      feesCollected: (json['fees_collected'] as num?)?.toDouble() ?? 0,
      renewals: json['renewals'] as int? ?? 0,
      expiries: json['expiries'] as int? ?? 0,
      expiringMembers: ((json['expiring_members'] as List?) ?? const [])
          .map((e) => (e as Map)['full_name'] as String)
          .toList(),
      incomeVsExpenses: ((json['income_vs_expenses'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(MonthAmount.fromJson)
          .toList(),
    );
  }
}
