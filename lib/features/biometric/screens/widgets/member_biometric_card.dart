import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../controllers/biometric_controller.dart';

/// -- Member details > Biometric: the member's ID on the machine, until when the machine lets them in, saved
/// fingerprints and the last punch. Hidden when the library has no machine and the member has no ID.
class XMemberBiometricCard extends ConsumerWidget {
  const XMemberBiometricCard({super.key, required this.memberId, this.canEdit = false});

  final String memberId;

  /// Staff with "Edit member details" (and the owner) can set the ID.
  final bool canEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(memberBiometricProvider(memberId)).value;
    if (info == null || (!info.machineEnabled && info.id == null)) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    final color = info.id == null
        ? XColors.darkGrey
        : info.onMachine
        ? XColors.success
        : XColors.warning;

    return Column(
      key: const ValueKey('member_biometric'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        XSectionHeading(
          title: 'Biometric',
          buttonTitle: info.id == null ? 'Set ID' : 'Change ID',
          showActionButton: canEdit,
          onPressed: () => XMemberBiometricIdDialog.show(context, memberId, info.id),
        ),
        const SizedBox(height: XSizes.sm),
        XRoundedContainer(
          showBorder: true,
          padding: const EdgeInsets.all(XSizes.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Iconsax.finger_scan, color: color),
                  const SizedBox(width: XSizes.sm),
                  Expanded(
                    child: Text(
                      info.id == null ? 'No machine ID' : 'Machine ID ${info.id}',
                      style: textTheme.titleMedium,
                    ),
                  ),
                  if (info.id != null) XStatusChip(label: info.onMachine ? 'Allowed' : 'Blocked', color: color),
                ],
              ),
              const SizedBox(height: XSizes.xs),
              Text(info.stateLabel, style: textTheme.labelMedium),
              if (info.id != null) ...[
                Text(
                  info.fingerprints == 0
                      ? 'No fingerprint saved yet: enrol it on the machine under ID ${info.id}.'
                      : '${info.fingerprints} fingerprint${info.fingerprints == 1 ? '' : 's'} saved in EDOX',
                  style: textTheme.labelMedium,
                ),
                if (info.lastPunch != null)
                  Text('Last punch ${XHelperFunctions.formatDateTime(info.lastPunch!)}', style: textTheme.labelMedium),
              ],
            ],
          ),
        ),
        const SizedBox(height: XSizes.spaceBtwSections),
      ],
    );
  }
}

/// -- Set or change the member's ID on the machine (the number the machine shows for them). Empty unlinks.
class XMemberBiometricIdDialog extends ConsumerStatefulWidget {
  const XMemberBiometricIdDialog({super.key, required this.memberId, this.current});

  final String memberId;
  final String? current;

  static Future<void> show(BuildContext context, String memberId, String? current) => showDialog<void>(
    context: context,
    builder: (_) => XMemberBiometricIdDialog(memberId: memberId, current: current),
  );

  @override
  ConsumerState<XMemberBiometricIdDialog> createState() => _XMemberBiometricIdDialogState();
}

class _XMemberBiometricIdDialogState extends ConsumerState<XMemberBiometricIdDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _id = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final navigator = Navigator.of(context);
    final value = _id.text.trim();
    final result = await ref
        .read(biometricControllerProvider)
        .setMemberId(widget.memberId, value.isEmpty ? null : value);
    XLoaders.successSnackBar(
      title: result.id == null ? 'Unlinked from the machine' : 'Machine ID ${result.id} saved',
      message: result.id == null ? '' : result.stateLabel,
    );
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Machine ID'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'The number this member has on the biometric machine. If they are already enrolled there, enter that '
              'number. Leave empty to unlink (nothing is deleted on the machine).',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            TextFormField(
              key: const ValueKey('member_biometric_id'),
              controller: _id,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
              validator: (v) => (v ?? '').trim().isEmpty || int.parse(v!.trim()) > 0 ? null : 'Enter 1 or more.',
              decoration: const InputDecoration(prefixIcon: Icon(Iconsax.finger_scan), labelText: 'Machine ID'),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
            XAsyncButton(label: 'Save', onPressed: _save),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}
