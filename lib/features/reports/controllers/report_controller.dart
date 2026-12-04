import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/reports/report_repository.dart';
import '../../../utils/helpers/export_helper.dart';
import '../../../utils/helpers/file_saver/file_saver.dart';
import '../../../utils/helpers/helper_function.dart';
import '../../../utils/helpers/xlsx_helper.dart';
import '../models/report_model.dart';

enum ReportFormat { excel, csv }

final reportControllerProvider = Provider<ReportController>(ReportController.new);

class ReportController {
  ReportController(this._ref);

  final Ref _ref;

  /// Loads the report of one library and saves it (Android: Downloads; web: browser download).
  Future<XSavedFile> download(String libraryId, ReportPeriod period, ReportFormat format) async {
    final report = await _ref.read(reportRepositoryProvider).fetchReport(libraryId, period);
    return switch (format) {
      ReportFormat.excel => XFileSaver.save(
        XReportFiles.excel(report),
        XReport.fileName(report.libraryName, period, 'xlsx'),
        mimeType: XReportFiles.xlsxMime,
      ),
      ReportFormat.csv => XFileSaver.save(
        XReportFiles.csvZip(report),
        XReport.fileName(report.libraryName, period, 'zip'),
        mimeType: 'application/zip',
      ),
    };
  }
}

/// -- The 4 report tables, as an Excel file (4 sheets) or a .zip of 4 CSV files.
class XReportFiles {
  XReportFiles._();

  static const xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  static List<XSheet> sheets(LibraryReport report) {
    String istDate(DateTime time) => XReport.date(XHelperFunctions.toIndiaTime(time));
    String? date(DateTime? day) => day == null ? null : XReport.date(day);
    return [
      XSheet(
        name: 'Summary',
        headers: const [
          'Total Income (₹)',
          'Total Expenses (₹)',
          'Total Staff Salary (₹)',
          'Profit (₹)',
          'Active Members',
        ],
        rows: [
          [report.income, report.expensesTotal, report.salariesTotal, report.profit, report.activeMembers],
        ],
        rupeeColumns: const {0, 1, 2, 3},
      ),
      XSheet(
        name: 'Members & Payments',
        headers: const [
          'Member Name',
          'Mobile',
          'Shift',
          'Seat Number',
          'Payment Date',
          'Amount Paid (₹)',
          'Payment Method',
          'Validity Start',
          'Validity End',
        ],
        rows: [
          for (final p in report.payments)
            [
              p.memberName,
              p.mobile,
              p.shift,
              p.seat,
              istDate(p.paidAt),
              p.amount,
              p.method,
              date(p.startDate),
              date(p.endDate),
            ],
        ],
        rupeeColumns: const {5},
      ),
      XSheet(
        name: 'Expenses',
        headers: const ['Date', 'Category', 'Amount (₹)', 'Note'],
        rows: [
          for (final e in report.expenses) [XReport.date(e.date), e.name, e.amount, e.note],
        ],
        rupeeColumns: const {2},
      ),
      XSheet(
        name: 'Staff Salaries',
        headers: const ['Staff Name', 'Date', 'Amount (₹)', 'Note'],
        rows: [
          for (final s in report.salaries) [s.name, XReport.date(s.date), s.amount, s.note],
        ],
        rupeeColumns: const {2},
      ),
    ];
  }

  static Uint8List excel(LibraryReport report) => XXlsxHelper.build(sheets(report));

  /// File names inside the .zip, in sheet order.
  static const csvNames = ['Summary.csv', 'Members_Payments.csv', 'Expenses.csv', 'Staff_Salaries.csv'];

  /// A .zip with one CSV per sheet, UTF-8 with BOM (so ₹ and Hindi names open correctly in Excel).
  static Uint8List csvZip(LibraryReport report) {
    final archive = Archive();
    final all = sheets(report);
    for (var i = 0; i < all.length; i++) {
      final rows = [
        for (final row in all[i].rows) [for (final value in row) value is double ? _amount(value) : value],
      ];
      final csv = XExportHelper.toCsv(all[i].headers, rows);
      final bytes = [0xEF, 0xBB, 0xBF, ...utf8.encode(csv)];
      archive.addFile(ArchiveFile(csvNames[i], bytes.length, bytes));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// 300 -> "300", 99.5 -> "99.50"
  static String _amount(double value) => value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(2);
}
