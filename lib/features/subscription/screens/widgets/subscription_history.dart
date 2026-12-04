import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../controllers/subscription_controller.dart';
import '../../models/plan_models.dart';

/// -- "Subscription History" of one library, newest first (read-only). Used by Administration and by the owner.
class XSubscriptionHistory extends ConsumerWidget {
  const XSubscriptionHistory({super.key, required this.libraryId});

  final String libraryId;

  static Color typeColor(String type) => switch (type) {
    'trial' => XColors.info,
    'paid' => XColors.success,
    _ => XColors.secondary,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return XAsyncView<List<SubscriptionHistoryModel>>(
      value: ref.watch(subscriptionHistoryProvider(libraryId)),
      onRetry: () => ref.invalidate(subscriptionHistoryProvider(libraryId)),
      builder: (entries) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entries.isEmpty) const Padding(padding: EdgeInsets.all(XSizes.sm), child: Text('No history yet.')),
          for (final e in entries) ...[
            XRoundedContainer(
              padding: const EdgeInsets.all(XSizes.sm + 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      XStatusChip(label: e.typeLabel, color: typeColor(e.type)),
                      const SizedBox(width: XSizes.sm),
                      if (e.durationLabel != null) Text(e.durationLabel!, style: textTheme.titleMedium),
                      const Spacer(),
                      Text(e.amountLabel, style: textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: XSizes.xs),
                  Text('Start: ${istDate(e.startDate)} → End: ${istDate(e.endDate)}', style: textTheme.bodyMedium),
                  if ((e.note ?? '').trim().isNotEmpty) Text('Note: ${e.note}', style: textTheme.bodyMedium),
                  Text(
                    [
                      if ((e.doneBy ?? '').trim().isNotEmpty) 'By ${e.doneBy}',
                      XHelperFunctions.formatInIndia(e.createdAt, 'dd-MM-yyyy, hh:mm a'),
                    ].join(' · '),
                    style: textTheme.labelMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: XSizes.sm),
          ],
        ],
      ),
    );
  }
}
