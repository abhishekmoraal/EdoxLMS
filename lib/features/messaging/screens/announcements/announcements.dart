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
import '../../../../utils/popups/loaders.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../members/controllers/member_controller.dart';
import '../../../members/models/member_model.dart';
import '../../../members/screens/members/widgets/member_tile.dart';
import '../../../personalization/controllers/support_controller.dart';

/// -- Type a message and send it to the library's members on the EDOX Member App (saved in `announcements`; the Member
/// App's server picks it up and notifies them). Optional: also send it on WhatsApp, which opens with the message for
/// each member and you tap Send (no paid WhatsApp Business API).
class AnnouncementsScreen extends ConsumerStatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  ConsumerState<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends ConsumerState<AnnouncementsScreen> {
  final _message = TextEditingController();
  final _sent = <String>{};
  bool _onlyActive = true;

  /// The message just sent to the Member App (sending the same text twice is not offered).
  String? _sentToApp;

  /// The message being sent on WhatsApp (set once "Also send on WhatsApp" is pressed).
  String? _sending;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  /// Saves the announcement: the Member App delivers it to the library's members.
  Future<void> _sendToApp() async {
    final text = _message.text.trim();
    if (text.isEmpty) throw 'Type a message first.';
    final library = ref.read(currentLibraryProvider)!;
    await ref.read(notificationRepositoryProvider).logAnnouncement(library.id, text);
    ref.invalidate(announcementsProvider);
    setState(() => _sentToApp = text);
    XLoaders.successSnackBar(
      title: 'Sent to Member App',
      message: 'Members using the EDOX app get it as a notification.',
    );
  }

  /// WhatsApp, one member at a time (nothing is saved again).
  Future<void> _startWhatsApp() async {
    final text = _message.text.trim();
    if (text.isEmpty) throw 'Type a message first.';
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
    final typed = _message.text.trim();
    final alreadySent = typed.isNotEmpty && typed == _sentToApp;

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
                  key: const ValueKey('announcement_message'),
                  controller: _message,
                  maxLines: 5,
                  maxLength: 1000,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Message',
                    hintText: 'e.g. ${library.name} will stay closed on Sunday for maintenance.',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: XSizes.sm),

                /// Member App (main)
                XAsyncButton(
                  key: const ValueKey('send_member_app'),
                  label: alreadySent ? 'Sent to Member App' : 'Send to Member App',
                  icon: alreadySent ? Iconsax.tick_circle : Iconsax.send_2,
                  onPressed: typed.isEmpty || alreadySent ? null : _sendToApp,
                ),
                if (alreadySent) ...[
                  const SizedBox(height: XSizes.xs),
                  Row(
                    children: [
                      const Icon(Iconsax.tick_circle5, color: XColors.success, size: 18),
                      const SizedBox(width: XSizes.xs),
                      Expanded(
                        child: Text(
                          'Sent to Member App. Members using the EDOX app get it as a notification.',
                          style: textTheme.labelMedium,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: XSizes.spaceBtwItems),

                /// WhatsApp (optional)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _onlyActive,
                  onChanged: (value) => setState(() => _onlyActive = value),
                  title: const Text('WhatsApp: only members with an active plan'),
                ),
                XAsyncButton(
                  key: const ValueKey('send_whatsapp'),
                  label: 'Also send on WhatsApp (${recipients.length})',
                  icon: Iconsax.message,
                  outlined: true,
                  onPressed: typed.isEmpty || recipients.isEmpty ? null : _startWhatsApp,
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
                    _sentToApp = null;
                    _message.clear();
                  }),
                ),
              ],
              const SizedBox(height: XSizes.spaceBtwSections),

              /// Past announcements (newest first)
              const XSectionHeading(title: 'Past announcements', showActionButton: false),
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
