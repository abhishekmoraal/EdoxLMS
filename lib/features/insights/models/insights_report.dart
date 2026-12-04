import '../../../utils/constants/enums.dart';
import '../../../utils/helpers/helper_function.dart';

/// -- Day, week, month or a custom range (India dates, both days included).
enum InsightsPeriodType { day, week, month, custom }

class InsightsPeriod {
  const InsightsPeriod._(this.type, this.from, this.to);

  factory InsightsPeriod.day(DateTime day) => InsightsPeriod._(InsightsPeriodType.day, _date(day), _date(day));

  /// Monday to Sunday of the week of [day].
  factory InsightsPeriod.week(DateTime day) {
    final monday = _date(day).subtract(Duration(days: day.weekday - 1));
    return InsightsPeriod._(InsightsPeriodType.week, monday, monday.add(const Duration(days: 6)));
  }

  factory InsightsPeriod.month(DateTime day) =>
      InsightsPeriod._(InsightsPeriodType.month, DateTime(day.year, day.month), DateTime(day.year, day.month + 1, 0));

  factory InsightsPeriod.custom(DateTime from, DateTime to) =>
      InsightsPeriod._(InsightsPeriodType.custom, _date(from), _date(to.isBefore(from) ? from : to));

  /// The same kind of period containing [day].
  factory InsightsPeriod.of(InsightsPeriodType type, DateTime day) => switch (type) {
    InsightsPeriodType.day => InsightsPeriod.day(day),
    InsightsPeriodType.week => InsightsPeriod.week(day),
    InsightsPeriodType.month => InsightsPeriod.month(day),
    InsightsPeriodType.custom => InsightsPeriod.custom(day, day),
  };

  final InsightsPeriodType type;
  final DateTime from, to;

  static DateTime _date(DateTime d) => DateTime(d.year, d.month, d.day);

  int get days => to.difference(from).inDays + 1;

  /// The period before / after (same length; months move by a calendar month).
  InsightsPeriod shift(int direction) => switch (type) {
    InsightsPeriodType.month => InsightsPeriod.month(DateTime(from.year, from.month + direction)),
    _ => InsightsPeriod._(type, from.add(Duration(days: days * direction)), to.add(Duration(days: days * direction))),
  };

  /// "Today", "Sat, 21 Nov 2026", "16 – 22 Nov 2026", "November 2026", "01 Nov – 15 Nov 2026"
  String label(DateTime today) {
    String f(DateTime d, String format) => XHelperFunctions.getFormattedDate(d, format: format);
    return switch (type) {
      InsightsPeriodType.day => from == _date(today) ? 'Today' : f(from, 'EEE, dd MMM yyyy'),
      InsightsPeriodType.month => f(from, 'MMMM yyyy'),
      _ =>
        from.year == to.year
            ? '${f(from, 'dd MMM')} – ${f(to, 'dd MMM yyyy')}'
            : '${f(from, 'dd MMM yyyy')} – ${f(to, 'dd MMM yyyy')}',
    };
  }

  /// "vs yesterday", "vs last week", "vs last month", "vs previous 15 days"
  String get comparedTo => switch (type) {
    InsightsPeriodType.day => 'vs previous day',
    InsightsPeriodType.week => 'vs previous week',
    InsightsPeriodType.month => 'vs previous month',
    InsightsPeriodType.custom => 'vs previous $days day${days == 1 ? '' : 's'}',
  };

  @override
  bool operator ==(Object other) => other is InsightsPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// -- Totals of one period.
class InsightsTotals {
  const InsightsTotals({
    this.income = 0,
    this.expenses = 0,
    this.salaries = 0,
    this.newMembers = 0,
    this.renewals = 0,
    this.payments = 0,
    this.payingMembers = 0,
  });

  final double income, expenses, salaries;
  final int newMembers, renewals, payments, payingMembers;

  /// Income − expenses − staff salaries.
  double get profit => income - expenses - salaries;

  /// Average paid per paying member.
  double get averageFee => payingMembers == 0 ? 0 : income / payingMembers;

  factory InsightsTotals.fromJson(Map<String, dynamic>? json) {
    final j = json ?? const {};
    double money(String k) => (j[k] as num?)?.toDouble() ?? 0;
    int count(String k) => (j[k] as num?)?.toInt() ?? 0;
    return InsightsTotals(
      income: money('income'),
      expenses: money('expenses'),
      salaries: money('salaries'),
      newMembers: count('new_members'),
      renewals: count('renewals'),
      payments: count('payments'),
      payingMembers: count('paying_members'),
    );
  }
}

/// -- A payment of the period.
class InsightsPayment {
  const InsightsPayment({
    required this.id,
    this.memberId,
    required this.memberName,
    required this.kind,
    required this.method,
    required this.amount,
    required this.paidAt,
    this.shifts = const [],
  });

  final String id, memberName, kind;
  final String? memberId;
  final PaymentMethod method;
  final double amount;
  final DateTime paidAt;
  final List<String> shifts;

  bool get isNew => kind == 'new';

  factory InsightsPayment.fromJson(Map<String, dynamic> json) => InsightsPayment(
    id: json['id'] as String,
    memberId: json['member_id'] as String?,
    memberName: json['member_name'] as String? ?? 'Member',
    kind: json['kind'] as String? ?? 'new',
    method: PaymentMethod.fromValue(json['method'] as String?),
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    paidAt: DateTime.parse(json['paid_at'] as String),
    shifts: ((json['shifts'] as List?) ?? const []).cast<String>(),
  );
}

/// -- An expense (or staff salary) of the period.
class InsightsExpense {
  const InsightsExpense({
    required this.date,
    required this.category,
    required this.amount,
    this.note,
    this.isSalary = false,
  });

  final DateTime date;
  final String category;
  final double amount;
  final String? note;
  final bool isSalary;

  factory InsightsExpense.fromJson(Map<String, dynamic> json) => InsightsExpense(
    date: XHelperFunctions.parseDbDate(json['date'])!,
    category: json['category'] as String? ?? '',
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    note: json['note'] as String?,
    isSalary: json['is_salary'] as bool? ?? false,
  );
}

/// -- Money grouped by payment method, by new / renewal, or by shift.
class InsightsBucket {
  const InsightsBucket({required this.key, required this.amount, required this.count});

  final String key;
  final double amount;
  final int count;

  factory InsightsBucket.fromJson(Map<String, dynamic> json) => InsightsBucket(
    key: json['key'] as String? ?? '',
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    count: (json['count'] as num?)?.toInt() ?? 0,
  );
}

/// -- A seat (booked by a member, or empty).
class InsightsSeat {
  const InsightsSeat({required this.seatId, required this.seatLabel, this.memberId, this.memberName});

  final String seatId, seatLabel;
  final String? memberId, memberName;

  factory InsightsSeat.fromJson(Map<String, dynamic> json) => InsightsSeat(
    seatId: json['seat_id'] as String,
    seatLabel: json['seat_label'] as String? ?? '',
    memberId: json['member_id'] as String?,
    memberName: json['member_name'] as String?,
  );
}

/// -- Seats booked in one shift today.
class InsightsShiftOccupancy {
  const InsightsShiftOccupancy({required this.shiftId, required this.shiftName, this.booked = const []});

  final String shiftId, shiftName;
  final List<InsightsSeat> booked;

  factory InsightsShiftOccupancy.fromJson(Map<String, dynamic> json) => InsightsShiftOccupancy(
    shiftId: json['shift_id'] as String,
    shiftName: json['shift_name'] as String? ?? '',
    booked: ((json['booked'] as List?) ?? const []).cast<Map<String, dynamic>>().map(InsightsSeat.fromJson).toList(),
  );
}

/// -- A member in a list (expiring, expired, lapsed), with the shift and date when there is one.
class InsightsMember {
  const InsightsMember({required this.memberId, required this.memberName, this.shiftName, this.endDate});

  final String memberId, memberName;
  final String? shiftName;
  final DateTime? endDate;

  factory InsightsMember.fromJson(Map<String, dynamic> json) => InsightsMember(
    memberId: json['member_id'] as String,
    memberName: json['member_name'] as String? ?? 'Member',
    shiftName: json['shift_name'] as String?,
    endDate: XHelperFunctions.parseDbDate(json['end_date']),
  );
}

/// -- One month of the 6-month trend.
class InsightsMonth {
  const InsightsMonth({required this.month, this.income = 0, this.expenses = 0, this.newMembers = 0});

  /// First day of the month.
  final DateTime month;
  final double income, expenses;
  final int newMembers;

  String get shortLabel => XHelperFunctions.getFormattedDate(month, format: 'MMM');

  factory InsightsMonth.fromJson(Map<String, dynamic> json) {
    final parts = (json['month'] as String).split('-');
    return InsightsMonth(
      month: DateTime(int.parse(parts[0]), int.parse(parts[1])),
      income: (json['income'] as num?)?.toDouble() ?? 0,
      expenses: (json['expenses'] as num?)?.toDouble() ?? 0,
      newMembers: (json['new_members'] as num?)?.toInt() ?? 0,
    );
  }
}

/// -- Everything the Insights screen shows for one period (library_insights_report).
class InsightsReport {
  const InsightsReport({
    required this.current,
    required this.previous,
    this.payments = const [],
    this.expenses = const [],
    this.byMethod = const [],
    this.byKind = const [],
    this.byShift = const [],
    this.totalSeats = 0,
    this.occupancy = const [],
    this.emptySeats = const [],
    this.activeMembers = 0,
    this.expiringSoon = const [],
    this.expired = const [],
    this.lapsed = const [],
    this.months = const [],
  });

  final InsightsTotals current, previous;
  final List<InsightsPayment> payments;
  final List<InsightsExpense> expenses;
  final List<InsightsBucket> byMethod, byKind, byShift;
  final int totalSeats;
  final List<InsightsShiftOccupancy> occupancy;
  final List<InsightsSeat> emptySeats;
  final int activeMembers;
  final List<InsightsMember> expiringSoon, expired, lapsed;
  final List<InsightsMonth> months;

  /// Plans that came due in the period: renewed ones vs ones that lapsed.
  int get dueCount => current.renewals + lapsed.length;

  /// Renewed share of the plans that came due (null when none came due).
  double? get renewalRate => dueCount == 0 ? null : current.renewals / dueCount;

  /// The shift with the most booked seats today.
  InsightsShiftOccupancy? get busiestShift {
    final booked = occupancy.where((o) => o.booked.isNotEmpty).toList();
    if (booked.isEmpty) return null;
    return booked.reduce((a, b) => b.booked.length > a.booked.length ? b : a);
  }

  factory InsightsReport.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) parse) =>
        ((json[key] as List?) ?? const []).cast<Map<String, dynamic>>().map(parse).toList();
    return InsightsReport(
      current: InsightsTotals.fromJson((json['current'] as Map?)?.cast<String, dynamic>()),
      previous: InsightsTotals.fromJson((json['previous'] as Map?)?.cast<String, dynamic>()),
      payments: list('payment_list', InsightsPayment.fromJson),
      expenses: list('expense_list', InsightsExpense.fromJson),
      byMethod: list('by_method', InsightsBucket.fromJson),
      byKind: list('by_kind', InsightsBucket.fromJson),
      byShift: list('by_shift', InsightsBucket.fromJson),
      totalSeats: (json['total_seats'] as num?)?.toInt() ?? 0,
      occupancy: list('occupancy', InsightsShiftOccupancy.fromJson),
      emptySeats: list('empty_seats', InsightsSeat.fromJson),
      activeMembers: (json['active_members'] as num?)?.toInt() ?? 0,
      expiringSoon: list('expiring_soon', InsightsMember.fromJson),
      expired: list('expired', InsightsMember.fromJson),
      lapsed: list('lapsed', InsightsMember.fromJson),
      months: list('months', InsightsMonth.fromJson),
    );
  }
}

/// -- "+12%", "−5%", "New" (nothing before), or null (nothing in either period).
String? insightsChange(num current, num previous) {
  if (previous == 0) return current == 0 ? null : 'New';
  final percent = ((current - previous) / previous.abs() * 100).round();
  if (percent == 0) return '0%';
  return percent > 0 ? '+$percent%' : '−${-percent}%';
}
