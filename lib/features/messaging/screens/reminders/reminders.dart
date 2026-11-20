import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../members/controllers/member_controller.dart';
import '../../../members/models/member_model.dart';
import '../../../members/screens/member_details/member_details.dart';
import '../../../members/screens/members/widgets/member_tile.dart';

/// -- WhatsApp reminders to members whose plan is about to expire (library name, member name, seat, days left).
/// The app opens WhatsApp with the message typed in; tap Send in WhatsApp for each member.
class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  final _sent = <String>{};
  bool _includeExpired = false;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final members = ref.watch(membersProvider);
    final days = library.reminderDaysBefore;
    final canSend = library.can(StaffPermission.sendAnnouncements);

    return Scaffold(
      appBar: const XAppBar(title: Text('Reminders'), showBackArrow: true),
      body: XAsyncView<List<MemberModel>>(
        value: members,
        onRetry: () => ref.invalidate(membersProvider),
        builder: (list) {
          // Reminders are per shift: each shift has its own end date.
          final due = [
            for (final m in list)
              for (final s in m.shifts)
                if (s.daysLeft <= days && (s.daysLeft >= 0 || _includeExpired)) (member: m, shift: s),
          ]..sort((a, b) => a.shift.daysLeft.compareTo(b.shift.daysLeft));
          return ListView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            children: [
              /// Days before expiry
              Row(
                children: [
                  Expanded(child: Text('Remind members', style: Theme.of(context).textTheme.titleMedium)),
                  DropdownButton<int>(
                    value: days,
                    items: [
                      for (final d in [1, 2, 3, 5, 7, 10, 15])
                        DropdownMenuItem(value: d, child: Text('$d days before')),
                    ],
                    onChanged: library.isOwner && !library.isReadOnly
                        ? (value) => xRun(
                            () => ref.read(libraryControllerProvider).updateReminderDays(library.id, value!),
                            errorTitle: 'Could not save',
                          )
                        : null,
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _includeExpired,
                onChanged: (value) => setState(() => _includeExpired = value),
                title: const Text('Also show expired members'),
              ),
              const SizedBox(height: XSizes.sm),
              if (due.isEmpty) XEmptyState(icon: Iconsax.alarm, title: 'No plans end in the next $days days'),
              for (final (:member, :shift) in due) ...[
                XRoundedContainer(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(member.fullName, style: Theme.of(context).textTheme.titleLarge),
                            Text(
                              '${shift.shift.name}${shift.seatLabel != null ? ' · seat ${shift.seatLabel}' : ''} · '
                              '${shift.daysLeft < 0
                                  ? 'expired ${-shift.daysLeft} days ago'
                                  : shift.daysLeft == 0
                                  ? 'ends today'
                                  : 'ends in ${shift.daysLeft} days'}',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ],
                        ),
                      ),
                      XStatusChip(label: shift.status.label, color: memberStatusColor(shift.status)),
                      if (canSend)
                        IconButton.filledTonal(
                          tooltip: 'Send on WhatsApp',
                          onPressed: () async {
                            await XLauncher.whatsApp(
                              member.mobile,
                              MemberDetailsScreen.reminderMessage(library, member, shift),
                            );
                            setState(() => _sent.add(shift.id));
                          },
                          icon: Icon(
                            _sent.contains(shift.id) ? Iconsax.tick_circle : Iconsax.send_2,
                            color: _sent.contains(shift.id) ? XColors.success : null,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: XSizes.sm),
              ],
            ],
          );
        },
      ),
    );
  }
}
