import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../routes/routes.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/subscription_controller.dart';
import '../../models/subscription_models.dart';
import '../extra_seats/extra_seats_sheet.dart';

/// -- Adding seats would cross the plan's seat limit: "Buy extra seats" (for the days left) or "Upgrade plan".
/// The database refuses the seats either way (seat-limit trigger).
class XSeatLimitDialog {
  XSeatLimitDialog._();

  /// What the owner can do now (used by the dialog and its tests).
  static ({bool buyExtra, bool upgrade}) options(LibrarySubscriptionModel? sub, {required bool owner}) =>
      (buyExtra: owner && sub != null && !sub.isTrial && !sub.hasEnded, upgrade: owner);

  /// [seatsAfter]: the seat count the library would have with the new seats.
  static Future<void> show(BuildContext context, WidgetRef ref, {required int seatsAfter}) async {
    final library = ref.read(currentLibraryProvider);
    final sub = await ref.read(currentSubscriptionProvider.future);
    final limit = sub?.seatLimit;
    final missing = limit == null ? 1 : (seatsAfter - limit).clamp(1, 1000);
    final can = options(sub, owner: library?.isOwner ?? false);
    if (!context.mounted) return;

    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Seat limit reached'),
        content: Text(
          'All ${limit ?? ''} seats of your plan are in use. '
          'You need $missing more seat${missing == 1 ? '' : 's'}.'
          '${can.upgrade ? '' : ' Please ask the library owner.'}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
          if (can.upgrade)
            TextButton(onPressed: () => Navigator.pop(dialogContext, 'upgrade'), child: const Text('Upgrade plan')),
          if (can.buyExtra)
            FilledButton(onPressed: () => Navigator.pop(dialogContext, 'extra'), child: const Text('Buy extra seats')),
        ],
      ),
    );
    if (!context.mounted) return;
    if (choice == 'extra') await XExtraSeatsSheet.show(context, ref, seats: missing);
    if (choice == 'upgrade' && context.mounted) {
      await context.push(XRoutes.plans, extra: 'All ${limit ?? ''} seats of your plan are in use.');
    }
  }
}
