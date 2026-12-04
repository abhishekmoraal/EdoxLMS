import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/reports/models/report_model.dart';
import '../../../utils/helpers/helper_function.dart';
import '../guest/guest_mode.dart';

final reportRepositoryProvider = Provider<ReportRepository>((ref) => ReportRepository(ref.watch(dataClientProvider)));

class ReportRepository {
  ReportRepository(this._supabase);

  final SupabaseClient _supabase;

  /// One library's report for a period. The database allows only the owner and Administration (else 403).
  Future<LibraryReport> fetchReport(String libraryId, ReportPeriod period) async {
    final data = await _supabase.rpc(
      'library_report',
      params: {
        'p_library': libraryId,
        'p_from': XHelperFunctions.toDbDate(period.from),
        'p_to': XHelperFunctions.toDbDate(period.to),
      },
    );
    return LibraryReport.fromJson((data as Map).cast<String, dynamic>());
  }
}
