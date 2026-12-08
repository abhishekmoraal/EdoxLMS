import '../../../features/authentication/models/user_roles.dart';
import '../../../utils/helpers/helper_function.dart';

/// -- The sample library a guest explores ("Demo Library"). Kept in memory only, rebuilt from today's date, never sent
/// to Supabase. Every id starts with "demo-", so demo rows can never be taken for real ones.
///
/// [tables] holds full rows (with the embedded rows the app's queries ask for, e.g. a member's shifts and locker);
/// [rpc] answers the read-only database functions the screens call.
class XDemoData {
  XDemoData._(this.tables, this._today);

  final Map<String, List<Map<String, dynamic>>> tables;
  final DateTime _today;

  static const libraryId = 'demo-library';
  static const libraryName = 'Demo Library';

  /// What a guest can open: the demo library, as its owner.
  static const roles = UserRoles(
    owned: [RoleLibrary(id: libraryId, name: libraryName)],
  );

  /// A demo id is never a real one (real ids are UUIDs).
  static bool isDemoId(String value) => value.startsWith('demo-');

  /// The demo library as `my_libraries` returns it: the guest is its owner, so every screen opens.
  static Map<String, dynamic> libraryJson(DateTime today) => {
    'id': libraryId,
    'name': libraryName,
    'address': 'Boring Road, Patna',
    'location': 'Patna',
    'is_trial': false,
    'plan_name': 'Demo',
    'access_until': today.add(const Duration(days: 365)).toUtc().toIso8601String(),
    'seat_limit': 100,
    'role': 'owner',
    'permissions': const {},
    'attendance_radius_m': 50,
  };

  factory XDemoData.build({DateTime? today}) {
    final day = today ?? XHelperFunctions.todayInIndia();
    String date(int offset) => XHelperFunctions.toDbDate(day.add(Duration(days: offset)));
    String at(int dayOffset, int hour, [int minute = 0]) =>
        DateTime(day.year, day.month, day.day + dayOffset, hour, minute).toUtc().toIso8601String();

    /// Shifts: Morning, Evening and Complete are on.
    final shifts = <Map<String, dynamic>>[
      _shift('complete', 'Complete', '07:00:00', '21:00:00', 1200, true),
      _shift('day', 'Day', '07:00:00', '19:00:00', 1000, false),
      _shift('morning', 'Morning', '07:00:00', '14:00:00', 600, true),
      _shift('evening', 'Evening', '14:00:00', '21:00:00', 600, true),
      _shift('night', 'Night', '21:00:00', '07:00:00', 800, false),
      _shift('night_phase_1', 'Night Phase 1', '21:00:00', '02:00:00', 500, false),
      _shift('night_phase_2', 'Night Phase 2', '02:00:00', '07:00:00', 500, false),
    ];
    Map<String, dynamic> shiftById(String id) => shifts.firstWhere((s) => s['id'] == id);

    /// Seats: row A (1–20) and the Girls group (1–10); A7 is under maintenance.
    final seats = <Map<String, dynamic>>[
      for (var n = 1; n <= 20; n++) _seat('A', n, 'A$n', maintenance: n == 7),
      for (var n = 1; n <= 10; n++) _seat('Girls', n, 'Girls-$n'),
    ];
    String seatId(String label) => seats.firstWhere((s) => s['label'] == label)['id'] as String;

    final lockers = [
      for (var n = 1; n <= 6; n++) {'id': 'demo-locker-$n', 'library_id': libraryId, 'label': 'L$n'},
    ];

    /// Members: name, mobile, gender, [shift, seat, days into the plan, days left], locker.
    final people = <(String, String, String, List<(String, String?, int, int)>, String?)>[
      ('Aarav Sharma', '9876500001', 'male', [('demo-shift-morning', 'A1', 20, 10)], 'demo-locker-1'),
      ('Priya Singh', '9876500002', 'female', [('demo-shift-complete', 'Girls-1', 25, 5)], 'demo-locker-2'),
      ('Rohan Kumar', '9876500003', 'male', [('demo-shift-evening', 'A1', 10, 20)], null),
      ('Ananya Gupta', '9876500004', 'female', [('demo-shift-morning', 'Girls-2', 28, 2)], null),
      ('Vikram Yadav', '9876500005', 'male', [('demo-shift-complete', 'A2', 40, -3)], null),
      (
        'Sneha Verma',
        '9876500006',
        'female',
        [('demo-shift-morning', 'Girls-3', 5, 25), ('demo-shift-evening', 'Girls-3', 5, 25)],
        'demo-locker-3',
      ),
      ('Karan Mehta', '9876500007', 'male', [('demo-shift-evening', 'A3', 15, 15)], null),
      ('Pooja Kumari', '9876500008', 'female', [('demo-shift-complete', null, 3, 27)], null),
      ('Aditya Raj', '9876500009', 'male', [('demo-shift-morning', 'A4', 32, -2)], null),
      ('Neha Jha', '9876500010', 'female', [('demo-shift-evening', 'Girls-4', 12, 18)], 'demo-locker-4'),
      ('Rahul Mishra', '9876500011', 'male', [('demo-shift-morning', 'A5', 60, -30)], null),
      ('Kavya Sinha', '9876500012', 'female', [('demo-shift-complete', 'Girls-5', 8, 22)], null),
    ];

    final members = <Map<String, dynamic>>[];
    final memberShifts = <Map<String, dynamic>>[];
    final payments = <Map<String, dynamic>>[];
    final events = <Map<String, dynamic>>[];
    for (var i = 0; i < people.length; i++) {
      final (name, mobile, gender, plans, locker) = people[i];
      final memberId = 'demo-member-${i + 1}';
      final rows = <Map<String, dynamic>>[];
      for (var j = 0; j < plans.length; j++) {
        final (shiftId, seat, into, left) = plans[j];
        final shift = shiftById(shiftId);
        final row = {
          'id': 'demo-ms-${i + 1}-$j',
          'library_id': libraryId,
          'member_id': memberId,
          'shift_id': shiftId,
          'seat_id': seat == null ? null : seatId(seat),
          'start_date': date(-into),
          'end_date': date(left),
          'plan_label': '1 month',
          'shift': {
            'type': shift['type'],
            'name': shift['name'],
            'start_time': shift['start_time'],
            'end_time': shift['end_time'],
            'default_fee': shift['default_fee'],
            'enabled': shift['enabled'],
          },
          'seat': seat == null ? null : {'label': seat},
          'member': {'full_name': name, 'mobile': mobile, 'deleted_at': null},
        };
        rows.add(row);
        memberShifts.add(row);
        payments.add({
          'id': 'demo-pay-${i + 1}-$j',
          'library_id': libraryId,
          'member_id': memberId,
          'kind': into > 30 ? 'renewal' : 'admission',
          'amount': shift['default_fee'],
          'method': i.isEven ? 'upi' : 'cash',
          'months': 1,
          'period_start': date(-into),
          'period_end': date(left),
          'plan_label': '1 month',
          'slot_name': shift['name'],
          'seat_label': seat,
          'collected_by_name': 'Demo Owner',
          'paid_at': at(-into, 10, 30),
        });
      }
      members.add({
        'id': memberId,
        'library_id': libraryId,
        'full_name': name,
        'mobile': mobile,
        'gender': gender,
        'email': '${name.split(' ').first.toLowerCase()}@example.com',
        'address': 'Patna',
        'notes': null,
        'locker_id': locker,
        'locker': locker == null ? null : {'label': lockers.firstWhere((l) => l['id'] == locker)['label']},
        'locker_assigned_at': locker == null ? null : at(-plans.first.$3, 10),
        'created_at': at(-plans.first.$3, 10),
        'deleted_at': null,
        'personal_data_removed_at': null,
        'member_shifts': rows,
      });
      events.add({
        'member_id': memberId,
        'member_name': name,
        'kind': 'joined',
        'details': {'slot': (plans.first.$1).replaceFirst('demo-shift-', '')},
        'actor_name': 'Demo Owner',
        'created_at': at(-plans.first.$3, 10),
      });
    }

    /// Attendance today: five members are in, one already left.
    final attendance = <Map<String, dynamic>>[
      for (final (i, hour, out) in [(1, 7, null), (2, 8, null), (4, 7, 13), (6, 9, null), (10, 7, null)])
        {
          'id': 'demo-att-$i',
          'library_id': libraryId,
          'member_id': 'demo-member-$i',
          'day': date(0),
          'check_in_at': at(0, hour, 5),
          'check_out_at': out == null ? null : at(0, out, 40),
          'source': i == 2 ? 'qr' : 'manual',
          'distance_m': null,
        },
    ];

    final categories = [
      for (final (i, name) in ['Electricity', 'Internet', 'Rent', 'Cleaning'].indexed)
        {'id': 'demo-cat-$i', 'library_id': libraryId, 'name': name},
    ];
    final expenses = [
      {
        'id': 'demo-exp-1',
        'library_id': libraryId,
        'category': 'Electricity',
        'amount': 3200,
        'notes': 'Bill',
        'spent_on': date(-6),
      },
      {
        'id': 'demo-exp-2',
        'library_id': libraryId,
        'category': 'Internet',
        'amount': 999,
        'notes': null,
        'spent_on': date(-10),
      },
      {
        'id': 'demo-exp-3',
        'library_id': libraryId,
        'category': 'Rent',
        'amount': 12000,
        'notes': null,
        'spent_on': date(-2),
      },
    ];
    final salaryStaff = [
      {
        'id': 'demo-salary-1',
        'library_id': libraryId,
        'name': 'Ramesh (caretaker)',
        'monthly_salary': 8000,
        'join_date': date(-200),
        'paid_up_to': date(-20),
      },
    ];

    final notifications = [
      {
        'id': 'demo-note-1',
        'user_id': '', // the guest has no user id

        'kind': 'daily_summary',
        'title': 'Daily summary',
        'body': '5 members came today. ₹1,800 collected. 2 plans end this week.',
        'created_at': at(-1, 21),
        'read_at': null,
      },
      {
        'id': 'demo-note-2',
        'user_id': '',
        'kind': 'platform',
        'title': 'Welcome to EDOX Library',
        'body': 'This is a demo. Create your account to start using your own library.',
        'created_at': at(-3, 10),
        'read_at': at(-2, 9),
      },
    ];

    final plans = [
      {
        'id': 'demo-plan-basic',
        'name': 'Basic',
        'description': 'For small libraries',
        'prices': {'1': 199, '3': 549, '12': 1999},
        'included_seats': 50,
        'allow_extra_seats': true,
        'extra_seat_fee': 5,
        'max_extra_seats': 50,
        'is_active': true,
        'sort_order': 1,
      },
      {
        'id': 'demo-plan-pro',
        'name': 'Pro',
        'description': 'For growing libraries',
        'prices': {'1': 399, '3': 1099, '12': 3999},
        'included_seats': 150,
        'allow_extra_seats': true,
        'extra_seat_fee': 4,
        'max_extra_seats': 200,
        'is_active': true,
        'sort_order': 2,
      },
    ];

    return XDemoData._({
      'libraries': [libraryJson(day)],
      'shifts': shifts,
      'seats': seats,
      'lockers': lockers,
      'members': members,
      'member_shifts': memberShifts,
      'payments': payments,
      'member_events': events,
      'attendance': attendance,
      'expense_categories': categories,
      'expenses': expenses,
      'salary_staff': salaryStaff,
      'notifications': notifications,
      'subscription_plans': plans,
      'library_staff': [
        {
          'id': 'demo-staff-1',
          'library_id': libraryId,
          'name': 'Suman (front desk)',
          'email': 'suman@example.com',
          'phone': '919876500099',
          'can_add_members': true,
          'can_collect_fees': true,
          'can_mark_attendance': true,
        },
      ],
      'library_subscriptions': [
        {
          'library_id': libraryId,
          'plan_id': 'demo-plan-basic',
          'is_trial': false,
          'status': 'active',
          'included_seats': 50,
          'extra_seats': 0,
          'starts_at': at(-30, 0),
          'ends_at': at(335, 0),
        },
      ],
    }, day);
  }

  static Map<String, dynamic> _shift(String type, String name, String start, String end, num fee, bool on) => {
    'id': 'demo-shift-$type',
    'library_id': libraryId,
    'type': type,
    'name': name,
    'start_time': start,
    'end_time': end,
    'default_fee': fee,
    'enabled': on,
  };

  static Map<String, dynamic> _seat(String series, int number, String label, {bool maintenance = false}) => {
    'id': 'demo-seat-${series.toLowerCase()}-$number',
    'library_id': libraryId,
    'series': series,
    'number': number,
    'label': label,
    'under_maintenance': maintenance,
    'deleted_at': null,
  };

  /* ---------------------------- Read-only functions ---------------------------------*/

  /// The answer of a read-only database function, or [notAvailable] when a guest may not call it.
  Object? rpc(String name, Map<String, dynamic> params) => switch (name) {
    'my_libraries' => [libraryJson(_today)],
    'library_dashboard' => _dashboard(),
    'library_insights_report' => _insights(),
    'get_attendance_qr' => {
      'code': 'EDOXATT1.demo-in.demo',
      'in_code': 'EDOXATT1.demo-in.demo',
      'out_code': 'EDOXATT1.demo-out.demo',
      'version': 1,
      'created_at': _today.toUtc().toIso8601String(),
    },
    'biometric_setup_allowed' => true,
    'get_biometric_device' => null,
    'member_biometric' => {'machine_enabled': false, 'id': null, 'on_machine': false, 'fingerprints': 0, 'pending': 0},
    'library_plan_offers' => const [],
    'is_platform_admin' => false,
    'session_is_active' => true,
    _ => notAvailable,
  };

  /// Marker: the function changes data (or is not part of the demo).
  static const notAvailable = Object();

  List<Map<String, dynamic>> get _activeShifts => [
    for (final ms in tables['member_shifts']!)
      if (!DateTime.parse(ms['end_date'] as String).isBefore(_today)) ms,
  ];

  Map<String, dynamic> _dashboard() {
    final payments = tables['payments']!;
    final month = DateTime(_today.year, _today.month);
    final monthly = payments
        .where((p) => !DateTime.parse(p['paid_at'] as String).isBefore(month))
        .fold<num>(0, (sum, p) => sum + (p['amount'] as num));
    final active = {for (final ms in _activeShifts) ms['member_id']};
    final members = tables['members']!;
    String key(int back) {
      final d = DateTime(_today.year, _today.month - back);
      return '${d.year}-${d.month.toString().padLeft(2, '0')}';
    }

    return {
      'can_see_money': true,
      'monthly_revenue': monthly,
      'today_revenue': 1800,
      'pending_fees': 2400,
      'total_members': members.length,
      'active_members': active.length,
      'total_seats': tables['seats']!.length,
      'expired_plans': members.length - active.length,
      'revenue_by_month': [
        for (final (back, amount) in [(5, 14200), (4, 16800), (3, 15900), (2, 18400), (1, 19650), (0, monthly)])
          {'month': key(back), 'amount': amount},
      ],
      'expired_with_seat': [
        for (final ms in tables['member_shifts']!)
          if (DateTime.parse(ms['end_date'] as String).isBefore(_today) && ms['seat'] != null)
            {
              'id': ms['member_id'],
              'full_name': (ms['member'] as Map)['full_name'],
              'seat': (ms['seat'] as Map)['label'],
              'plan_end': ms['end_date'],
            },
      ],
      'recent_activities': tables['member_events']!.take(5).toList(),
    };
  }

  Map<String, dynamic> _insights() {
    final active = _activeShifts;
    return {
      'current': {
        'income': 18400,
        'expenses': 16199,
        'payments': 14,
        'new_members': 4,
        'salaries': 8000,
        'renewals': 6,
        'paying_members': 12,
      },
      'previous': {
        'income': 16800,
        'expenses': 15100,
        'salaries': 8000,
        'payments': 12,
        'new_members': 3,
        'renewals': 5,
        'paying_members': 10,
      },
      'payment_list': [
        for (final p in tables['payments']!.take(8))
          {
            'id': p['id'],
            'member_id': p['member_id'],
            'member_name': (tables['members']!.firstWhere((m) => m['id'] == p['member_id']))['full_name'],
            'amount': p['amount'],
            'method': p['method'],
            'kind': p['kind'],
            'paid_at': p['paid_at'],
            'shifts': [p['slot_name']],
          },
      ],
      'expense_list': [
        for (final e in tables['expenses']!)
          {
            'amount': e['amount'],
            'category': e['category'],
            'date': e['spent_on'],
            'note': e['notes'],
            'is_salary': false,
          },
      ],
      'by_method': [
        {'key': 'upi', 'amount': 11200, 'count': 9},
        {'key': 'cash', 'amount': 7200, 'count': 5},
      ],
      'by_kind': [
        {'key': 'admission', 'amount': 7800, 'count': 6},
        {'key': 'renewal', 'amount': 10600, 'count': 8},
      ],
      'by_shift': [
        {'key': 'Morning', 'amount': 6000, 'count': 10},
        {'key': 'Evening', 'amount': 4800, 'count': 8},
        {'key': 'Complete', 'amount': 7600, 'count': 6},
      ],
      'total_seats': tables['seats']!.length,
      'occupancy': [
        for (final shift in tables['shifts']!.where((s) => s['enabled'] == true))
          {
            'shift_id': shift['id'],
            'shift_name': shift['name'],
            'booked': [
              for (final ms in active.where((ms) => ms['shift_id'] == shift['id'] && ms['seat_id'] != null))
                {
                  'seat_id': ms['seat_id'],
                  'seat_label': (ms['seat'] as Map)['label'],
                  'member_id': ms['member_id'],
                  'member_name': (ms['member'] as Map)['full_name'],
                },
            ],
          },
      ],
      'empty_seats': [
        for (final seat in tables['seats']!.where((s) => !active.any((ms) => ms['seat_id'] == s['id'])).take(6))
          {'seat_id': seat['id'], 'seat_label': seat['label'], 'member_id': null, 'member_name': null},
      ],
      'active_members': {for (final ms in active) ms['member_id']}.length,
      'expiring_soon': [
        for (final ms in active.where((ms) => DateTime.parse(ms['end_date'] as String).difference(_today).inDays <= 7))
          {
            'member_id': ms['member_id'],
            'member_name': (ms['member'] as Map)['full_name'],
            'shift_name': (ms['shift'] as Map)['name'],
            'end_date': ms['end_date'],
          },
      ],
      'expired': [
        for (final ms in tables['member_shifts']!.where(
          (ms) => DateTime.parse(ms['end_date'] as String).isBefore(_today),
        ))
          {
            'member_id': ms['member_id'],
            'member_name': (ms['member'] as Map)['full_name'],
            'shift_name': (ms['shift'] as Map)['name'],
            'end_date': ms['end_date'],
          },
      ],
      'lapsed': const [],
      'months': [
        for (final (back, income, spent, joined) in [(2, 15900, 14800, 3), (1, 16800, 15100, 3), (0, 18400, 16199, 4)])
          {
            'month': () {
              final d = DateTime(_today.year, _today.month - back);
              return '${d.year}-${d.month.toString().padLeft(2, '0')}';
            }(),
            'income': income,
            'expenses': spent,
            'new_members': joined,
          },
      ],
    };
  }
}
