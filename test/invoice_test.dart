import 'dart:async';
import 'dart:convert';

import 'package:edoxlms/common/widgets/buttons/async_button.dart';
import 'package:edoxlms/data/repositories/members/invoice_repository.dart';
import 'package:edoxlms/data/repositories/members/member_repository.dart';
import 'package:edoxlms/features/library/controllers/library_controller.dart';
import 'package:edoxlms/features/library/models/library_model.dart';
import 'package:edoxlms/features/attendance/controllers/attendance_controller.dart';
import 'package:edoxlms/features/members/controllers/member_controller.dart';
import 'package:edoxlms/features/members/models/invoice_model.dart';
import 'package:edoxlms/features/members/models/member_model.dart';
import 'package:edoxlms/features/members/screens/invoices/widgets/invoice_card.dart';
import 'package:edoxlms/features/members/screens/invoices/widgets/invoice_pdf.dart';
import 'package:edoxlms/features/members/screens/member_details/member_details.dart';
import 'package:edoxlms/utils/constants/enums.dart';
import 'package:edoxlms/utils/helpers/launcher_helper.dart';
import 'package:edoxlms/utils/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

const invoiceId = '5f0c2a8e-1b7d-4c3e-9a10-7d2b9c6e4f11';
const memberId = '9a3e7c51-2d4b-4f8a-b6c0-1e5d8f2a7b93';
final uuid = RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}');

/// An invoice row as the database returns it (snapshot written at payment time).
Map<String, dynamic> invoiceRow({
  String id = invoiceId,
  String paidAt = '2026-11-21T04:30:00Z',
  Map<String, dynamic>? member,
  List<Map<String, dynamic>>? items,
  double total = 1200,
  String method = 'upi',
}) => {
  'id': id,
  'member_id': memberId,
  'invoice_date': paidAt,
  'total': total,
  'data_snapshot': {
    'library': {'name': 'Shiv Library', 'address': 'Main Road, Patna', 'owner_mobile': '919900000011'},
    'member':
        member ??
        {
          'full_name': 'Ravi Kumar',
          'mobile': '9876500011',
          'alt_mobile': '9876500012',
          'email': 'ravi@example.com',
          'address': 'Boring Road',
          'gender': 'male',
          'aadhaar_masked': 'XXXX-XXXX-1234',
          'locker': 'L4',
        },
    'payment': {'paid_at': paidAt, 'kind': 'new', 'method': method, 'months': 1, 'collected_by': 'Owner A'},
    'items':
        items ??
        [
          {
            'shift_name': 'Morning',
            'seat_label': 'A1',
            'plan': 'Monthly',
            'start_date': '2026-11-21',
            'end_date': '2026-12-20',
            'amount': 500,
          },
          {
            'shift_name': 'Evening',
            'seat_label': 'A3',
            'plan': 'Quarterly',
            'start_date': '2026-12-01',
            'end_date': '2027-02-28',
            'amount': 700,
          },
        ],
  },
};

LibraryModel library({String role = 'owner', Map<String, bool> permissions = const {}}) => LibraryModel.fromJson({
  'id': 'lib1',
  'name': 'Shiv Library',
  'address': 'Main Road, Patna',
  'is_trial': false,
  'access_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
  'role': role,
  'permissions': permissions,
});

class FakeInvoiceRepository extends InvoiceRepository {
  FakeInvoiceRepository(this.invoices) : super(testSupabaseClient());

  final List<InvoiceModel> invoices;
  final logged = <String>[];

  List<InvoiceModel> _sorted() => [...invoices]..sort((a, b) => b.invoiceDate.compareTo(a.invoiceDate));

  @override
  Future<List<InvoiceModel>> fetchMemberInvoices(String memberId) async => _sorted();

  @override
  Future<InvoiceModel?> fetchLatest(String memberId) async => _sorted().firstOrNull;

  @override
  Future<void> logAction(String invoiceId, String action) async => logged.add(action);
}

/// A payment that "creates" its invoice like the database trigger does.
class FakeMemberRepository extends MemberRepository {
  FakeMemberRepository(this.onPayment) : super(testSupabaseClient());

  final void Function() onPayment;

  @override
  Future<void> addShift(String memberId, {required String shiftId, String? seatId, required PlanInput plan}) async =>
      onPayment();
}

/// The words printed in an uncompressed PDF, joined with spaces.
String pdfText(List<int> bytes) =>
    RegExp(r'\[\((.*?)\)\]TJ').allMatches(latin1.decode(bytes)).map((m) => m.group(1)).join(' ');

void main() {
  group('Invoice content', () {
    test('a member with 2 shifts has 2 lines, each with its own dates, and the right total', () {
      final invoice = InvoiceModel.fromJson(invoiceRow());
      expect(invoice.items, hasLength(2));
      expect(invoice.items.map((i) => i.amount).reduce((a, b) => a + b), invoice.total);
      expect(invoice.total, 1200);
      expect(invoice.items[0].period, '21 Nov 2026 to 20 Dec 2026');
      expect(invoice.items[1].period, '01 Dec 2026 to 28 Feb 2027');
      expect(invoice.dateLabel, '21 Nov 2026, 10:00 AM'); // India time
      expect(invoice.shiftsLabel, 'Morning · Seat A1, Evening · Seat A3');
      expect(invoice.method, PaymentMethod.upi);
      expect(invoice.collectedBy, 'Owner A');
    });

    test('empty optional fields are left out, never shown as null or -', () {
      final invoice = InvoiceModel.fromJson(
        invoiceRow(
          member: {'full_name': 'Asha', 'mobile': '9876500013', 'email': '', 'alt_mobile': 'null', 'address': '-'},
          items: [
            {'shift_name': 'Night', 'start_date': '2026-11-21', 'end_date': '2026-12-20', 'amount': 800},
          ],
          total: 800,
        ),
      );
      expect(invoice.memberFields, [('Mobile', '+91 98765 00013')]);
      expect(invoice.items.single.seatLabel, isNull);
      expect(invoice.items.single.plan, 'Monthly'); // from the plan length when no plan name was saved
      final text = invoice.whatsAppText();
      expect(text, isNot(contains('null')));
      expect(text, isNot(contains('Seat')));
    });

    test('old invoices keep their details: they come only from the snapshot', () {
      // The member was later renamed, moved and lost the locker; the invoice row is unchanged.
      final invoice = InvoiceModel.fromJson(invoiceRow());
      expect(invoice.memberName, 'Ravi Kumar');
      expect(invoice.locker, 'L4');
      expect(invoice.items.first.seatLabel, 'A1');
    });

    test('WhatsApp text has one line per shift, the total and no invoice number or id', () {
      final text = InvoiceModel.fromJson(invoiceRow()).whatsAppText();
      expect(
        text,
        'Hello Ravi Kumar, payment received at Shiv Library.\n'
        'Date: 21 Nov 2026, 10:00 AM\n'
        'Morning – Seat A1 – 21 Nov 2026 to 20 Dec 2026 – ₹500\n'
        'Evening – Seat A3 – 01 Dec 2026 to 28 Feb 2027 – ₹700\n'
        'Total: ₹1,200 (UPI)\n'
        'Thank you!',
      );
      expect(uuid.hasMatch(text), isFalse);
      expect(text.toLowerCase(), isNot(contains('invoice')));
    });

    test('WhatsApp link opens the member number with the text encoded (₹ and new lines)', () {
      const text = 'Total: ₹1,200 (UPI)\nThank you!';
      for (final mobile in ['9876500011', '+91 98765 00011', '919876500011', '09876500011']) {
        final uri = XLauncher.whatsAppUri(mobile, text);
        expect(uri.host, 'wa.me');
        expect(uri.path, '/919876500011');
        expect(uri.queryParameters['text'], text);
      }
      final raw = XLauncher.whatsAppUri('9876500011', text).toString();
      expect(raw, contains('%E2%82%B9')); // ₹
      expect(raw, contains('%0A')); // new line
      expect(raw, isNot(contains(' ')));
    });
  });

  group('Invoice PDF', () {
    test('is a PDF with the member and shifts, and no invoice number or id', () async {
      final bytes = await XInvoicePdf.build(InvoiceModel.fromJson(invoiceRow()), compress: false);
      expect(latin1.decode(bytes).startsWith('%PDF'), isTrue);
      final content = pdfText(bytes);
      expect(content, contains('Ravi Kumar'));
      expect(content, contains('Morning A1 Monthly 21 Nov 2026 20 Dec 2026 Rs. 500'));
      expect(content, contains('Evening A3 Quarterly 01 Dec 2026 28 Feb 2027 Rs. 700'));
      expect(content, contains('Total Rs. 1,200'));
      expect(content, contains('Thank you for choosing Shiv Library'));
      expect(content, contains('XXXX-XXXX-1234'));
      expect(content, contains('Generated by EDOX Library'));
      expect(content, isNot(contains(invoiceId)));
      expect(content, isNot(contains(memberId)));
      expect(content.toLowerCase(), isNot(contains('invoice no')));
    });

    test('leaves out empty fields', () async {
      final bytes = await XInvoicePdf.build(
        InvoiceModel.fromJson(invoiceRow(member: {'full_name': 'Asha', 'mobile': '9876500013'})),
        compress: false,
      );
      final content = pdfText(bytes);
      expect(content, contains('Name Asha Mobile +91 98765 00013'));
      for (final label in ['Email', 'Aadhaar', 'Locker', 'Alternate', 'Gender', 'Notes', 'null', ' - ']) {
        expect(content, isNot(contains(label)), reason: label);
      }
    });

    test('file name has the member and date, no id', () {
      expect(XInvoicePdf.fileName(InvoiceModel.fromJson(invoiceRow())), 'Payment-Ravi-Kumar-21-Nov-2026.pdf');
    });
  });

  group('Invoice screens', () {
    Future<List<Override>> overrides(LibraryModel lib, {List<Override> extra = const []}) async => [
      ...await baseOverrides(),
      currentLibraryProvider.overrideWithValue(lib),
      currentLibraryIdProvider.overrideWithValue(lib.id),
      ...extra,
    ];

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('invoice card shows date, shifts, total and method (${mode.name} mode)', (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: await overrides(library()),
            child: MaterialApp(
              theme: XAppTheme.lightTheme,
              darkTheme: XAppTheme.darkTheme,
              themeMode: mode,
              home: Scaffold(
                body: ListView(
                  children: [
                    XInvoiceCard(invoice: InvoiceModel.fromJson(invoiceRow())),
                    XInvoicePreview(invoice: InvoiceModel.fromJson(invoiceRow())),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(find.text('21 Nov 2026, 10:00 AM'), findsWidgets);
        expect(find.text('Morning · Seat A1, Evening · Seat A3'), findsOneWidget);
        expect(find.text('₹1,200'), findsWidgets);
        expect(find.text('Paid by UPI'), findsOneWidget);
        expect(find.textContaining(invoiceId), findsNothing);
        expect(find.textContaining('null'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('WhatsApp buttons are off without a mobile number', (tester) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: XInvoiceCard(invoice: InvoiceModel.fromJson(invoiceRow(member: {'full_name': 'Asha'}))),
        ),
        await overrides(library()),
      );
      expect(find.text('No mobile number'), findsOneWidget);
      final buttons = tester.widgetList<OutlinedButton>(find.byWidgetPredicate((w) => w is OutlinedButton)).toList();
      expect(buttons[0].onPressed, isNull); // Send on WhatsApp
      expect(buttons[1].onPressed, isNull); // Share PDF on WhatsApp
      expect(buttons[2].onPressed, isNotNull); // View / Download PDF
    });

    testWidgets('staff without "collect fees" can only view invoices', (tester) async {
      await pumpScreen(
        tester,
        Scaffold(body: XInvoiceCard(invoice: InvoiceModel.fromJson(invoiceRow()))),
        await overrides(library(role: 'staff', permissions: {'add_members': true})),
      );
      final buttons = tester.widgetList<OutlinedButton>(find.byWidgetPredicate((w) => w is OutlinedButton)).toList();
      expect(buttons[0].onPressed, isNull);
      expect(buttons[1].onPressed, isNull);
      expect(buttons[2].onPressed, isNotNull);
      expect(find.textContaining('Sending needs the "Collect fees" permission'), findsOneWidget);
    });

    testWidgets('a new invoice shows in member details right after the payment', (tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      addTearDown(tester.view.reset);
      final invoices = [InvoiceModel.fromJson(invoiceRow())];
      final invoiceRepository = FakeInvoiceRepository(invoices);
      final member = MemberModel.fromJson({
        'id': memberId,
        'full_name': 'Ravi Kumar',
        'mobile': '9876500011',
        'gender': 'male',
        'member_shifts': const [],
        'created_at': '2026-11-01T10:00:00Z',
      });
      await pumpScreen(
        tester,
        const MemberDetailsScreen(memberId: memberId),
        await overrides(
          library(),
          extra: [
            invoiceRepositoryProvider.overrideWithValue(invoiceRepository),
            memberRepositoryProvider.overrideWithValue(
              FakeMemberRepository(
                () => invoices.add(
                  InvoiceModel.fromJson(
                    invoiceRow(
                      id: 'new',
                      paidAt: '2026-11-22T12:00:00Z',
                      total: 900,
                      items: [
                        {
                          'shift_name': 'Night',
                          'seat_label': 'B2',
                          'start_date': '2026-11-22',
                          'end_date': '2026-12-21',
                          'amount': 900,
                        },
                      ],
                    ),
                  ),
                ),
              ),
            ),
            memberProvider(memberId).overrideWith((ref) async => member),
            memberPaymentsProvider(memberId).overrideWith((ref) async => const []),
            memberHistoryProvider(memberId).overrideWith((ref) async => const []),
            memberAttendanceProvider.overrideWith((ref, key) async => const {}),
            attendanceDeviceProvider.overrideWith((ref, id) async => null),
          ],
        ),
      );
      await tester.scrollUntilVisible(find.byType(XInvoiceCard), 300);
      expect(find.text('Invoices'), findsOneWidget);
      expect(find.byType(XInvoiceCard), findsOneWidget);

      final container = ProviderScope.containerOf(tester.element(find.byType(MemberDetailsScreen)));
      await container
          .read(memberControllerProvider)
          .addShift(
            memberId,
            shiftId: 'n',
            plan: const PlanInput(months: 1, method: PaymentMethod.cash),
          );
      await tester.pumpAndSettle();

      expect(find.byType(XInvoiceCard), findsNWidgets(2));
      // Newest first.
      final first = tester.widget<XInvoiceCard>(find.byType(XInvoiceCard).first);
      expect(first.invoice.shiftsLabel, 'Night · Seat B2');
      expect(first.invoice.memberMobile, '9876500011');
    });

    testWidgets('a double tap on Save runs the payment once', (tester) async {
      var payments = 0;
      final done = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: XAsyncButton(
              label: 'Save',
              onPressed: () async {
                payments++;
                await done.future;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
      await tester.pump();
      done.complete();
      await tester.pumpAndSettle();
      expect(payments, 1);
    });
  });
}
