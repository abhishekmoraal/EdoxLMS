import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../../common/widgets/popups/dialogs.dart';
import '../../../../../utils/constants/colors.dart';
import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../library/controllers/library_controller.dart';
import '../../../../members/controllers/member_controller.dart';
import '../../../models/dashboard_models.dart';

/// -- "These members are expired. Remove them from their seats?" with a Remove button.
/// Seats are never freed automatically on expiry.
class XHomeExpiredPrompt extends ConsumerWidget {
  const XHomeExpiredPrompt({super.key, required this.members});

  final List<ExpiredSeatHolder> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider);
    final textTheme = Theme.of(context).textTheme;
    final shown = members.take(5).toList();

    return XRoundedContainer(
      backgroundColor: XColors.error.withValues(alpha: 0.10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Iconsax.ticket_expired, color: XColors.error),
              const SizedBox(width: XSizes.sm),
              Expanded(
                child: Text('These members are expired. Remove them from their seats?', style: textTheme.titleMedium),
              ),
            ],
          ),
          const SizedBox(height: XSizes.sm),
          for (final m in shown) Text('• ${m.fullName} - seat ${m.seat}', style: textTheme.bodyMedium),
          if (members.length > shown.length)
            Text('and ${members.length - shown.length} more', style: textTheme.labelMedium),
          if (library?.can(StaffPermission.assignSeats) ?? false) ...[
            const SizedBox(height: XSizes.spaceBtwItems),
            XAsyncButton(
              label: 'Remove',
              errorTitle: 'Could not remove',
              onPressed: () async {
                final ok = await XDialogs.confirm(
                  context,
                  title: 'Remove ${members.length} expired member${members.length == 1 ? '' : 's'} from seats?',
                  message: 'Their seats become free. The members stay in the list and can renew later.',
                  confirmLabel: 'Remove',
                );
                if (ok) {
                  await xRun(() => ref.read(memberControllerProvider).unassignExpiredSeats(), success: 'Seats freed');
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}
