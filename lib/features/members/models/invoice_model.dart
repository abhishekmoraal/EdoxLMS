import '../../../utils/constants/enums.dart';
import '../../../utils/helpers/helper_function.dart';

/// Text of a snapshot field, or null when it is empty ("", "null", "-"), so empty fields are left out.
String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty || text == 'null' || text == '-' || text == '—') return null;
  return text;
}

/// -- One line of an invoice: a shift paid for, with its seat, plan, dates and amount.
class InvoiceItem {
  const InvoiceItem({
    required this.shiftName,
    this.seatLabel,
    this.plan,
    this.startDate,
    this.endDate,
    this.amount = 0,
  });

  final String shiftName;
  final String? seatLabel, plan;
  final DateTime? startDate, endDate;
  final double amount;

  /// "21 Nov 2026 to 20 Dec 2026"
  String? get period {
    if (startDate == null || endDate == null) return null;
    return '${InvoiceModel.formatDate(startDate!)} to ${InvoiceModel.formatDate(endDate!)}';
  }

  factory InvoiceItem.fromJson(Map<String, dynamic> json, {String? defaultPlan}) {
    return InvoiceItem(
      shiftName: _text(json['shift_name']) ?? 'Shift',
      seatLabel: _text(json['seat_label']),
      plan: _text(json['plan']) ?? defaultPlan,
      startDate: XHelperFunctions.parseDbDate(_text(json['start_date'])),
      endDate: XHelperFunctions.parseDbDate(_text(json['end_date'])),
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// -- The invoice of one payment. Built only from the snapshot saved at payment time, so it never changes when the
/// member is edited, unassigned or expires. It has no invoice number, and its ids are never shown.
class InvoiceModel {
  const InvoiceModel({
    required this.id,
    this.memberId,
    required this.invoiceDate,
    required this.total,
    required this.libraryName,
    this.libraryAddress,
    this.ownerMobile,
    required this.memberName,
    this.memberMobile,
    this.altMobile,
    this.email,
    this.address,
    this.gender,
    this.aadhaarMasked,
    this.locker,
    this.method = PaymentMethod.other,
    this.collectedBy,
    this.notes,
    this.items = const [],
  });

  /// Used only to load and log actions; never printed.
  final String id;
  final String? memberId;
  final DateTime invoiceDate;
  final double total;
  final String libraryName, memberName;
  final String? libraryAddress, ownerMobile;
  final String? memberMobile, altMobile, email, address, gender, aadhaarMasked, locker;
  final PaymentMethod method;
  final String? collectedBy, notes;
  final List<InvoiceItem> items;

  static const selectColumns = 'id, member_id, invoice_date, total, data_snapshot';

  static String formatDate(DateTime date) => XHelperFunctions.getFormattedDate(date);

  /// Payment date and time in India: "21 Nov 2026, 09:05 PM".
  String get dateLabel => XHelperFunctions.formatInIndia(invoiceDate, 'dd MMM yyyy, hh:mm a');

  bool get hasMobile => memberMobile != null;

  /// "Morning · Seat A1, Evening · Seat A2"
  String get shiftsLabel =>
      items.map((i) => '${i.shiftName}${i.seatLabel != null ? ' · Seat ${i.seatLabel}' : ''}').join(', ');

  /// Member details that were entered (label, value), in print order.
  List<(String, String)> get memberFields => [
    if (memberMobile != null) ('Mobile', XHelperFunctions.formatPhone(memberMobile!)),
    if (altMobile != null) ('Alternate mobile', XHelperFunctions.formatPhone(altMobile!)),
    if (email != null) ('Email', email!),
    if (address != null) ('Address', address!),
    if (gender != null) ('Gender', gender!),
    if (aadhaarMasked != null) ('Aadhaar', aadhaarMasked!),
    if (locker != null) ('Locker', locker!),
  ];

  /// Text for WhatsApp: one line per shift, then the total.
  String whatsAppText() {
    final lines = <String>[
      'Hello $memberName, payment received at $libraryName.',
      'Date: $dateLabel',
      for (final i in items)
        [
          i.shiftName,
          if (i.seatLabel != null) 'Seat ${i.seatLabel}',
          if (i.period != null) i.period!,
          XHelperFunctions.formatRupees(i.amount),
        ].join(' – '),
      'Total: ${XHelperFunctions.formatRupees(total)} (${method.label})',
      'Thank you!',
    ];
    return lines.join('\n');
  }

  /// "Monthly", "Quarterly" ... when the payment has no plan name.
  static String? planName(int? months) => switch (months) {
    null => null,
    1 => 'Monthly',
    3 => 'Quarterly',
    6 => 'Half-yearly',
    12 => 'Yearly',
    _ => '$months months',
  };

  factory InvoiceModel.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> part(Map<String, dynamic> snapshot, String key) =>
        (snapshot[key] as Map?)?.cast<String, dynamic>() ?? const {};
    final snapshot = (json['data_snapshot'] as Map?)?.cast<String, dynamic>() ?? const {};
    final library = part(snapshot, 'library');
    final member = part(snapshot, 'member');
    final payment = part(snapshot, 'payment');
    final plan = _text(payment['plan']) ?? planName((payment['months'] as num?)?.toInt());
    final gender = _text(member['gender']);

    return InvoiceModel(
      id: json['id'] as String? ?? '',
      memberId: json['member_id'] as String?,
      invoiceDate: DateTime.parse((json['invoice_date'] ?? payment['paid_at']) as String),
      total: ((json['total'] ?? payment['total'] ?? 0) as num).toDouble(),
      libraryName: _text(library['name']) ?? 'Library',
      libraryAddress: _text(library['address']),
      ownerMobile: _text(library['owner_mobile']),
      memberName: _text(member['full_name']) ?? 'Member',
      memberMobile: _text(member['mobile']),
      altMobile: _text(member['alt_mobile']),
      email: _text(member['email']),
      address: _text(member['address']),
      gender: gender == null ? null : Gender.fromValue(gender).label,
      aadhaarMasked: _text(member['aadhaar_masked']),
      locker: _text(member['locker']),
      method: PaymentMethod.fromValue(_text(payment['method'])),
      collectedBy: _text(payment['collected_by']),
      notes: _text(payment['notes']),
      items: [
        for (final item in ((snapshot['items'] as List?) ?? const []).cast<Map>())
          InvoiceItem.fromJson(item.cast<String, dynamic>(), defaultPlan: plan),
      ],
    );
  }
}
