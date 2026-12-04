import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/library/library_repository.dart';
import '../../library/controllers/library_controller.dart';
import '../models/insights_report.dart';

/// -- Insights of the open library for one period (compared with the period before it).
final insightsProvider = FutureProvider.family<InsightsReport?, InsightsPeriod>((ref, period) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return null;
  return ref.watch(libraryRepositoryProvider).fetchInsights(libraryId, period.from, period.to);
});
