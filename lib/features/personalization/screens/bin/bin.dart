import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../members/controllers/member_controller.dart';
import '../../../members/models/member_model.dart';
import '../../../seats/controllers/seat_controller.dart';
import '../../../seats/models/seat_models.dart';

/// -- Settings > Bin: deleted members and seats can be restored within 1 month, then they are removed for good.
class BinScreen extends ConsumerWidget {
  const BinScreen({super.key});

  static String _deletedOn(DateTime? at) {
    if (at == null) return '';
    final left = 30 - DateTime.now().difference(at).inDays;
    return 'Deleted ${XHelperFunctions.formatDateTime(at)} · ${left > 0 ? '$left days left to restore' : 'removing soon'}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: const XAppBar(title: Text('Bin'), showBackArrow: true),
        body: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: 'Members'),
                Tab(text: 'Seats'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  /// Members
                  XAsyncView<List<MemberModel>>(
                    value: ref.watch(deletedMembersProvider),
                    onRetry: () => ref.invalidate(deletedMembersProvider),
                    builder: (list) => list.isEmpty
                        ? const XEmptyState(icon: Iconsax.trash, title: 'No deleted members')
                        : ListView(
                            padding: const EdgeInsets.all(XSizes.defaultSpace),
                            children: [
                              for (final m in list)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const CircleAvatar(child: Icon(Iconsax.user)),
                                  title: Text(m.fullName),
                                  subtitle: Text(_deletedOn(m.deletedAt)),
                                  trailing: TextButton(
                                    onPressed: () => xRun(() async {
                                      final keptSeat = await ref.read(memberControllerProvider).restoreMember(m.id);
                                      XLoaders.successSnackBar(
                                        title: '${m.fullName} restored',
                                        message: keptSeat ? '' : 'The old seat was taken, so no seat is assigned.',
                                      );
                                    }, errorTitle: 'Could not restore'),
                                    child: const Text('Restore'),
                                  ),
                                ),
                            ],
                          ),
                  ),

                  /// Seats
                  XAsyncView<List<SeatModel>>(
                    value: ref.watch(deletedSeatsProvider),
                    onRetry: () => ref.invalidate(deletedSeatsProvider),
                    builder: (list) => list.isEmpty
                        ? const XEmptyState(icon: Iconsax.trash, title: 'No deleted seats')
                        : ListView(
                            padding: const EdgeInsets.all(XSizes.defaultSpace),
                            children: [
                              for (final s in list)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const CircleAvatar(child: Icon(Iconsax.element_3)),
                                  title: Text('Seat ${s.label}'),
                                  subtitle: Text(_deletedOn(s.deletedAt)),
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
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
