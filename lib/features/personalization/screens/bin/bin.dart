import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/exceptions/exception_handler.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../members/controllers/member_controller.dart';
import '../../../members/models/member_model.dart';
import '../../../seats/controllers/seat_controller.dart';
import '../../../seats/models/seat_models.dart';

/// -- Settings > Bin: members and seats deleted in the last month, each with Restore. A restored member gets their
/// seat and locker back only if nobody took them meanwhile.
class BinScreen extends ConsumerWidget {
  const BinScreen({super.key});

  static String deletedOn(DateTime? at) {
    if (at == null) return '';
    final left = 30 - DateTime.now().difference(at).inDays;
    return 'Deleted ${XHelperFunctions.formatDateTime(at)} · ${left > 0 ? '$left days left to restore' : 'removing soon'}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seats = ref.watch(deletedSeatsProvider);
    final members = ref.watch(deletedMembersProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Bin'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(deletedSeatsProvider);
          return ref.refresh(deletedMembersProvider.future);
        },
        child: XAsyncView<List<MemberModel>>(
          value: members,
          onRetry: () => ref.invalidate(deletedMembersProvider),
          builder: (deletedMembers) => XAsyncView<List<SeatModel>>(
            value: seats,
            onRetry: () => ref.invalidate(deletedSeatsProvider),
            builder: (deletedSeats) {
              if (deletedMembers.isEmpty && deletedSeats.isEmpty) {
                return ListView(
                  children: const [
                    XEmptyState(
                      icon: Iconsax.trash,
                      title: 'The Bin is empty',
                      subTitle: 'Deleted members and seats stay here for 1 month, so you can restore them.',
                    ),
                  ],
                );
              }
              return ListView(
                padding: const EdgeInsets.all(XSizes.defaultSpace),
                children: [
                  /// Members
                  if (deletedMembers.isNotEmpty) ...[
                    Text('Members', style: textTheme.headlineSmall),
                    for (final m in deletedMembers)
                      ListTile(
                        key: ValueKey('bin_member_${m.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(child: Text(m.fullName.isEmpty ? '?' : m.fullName[0].toUpperCase())),
                        title: Text(m.fullName, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${XHelperFunctions.formatPhone(m.mobile)}\n${deletedOn(m.deletedAt)}'),
                        isThreeLine: true,
                        trailing: TextButton(
                          key: ValueKey('bin_restore_${m.id}'),
                          onPressed: () async {
                            try {
                              final result = await ref.read(memberControllerProvider).restoreMember(m.id);
                              XLoaders.successSnackBar(title: '${m.fullName} restored', message: result.message);
                            } catch (e) {
                              XLoaders.errorSnackBar(title: 'Could not restore', message: XExceptionHandler.message(e));
                            }
                          },
                          child: const Text('Restore'),
                        ),
                      ),
                    const SizedBox(height: XSizes.spaceBtwSections),
                  ],

                  /// Seats
                  if (deletedSeats.isNotEmpty) ...[
                    Text('Seats', style: textTheme.headlineSmall),
                    for (final s in deletedSeats)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(child: Icon(Iconsax.element_3)),
                        title: Text('Seat ${s.label}'),
                        subtitle: Text(deletedOn(s.deletedAt)),
                        trailing: TextButton(
                          onPressed: () => xRun(
                            () => ref.read(seatControllerProvider).restoreSeat(s.id),
                            errorTitle: 'Could not restore',
                            success: 'Seat ${s.label} restored',
                          ),
                          child: const Text('Restore'),
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
