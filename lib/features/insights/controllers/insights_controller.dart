import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/library/library_repository.dart';
import '../../library/controllers/library_controller.dart';
import '../models/insights_summary.dart';

/// -- Numbers of one day (and income vs expenses of the months before it).
final insightsProvider = FutureProvider.family<InsightsSummary?, DateTime>((ref, day) async {
  final libraryId = ref.watch(currentLibraryIdProvider);
  if (libraryId == null) return null;
  return ref.watch(libraryRepositoryProvider).fetchInsights(libraryId, day);
});
