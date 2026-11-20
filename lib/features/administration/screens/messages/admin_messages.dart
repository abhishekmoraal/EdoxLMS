import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../controllers/administration_controller.dart';
import '../../models/admin_models.dart';

/// -- Support inbox: messages from library admins; reply (sent to them as a notification).
class AdminSupportScreen extends ConsumerWidget {
  const AdminSupportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(supportInboxProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Support inbox'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(supportInboxProvider.future),
        child: XAsyncView<List<SupportMessageModel>>(
          value: inbox,
          onRetry: () => ref.invalidate(supportInboxProvider),
          builder: (list) {
            if (list.isEmpty) return const XEmptyState(icon: Iconsax.message_question, title: 'No messages');
            return ListView.separated(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: XSizes.sm),
              itemBuilder: (context, index) {
                final m = list[index];
                return InkWell(
                  onTap: () => _reply(context, ref, m),
                  borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                  child: XRoundedContainer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(m.libraryName ?? 'Library', style: textTheme.titleLarge)),
                            XStatusChip(
                              label: m.isOpen ? 'Open' : 'Closed',
                              color: m.isOpen ? XColors.warning : XColors.success,
                            ),
                          ],
                        ),
                        Text(XHelperFunctions.formatDateTime(m.createdAt), style: textTheme.labelMedium),
                        const SizedBox(height: XSizes.xs),
                        Text(m.message),
                        if (m.reply != null) ...[
                          const Divider(),
                          Text('Your reply: ${m.reply}', style: textTheme.labelMedium),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Future<void> _reply(BuildContext context, WidgetRef ref, SupportMessageModel m) {
    final reply = TextEditingController(text: m.reply);
    return XDialogs.sheet(
      context,
      title: 'Reply to ${m.libraryName ?? 'library'}',
      child: Builder(
        builder: (sheetContext) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(m.message),
            const SizedBox(height: XSizes.spaceBtwItems),
            TextField(
              controller: reply,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Reply'),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            XAsyncButton(
              label: 'Send reply and close',
              onPressed: () async {
                if (reply.text.trim().isEmpty) throw 'Write a reply.';
                await ref.read(administrationRepositoryProvider).replySupport(m.id, reply.text);
                ref.invalidate(supportInboxProvider);
                XLoaders.successSnackBar(title: 'Reply sent');
                if (sheetContext.mounted) Navigator.pop(sheetContext);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// -- Notification to all library owners (app updates, maintenance ...).
class AdminAnnounceScreen extends ConsumerStatefulWidget {
  const AdminAnnounceScreen({super.key});

  @override
  ConsumerState<AdminAnnounceScreen> createState() => _AdminAnnounceScreenState();
}

class _AdminAnnounceScreenState extends ConsumerState<AdminAnnounceScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const XAppBar(title: Text('Send announcement'), showBackArrow: true),
      body: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Title', hintText: 'App update'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextField(
            controller: _body,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Message', alignLabelWithHint: true),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          XAsyncButton(
            label: 'Send to all library owners',
            icon: Iconsax.send_2,
            onPressed: () async {
              final ok = await XDialogs.confirm(
                context,
                title: 'Send to all owners?',
                message: 'Every library owner gets this as an in-app notification.',
                confirmLabel: 'Send',
                destructive: false,
              );
              if (!ok) return;
              final count = await ref.read(administrationRepositoryProvider).sendAnnouncement(_title.text, _body.text);
              XLoaders.successSnackBar(title: 'Sent to $count owner${count == 1 ? '' : 's'}');
              if (context.mounted) context.pop();
            },
          ),
        ],
      ),
    );
  }
}

/// -- Edit the daily summary template. Placeholders are replaced for each library every evening.
class AdminSettingsScreen extends ConsumerStatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  ConsumerState<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends ConsumerState<AdminSettingsScreen> {
  final _template = TextEditingController();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    ref.read(administrationRepositoryProvider).fetchSetting(dailySummaryTemplateKey).then((value) {
      if (mounted) {
        setState(() {
          _template.text = value;
          _loaded = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _template.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const XAppBar(title: Text('Daily summary message'), showBackArrow: true),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              children: [
                Text(
                  'Sent to every active library owner at 9 PM as an in-app notification. You can use: '
                  '{library_name}, {today_earning}, {monthly_earning}, {members_added}.',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: XSizes.spaceBtwItems),
                TextField(
                  controller: _template,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Template', alignLabelWithHint: true),
                ),
                const SizedBox(height: XSizes.spaceBtwSections),
                XAsyncButton(
                  label: 'Save',
                  onPressed: () async {
                    if (_template.text.trim().isEmpty) throw 'The template cannot be empty.';
                    await ref
                        .read(administrationRepositoryProvider)
                        .saveSetting(dailySummaryTemplateKey, _template.text.trim());
                    XLoaders.successSnackBar(title: 'Template saved');
                  },
                ),
              ],
            ),
    );
  }
}
