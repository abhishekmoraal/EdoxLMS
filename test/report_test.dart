import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:edoxlms/features/reports/controllers/report_controller.dart';
import 'package:edoxlms/features/reports/models/report_model.dart';
import 'package:edoxlms/features/reports/screens/widgets/report_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

/// A report as the library_report database function returns it.
final report = LibraryReport.fromJson({
  'library_name': 'Priyas Library',
  'summary': {'income': 1500, 'expenses': 1400, 'salaries': 6000, 'active_members': 3},
  'payments': [
    {
      'member_name': 'Priyas Moral',
      'mobile': '9536559530',
      'shift': 'Morning, Evening',
      'seat': 'A5, A5',
      'paid_at': '2026-11-20T23:55:08.656422+00:00', // 21 Nov in India
      'amount': 900,
      'method': 'cash',
      'start_date': '2026-11-21',
      'end_date': '2026-12-20',
    },
    {
      'member_name': 'अनीता शर्मा',
      'mobile': '7078307732',
      'shift': 'Morning',
      'seat': null,
      'paid_at': '2026-11-21T00:41:32+00:00',
      'amount': 300,
      'method': 'upi',
      'start_date': '2026-11-21',
      'end_date': '2026-12-20',
    },
  ],
  'expenses': [
    {'date': '2026-11-21', 'category': 'Electricity', 'amount': 1400, 'note': null},
  ],
  'salaries': [
    {'date': '2026-11-05', 'staff_name': 'Ramesh', 'amount': 6000, 'note': 'Paid up to 30 Nov 2026'},
  ],
});

Map<String, String> unzip(List<int> bytes) => {
  for (final file in ZipDecoder().decodeBytes(bytes)) file.name: utf8.decode(file.content as List<int>),
};

void main() {
  group('Report period and file name', () {
    test('a month covers the whole month', () {
      final period = ReportPeriod.month(DateTime(2026, 11, 17));
      expect(period.from, DateTime(2026, 11, 1));
      expect(period.to, DateTime(2026, 11, 30));
      expect(XReport.fileName('Priyas Library', period, 'xlsx'), 'Priyas_Library_Report_Nov-2026.xlsx');
    });

    test('a range uses both dates; a reversed range is refused', () {
      final period = ReportPeriod.range(DateTime(2026, 11, 1), DateTime(2026, 11, 15));
      expect(XReport.fileName('Priyas Library', period, 'zip'), 'Priyas_Library_Report_01-11-2026_to_15-11-2026.zip');
      expect(() => ReportPeriod.range(DateTime(2026, 11, 15), DateTime(2026, 11, 1)), throwsA(isA<String>()));
    });

    test('profit = income − expenses − staff salary', () {
      expect(report.profit, 1500 - 1400 - 6000);
      expect(report.activeMembers, 3);
    });
  });

  group('Excel file', () {
    final files = unzip(XReportFiles.excel(report));

    test('has 4 sheets in order', () {
      final workbook = files['xl/workbook.xml']!;
      final names = RegExp(r'<sheet name="([^"]+)"').allMatches(workbook).map((m) => m.group(1)).toList();
      expect(names, ['Summary', 'Members &amp; Payments', 'Expenses', 'Staff Salaries']);
      for (var i = 1; i <= 4; i++) {
        expect(files.containsKey('xl/worksheets/sheet$i.xml'), isTrue);
      }
    });

    test('header rows are bold; amounts are ₹ numbers; dates are dd-MM-yyyy in India time', () {
      final summary = files['xl/worksheets/sheet1.xml']!;
      expect(summary, contains('<c r="A1" t="inlineStr" s="1"><is><t xml:space="preserve">Total Income (₹)</t>'));
      expect(summary, contains('<c r="D2" s="2"><v>-5900.0</v></c>')); // profit
      expect(summary, contains('<c r="E2"><v>3</v></c>')); // active members (not ₹)
      expect(files['xl/styles.xml'], contains('<b/>'));
      expect(files['xl/styles.xml'], contains('₹'));

      final payments = files['xl/worksheets/sheet2.xml']!;
      expect(payments, contains('>21-11-2026<')); // paid 23:55 UTC on 20 Nov = 21 Nov in India
      expect(payments, contains('<c r="F2" s="2"><v>900.0</v></c>'));
      expect(payments, contains('अनीता शर्मा'));
      expect(payments, contains('>Cash<'));
    });

    test('empty values are empty cells, never "null"', () {
      final payments = files['xl/worksheets/sheet2.xml']!;
      expect(payments, isNot(contains('D3'))); // no seat
      final expenses = files['xl/worksheets/sheet3.xml']!;
      expect(expenses, isNot(contains('D2'))); // no note
      for (final xml in files.values) {
        expect(xml, isNot(contains('>null<')));
      }
    });
  });

  group('CSV zip', () {
    final files = ZipDecoder().decodeBytes(XReportFiles.csvZip(report));

    test('has the 4 CSV files, UTF-8 with BOM, same columns', () {
      expect(files.map((f) => f.name).toList(), [
        'Summary.csv',
        'Members_Payments.csv',
        'Expenses.csv',
        'Staff_Salaries.csv',
      ]);
      for (final file in files) {
        final bytes = file.content as List<int>;
        expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF], reason: file.name);
      }
      final payments = utf8.decode((files[1].content as List<int>).skip(3).toList());
      expect(
        payments.split('\n').first.trim(),
        'Member Name,Mobile,Shift,Seat Number,Payment Date,Amount Paid (₹),Payment Method,Validity Start,Validity End',
      );
      expect(payments, contains('अनीता शर्मा,7078307732,Morning,,21-11-2026,300,UPI,21-11-2026,20-12-2026'));
      expect(payments, isNot(contains('null')));
      final salaries = utf8.decode((files[3].content as List<int>).skip(3).toList());
      expect(salaries, contains('Ramesh,05-11-2026,6000,Paid up to 30 Nov 2026'));
    });
  });

  group('Download Report sheet', () {
    Future<void> open(WidgetTester tester, {required bool administration}) async {
      await pumpScreen(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => XReportSheet.show(context, libraryId: 'lib1', administration: administration),
              child: const Text('open'),
            ),
          ),
        ),
        await baseOverrides(),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('library admin: Month or Range, then Download', (tester) async {
      await open(tester, administration: false);
      expect(find.text('Download Report'), findsOneWidget);
      expect(find.text('Month'), findsWidgets);
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Download CSV'), findsNothing);

      await tester.tap(find.text('Range'));
      await tester.pumpAndSettle();
      expect(find.text('From date'), findsOneWidget);
      expect(find.text('To date'), findsOneWidget);
    });

    testWidgets('Administration: Download Excel and Download CSV', (tester) async {
      await open(tester, administration: true);
      expect(find.text('Download Excel'), findsOneWidget);
      expect(find.text('Download CSV'), findsOneWidget);
    });
  });
}
