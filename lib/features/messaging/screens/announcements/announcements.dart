import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/notifications/notification_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../members/controllers/member_controller.dart';
import '../../../members/models/member_model.dart';
import '../../../members/screens/members/widgets/member_tile.dart';
import '../../../personalization/controllers/support_controller.dart';

/// -- Type a message and send it to all members. Free option: WhatsApp opens with the message for each
/// member and you tap Send (no paid WhatsApp Business API).
class AnnouncementsScreen extends ConsumerStatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  ConsumerState<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends ConsumerState<AnnouncementsScreen> {
  final _message = TextEditingController();
  final _sent = <String>{};
  bool _onlyActive = true;

  /// The message being sent (set once "Send to all members" is pressed).
  String? _sending;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final text = _message.text.trim();
    if (text.isEmpty) throw 'Type a message first.';
    final library = ref.read(currentLibraryProvider)!;
    await ref.read(notificationRepositoryProvider).logAnnouncement(library.id, text);
    ref.invalidate(announcementsProvider);
    setState(() {
      _sending = text;
      _sent.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final members = ref.watch(membersProvider);
    final canSend = library.can(StaffPermission.sendAnnouncements);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Announcements'), showBackArrow: true),
      body: XAsyncView<List<MemberModel>>(
        value: members,
        onRetry: () => ref.invalidate(membersProvider),
        builder: (list) {
          final recipients = list.where((m) => !_onlyActive || m.isActive).toList();
          return ListView(
            padding: const EdgeInsets.all(XSizes.defaultSpace),
            children: [
              if (!canSend)
                Text('You do not have permission to send announcements.', style: textTheme.titleMedium)
              else if (_sending == null) ...[
                /// Compose
                TextField(
                  controller: _message,
                  maxLines: 5,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: 'Message',
                    hintText: 'e.g. ${library.name} will stay closed on Sunday for maintenance.',
                    alignLabelWithHint: true,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _onlyActive,
                  onChanged: (value) => setState(() => _onlyActive = value),
                  title: const Text('Only members with an active plan'),
                ),
                const SizedBox(height: XSizes.sm),
                XAsyncButton(
                  label: 'Send to all members (${recipients.length})',
                  icon: Iconsax.send_2,
                  onPressed: recipients.isEmpty ? null : _start,
                ),
              ] else ...[
                /// Sending one by one
                Text('Tap each member to open WhatsApp, then tap Send.', style: textTheme.titleMedium),
                const SizedBox(height: XSizes.xs),
                Text('${_sent.length} of ${recipients.length} opened', style: textTheme.labelMedium),
                const SizedBox(height: XSizes.spaceBtwItems),
                for (final member in recipients) ...[
                  XMemberTile(
                    member: member,
                    onTap: () async {
                      await XLauncher.whatsApp(member.mobile, _sending!);
                      setState(() => _sent.add(member.id));
                    },
                    trailing: Icon(
                      _sent.contains(member.id) ? Iconsax.tick_circle5 : Iconsax.send_2,
                      color: _sent.contains(member.id) ? XColors.success : XColors.primary,
                    ),
                  ),
                  const SizedBox(height: XSizes.sm),
                ],
                const SizedBox(height: XSizes.spaceBtwItems),
                XAsyncButton(
                  label: 'Done',
                  outlined: true,
                  onPressed: () async => setState(() {
                    _sending = null;
                    _message.clear();
                  }),
                ),
              ],
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Earlier announcements
              const XSectionHeading(title: 'Sent before', showActionButton: false),
              XAsyncView<List<Map<String, dynamic>>>(
                value: ref.watch(announcementsProvider),
                builder: (items) => Column(
                  children: [
                    if (items.isEmpty)
                      const Padding(padding: EdgeInsets.all(XSizes.sm), child: Text('Nothing sent yet.')),
                    for (final item in items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Iconsax.volume_high),
                        title: Text(item['message'] as String),
                        subtitle: Text(XHelperFunctions.formatDateTime(DateTime.parse(item['created_at'] as String))),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
