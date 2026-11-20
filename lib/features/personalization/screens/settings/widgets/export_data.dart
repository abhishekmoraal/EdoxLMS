import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../data/repositories/library/library_repository.dart';
import '../../../../../utils/helpers/export_helper.dart';
import '../../../../../utils/helpers/helper_function.dart';
import '../../../../../utils/popups/loaders.dart';
import '../../../../library/models/library_model.dart';

/// -- CSV export of a library's data (opens in Excel / Google Sheets).
class XExportData {
  XExportData._();

  /// Full data, or only this month's payments and expenses ([monthOnly]).
  static Future<void> exportLibrary(WidgetRef ref, LibraryModel library, {bool monthOnly = false}) async {
    final today = XHelperFunctions.todayInIndia();
    final from = monthOnly ? DateTime(today.year, today.month) : null;
    final data = await ref.read(libraryRepositoryProvider).fetchExportData(library.id, from: from);
    final csv = buildLibraryCsv(library.name, data, includeMembers: true);
    final suffix = monthOnly ? XHelperFunctions.getFormattedDate(today, format: 'yyyy-MM') : 'all';
    await XExportHelper.shareCsv('${_fileName(library.name)}-$suffix.csv', csv);
    XLoaders.successSnackBar(title: 'Export ready');
  }

  static String _fileName(String name) => name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').toLowerCase();

  /// One CSV with a section per table.
  static String buildLibraryCsv(
    String libraryName,
    Map<String, List<Map<String, dynamic>>> data, {
    bool includeMembers = true,
  }) {
    String? nested(Map<String, dynamic> row, String key, String field) => (row[key] as Map?)?[field] as String?;
    return XExportHelper.sectionsToCsv({
      'Library: $libraryName': (
        const ['Exported on'],
        [
          [XHelperFunctions.formatDateTime(DateTime.now())],
        ],
      ),
      if (includeMembers)
        'Members': (
          const [
            'Name',
            'Mobile',
            'Gender',
            'Alt mobile',
            'Email',
            'Address',
            'Shifts (seat, from - to)',
            'Locker',
            'Notes',
            'Joined',
            'In bin',
          ],
          [
            for (final m in data['members'] ?? const <Map<String, dynamic>>[])
              [
                m['full_name'],
                m['mobile'],
                m['gender'],
                m['alt_mobile'],
                m['email'],
                m['address'],
                [
                  for (final s in ((m['member_shifts'] as List?) ?? const []).cast<Map<String, dynamic>>())
                    '${nested(s, 'shift', 'name')} (${nested(s, 'seat', 'label') ?? 'no seat'}, '
                        '${s['start_date']} - ${s['end_date']})',
                ].join('; '),
                nested(m, 'locker', 'label'),
                m['notes'],
                m['created_at'],
                m['deleted_at'] == null ? '' : 'yes',
              ],
          ],
        ),
      'Payments': (
        const ['Paid at', 'Type', 'Amount', 'Method', 'Months', 'Plan', 'From', 'To', 'Shifts', 'Seat', 'Collected by'],
        [
          for (final p in data['payments'] ?? const <Map<String, dynamic>>[])
            [
              p['paid_at'],
              p['kind'],
              p['amount'],
              p['method'],
              p['months'],
              p['plan_label'],
              p['period_start'],
              p['period_end'],
              p['slot_name'],
              p['seat_label'],
              p['collected_by_name'],
            ],
        ],
      ),
      'Expenses': (
        const ['Date', 'Category', 'Amount', 'Notes'],
        [
          for (final e in data['expenses'] ?? const <Map<String, dynamic>>[])
            [e['spent_on'], e['category'], e['amount'], e['notes']],
        ],
      ),
      'Seats': (
        const ['Seat', 'Under maintenance', 'Deleted'],
        [
          for (final s in data['seats'] ?? const <Map<String, dynamic>>[])
            [s['label'], s['under_maintenance'] == true ? 'yes' : '', s['deleted_at'] == null ? '' : 'yes'],
        ],
      ),
      'Shifts': (
        const ['Shift', 'Type', 'From', 'To', 'Fee per month', 'On'],
        [
          for (final s in data['shifts'] ?? const <Map<String, dynamic>>[])
            [
              s['name'],
              s['type'],
              s['start_time'],
              s['end_time'],
              s['default_fee'],
              s['enabled'] == true ? 'yes' : 'no',
            ],
        ],
      ),
    });
  }
}
