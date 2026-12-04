import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../app_control/screens/widgets/support_contact.dart';
import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/notifications/notification_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../administration/models/admin_models.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/support_controller.dart';

/// -- Settings > Support: send a problem or feedback to Administration and read the replies.
class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  final _message = TextEditingController();

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(supportMessagesProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Support'), showBackArrow: true),
      body: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          /// EDOX support contact (set by Administration)
          const XSectionHeading(title: 'Contact EDOX support', showActionButton: false),
          const SizedBox(height: XSizes.sm),
          const XSupportContact(),
          const SizedBox(height: XSizes.spaceBtwSections),
          TextField(
            controller: _message,
            maxLines: 5,
            maxLength: 2000,
            decoration: const InputDecoration(labelText: 'Your problem or feedback', alignLabelWithHint: true),
          ),
          XAsyncButton(
            label: 'Send to EDOX',
            icon: Iconsax.send_2,
            errorTitle: 'Could not send',
            onPressed: () async {
              if (_message.text.trim().isEmpty) throw 'Write a message first.';
              final library = ref.read(currentLibraryProvider)!;
              await ref.read(notificationRepositoryProvider).sendSupportMessage(library.id, _message.text);
              _message.clear();
              ref.invalidate(supportMessagesProvider);
              XLoaders.successSnackBar(title: 'Sent', message: 'You will get the reply as a notification.');
            },
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          const XSectionHeading(title: 'Your messages', showActionButton: false),
          const SizedBox(height: XSizes.sm),
          XAsyncView<List<SupportMessageModel>>(
            value: messages,
            onRetry: () => ref.invalidate(supportMessagesProvider),
            builder: (list) => Column(
              children: [
                if (list.isEmpty) const Padding(padding: EdgeInsets.all(XSizes.sm), child: Text('No messages yet.')),
                for (final m in list) ...[
                  XRoundedContainer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(XHelperFunctions.formatDateTime(m.createdAt), style: textTheme.labelMedium),
                            ),
                            XStatusChip(
                              label: m.isOpen ? 'Open' : 'Closed',
                              color: m.isOpen ? XColors.warning : XColors.success,
                            ),
                          ],
                        ),
                        const SizedBox(height: XSizes.xs),
                        Text(m.message, style: textTheme.bodyMedium),
                        if (m.reply != null) ...[
                          const Divider(),
                          Text('Reply from EDOX', style: textTheme.titleMedium),
                          Text(m.reply!, style: textTheme.bodyMedium),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: XSizes.sm),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
