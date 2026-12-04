import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../controllers/app_config_controller.dart';

/// -- EDOX support contact set by Administration (WhatsApp number and email), as buttons.
class XSupportContact extends ConsumerWidget {
  const XSupportContact({super.key, this.message = 'Hello EDOX support.'});

  /// First WhatsApp message.
  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider).value;
    if (config == null || !config.hasSupportContact) {
      return Text('Contact EDOX support.', style: Theme.of(context).textTheme.labelMedium);
    }
    return Wrap(
      spacing: XSizes.sm,
      runSpacing: XSizes.sm,
      children: [
        if (config.supportWhatsapp.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => XLauncher.whatsApp(config.supportWhatsapp, message),
            icon: const Icon(Iconsax.message),
            label: Text('WhatsApp ${XHelperFunctions.formatPhone(config.supportWhatsapp)}'),
          ),
        if (config.supportEmail.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => XLauncher.openUrl('mailto:${config.supportEmail}'),
            icon: const Icon(Iconsax.sms),
            label: Text(config.supportEmail),
          ),
      ],
    );
  }
}
