import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../../utils/validators/validation.dart';
import '../../../library/controllers/library_controller.dart';
import '../../controllers/biometric_controller.dart';
import '../../models/biometric_device_model.dart';

/// -- Biometric machine (owner only): an eSSL / ZKTeco machine that calls EDOX over the internet. Punches become
/// attendance, and each member stays on the machine while their plan is paid. Shown on Manage > Attendance
/// (Biometric tab); /manage/biometric opens it on its own page.
class BiometricScreen extends StatelessWidget {
  const BiometricScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      appBar: XAppBar(title: Text('Biometric'), showBackArrow: true),
      body: XBiometricSetup(),
    );
  }
}

/// -- The biometric machine of the open library (owner only, while Administration allows it).
class XBiometricSetup extends ConsumerWidget {
  const XBiometricSetup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider);
    final allowed = ref.watch(biometricAllowedProvider).value ?? true;

    if (library == null || !library.isOwner || library.isReadOnly) {
      return const XEmptyState(
        icon: Iconsax.finger_scan,
        title: 'Owner only',
        subTitle: 'Only the library owner can set up the biometric machine.',
      );
    }
    if (!allowed) {
      return const XEmptyState(
        icon: Iconsax.finger_scan,
        title: 'Not available',
        subTitle: 'Biometric setup is turned off by Administration.',
      );
    }
    return RefreshIndicator(
      onRefresh: () => ref.refresh(biometricDeviceProvider.future),
      child: XAsyncView<BiometricDeviceModel?>(
        value: ref.watch(biometricDeviceProvider),
        onRetry: () => ref.invalidate(biometricDeviceProvider),
        builder: (device) => XBiometricForm(key: ValueKey(device?.updatedAt), libraryId: library.id, device: device),
      ),
    );
  }
}

/// -- Status, how to set up the machine, and the library's rules.
class XBiometricForm extends ConsumerStatefulWidget {
  const XBiometricForm({super.key, required this.libraryId, this.device});

  final String libraryId;

  /// Saved setup, or null before the first save.
  final BiometricDeviceModel? device;

  @override
  ConsumerState<XBiometricForm> createState() => _XBiometricFormState();
}

class _XBiometricFormState extends ConsumerState<XBiometricForm> {
  final _formKey = GlobalKey<FormState>();
  late bool _enabled = widget.device?.enabled ?? false;
  late String _brand = biometricBrands.contains(widget.device?.brand) ? widget.device!.brand! : biometricBrands.first;
  late bool _blockOnExpiry = widget.device?.blockOnExpiry ?? true;
  late bool _recordAttendance = widget.device?.recordAttendance ?? true;
  late final _model = TextEditingController(text: widget.device?.model);
  late final _serial = TextEditingController(text: widget.device?.serialNumber);
  late final _grace = TextEditingController(text: '${widget.device?.graceDays ?? 0}');
  late final _location = TextEditingController(text: widget.device?.location);
  late final _notes = TextEditingController(text: widget.device?.notes);

  @override
  void dispose() {
    for (final c in [_model, _serial, _grace, _location, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_enabled && !_formKey.currentState!.validate()) return;
    String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    await ref
        .read(biometricControllerProvider)
        .save(
          BiometricInput(
            enabled: _enabled,
            brand: _brand,
            model: text(_model),
            serialNumber: text(_serial),
            location: text(_location),
            notes: text(_notes),
            blockOnExpiry: _blockOnExpiry,
            graceDays: int.tryParse(_grace.text.trim()) ?? 0,
            recordAttendance: _recordAttendance,
          ),
        );
    XLoaders.successSnackBar(title: _enabled ? 'Biometric machine saved' : 'Biometric machine turned off');
  }

  Future<void> _assignIds(BiometricDeviceModel device) async {
    final ok = await XDialogs.confirm(
      context,
      title: 'Give machine IDs?',
      message:
          'Members without a machine ID get the next numbers, starting at ${device.nextFreeId}, and are added to the '
          'machine. Then enrol each member\'s finger on the machine under their ID.',
      confirmLabel: 'Give IDs',
      destructive: false,
    );
    if (!ok) return;
    final n = await ref.read(biometricControllerProvider).assignIds();
    XLoaders.successSnackBar(
      title: n == 0 ? 'Every member already has an ID' : '$n member${n == 1 ? '' : 's'} got a machine ID',
    );
  }

  Future<void> _resync() async {
    final ok = await XDialogs.confirm(
      context,
      title: 'Send everything again?',
      message:
          'Every member with a paid plan is sent to the machine again, with the fingerprints EDOX has saved. Use this '
          'after the machine was reset or replaced.',
      confirmLabel: 'Send again',
      destructive: false,
    );
    if (!ok) return;
    final n = await ref.read(biometricControllerProvider).resync();
    XLoaders.successSnackBar(title: '$n member${n == 1 ? '' : 's'} will be sent on the machine\'s next call');
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.device;
    final saved = device != null && device.enabled;

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          /// Status (once turned on)
          if (saved) ...[XBiometricStatusCard(device: device), const SizedBox(height: XSizes.spaceBtwItems)],

          /// On / off
          SwitchListTile(
            key: const ValueKey('biometric_enabled'),
            contentPadding: EdgeInsets.zero,
            value: _enabled,
            onChanged: (value) => setState(() => _enabled = value),
            title: const Text('Use a biometric machine'),
            subtitle: const Text('eSSL or ZKTeco with the "Cloud server (ADMS)" setting'),
            secondary: const Icon(Iconsax.finger_scan),
          ),

          if (_enabled) ...[
            const SizedBox(height: XSizes.sm),

            /// Machine
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _brand,
              decoration: const InputDecoration(prefixIcon: Icon(Iconsax.tag), labelText: 'Brand'),
              items: [for (final b in biometricBrands) DropdownMenuItem(value: b, child: Text(b))],
              onChanged: (value) => setState(() => _brand = value ?? _brand),
            ),
            const SizedBox(height: XSizes.spaceBtwInputFields),
            TextFormField(
              controller: _model,
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.mobile),
                labelText: 'Model (optional)',
                hintText: 'K90, X990, SilkBio ...',
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwInputFields),
            TextFormField(
              key: const ValueKey('biometric_serial'),
              controller: _serial,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9-]'))],
              validator: (value) =>
                  XValidator.validateEmptyText('Serial number', value) ??
                  (value!.trim().length < 4 ? 'Enter the full serial number.' : null),
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.barcode),
                labelText: 'Serial number *',
                helperText: 'On the machine: Menu > System Info > Device Info (or the sticker at the back).',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwInputFields),
            TextFormField(
              controller: _location,
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.location),
                labelText: 'Where it is (optional)',
                hintText: 'Main gate',
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwSections),

            /// Rules
            Text('Rules', style: Theme.of(context).textTheme.headlineSmall),
            SwitchListTile(
              key: const ValueKey('biometric_attendance'),
              contentPadding: EdgeInsets.zero,
              value: _recordAttendance,
              onChanged: (value) => setState(() => _recordAttendance = value),
              title: const Text('Record attendance from punches'),
              subtitle: const Text('First punch of the day checks in, the next one checks out.'),
            ),
            SwitchListTile(
              key: const ValueKey('biometric_block'),
              contentPadding: EdgeInsets.zero,
              value: _blockOnExpiry,
              onChanged: (value) => setState(() => _blockOnExpiry = value),
              title: const Text('Block access when the plan ends'),
              subtitle: const Text(
                'The member is taken off the machine after their end date. A fee payment or renewal puts them back '
                'with their fingerprints, automatically.',
              ),
            ),
            if (_blockOnExpiry)
              TextFormField(
                key: const ValueKey('biometric_grace'),
                controller: _grace,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (v) => XValidator.validateInt('Grace days', v, 0, 30),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Iconsax.calendar_tick),
                  labelText: 'Grace days after the end date',
                  helperText: '0 = blocked the day after the plan ends.',
                ),
              ),
            const SizedBox(height: XSizes.spaceBtwInputFields),
            TextFormField(
              controller: _notes,
              maxLines: 2,
              decoration: const InputDecoration(
                prefixIcon: Icon(Iconsax.note),
                labelText: 'Notes (optional)',
                alignLabelWithHint: true,
              ),
            ),
          ],
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Save
          XAsyncButton(label: 'Save', icon: Iconsax.tick_circle, onPressed: _save),

          /// Setup steps and member actions (after it is saved)
          if (saved && _enabled) ...[
            const SizedBox(height: XSizes.spaceBtwSections),
            XBiometricMachineSteps(device: device),
            const SizedBox(height: XSizes.spaceBtwSections),
            XAsyncButton(
              key: const ValueKey('biometric_assign_ids'),
              label: 'Give machine IDs to members without one',
              icon: Iconsax.user_tick,
              outlined: true,
              onPressed: () => _assignIds(device),
            ),
            const SizedBox(height: XSizes.sm),
            XAsyncButton(
              key: const ValueKey('biometric_resync'),
              label: 'Send everything to the machine again',
              icon: Iconsax.refresh,
              outlined: true,
              onPressed: _resync,
            ),
          ],
        ],
      ),
    );
  }
}

/// -- Online / offline, what is on the machine, and anything that needs the owner's attention.
class XBiometricStatusCard extends StatelessWidget {
  const XBiometricStatusCard({super.key, required this.device});

  final BiometricDeviceModel device;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = switch (device.status) {
      BiometricStatus.online => XColors.success,
      BiometricStatus.offline => XColors.warning,
      BiometricStatus.notConnected => XColors.darkGrey,
    };
    return XRoundedContainer(
      key: const ValueKey('biometric_status'),
      showBorder: true,
      borderColor: color.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(XSizes.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Iconsax.radar, color: color),
              const SizedBox(width: XSizes.sm),
              Expanded(
                child: Text(
                  '${device.brand ?? 'Machine'} ${device.serialNumber ?? ''}',
                  style: textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: XSizes.xs),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: XStatusChip(label: device.statusLabel, color: color),
              ),
            ],
          ),
          const SizedBox(height: XSizes.xs),
          Text(
            [device.lastContactLabel, if (device.firmware != null) 'firmware ${device.firmware}'].join(' · '),
            style: textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.sm),
          Wrap(
            spacing: XSizes.sm,
            runSpacing: XSizes.xs,
            children: [
              _Count('${device.linkedMembers} members linked'),
              _Count('${device.membersOnMachine} on the machine'),
              _Count('${device.fingerprintsSaved} with fingerprints saved'),
              _Count('${device.punchesToday} punches today'),
              if (device.pendingChanges > 0) _Count('${device.pendingChanges} changes waiting', color: XColors.info),
            ],
          ),

          /// Needs attention
          if (device.lastError != null && device.failedChanges > 0) ...[
            const SizedBox(height: XSizes.sm),
            _Note(icon: Iconsax.warning_2, color: XColors.error, text: device.lastError!),
          ],
          if (device.unknownIds.isNotEmpty) ...[
            const SizedBox(height: XSizes.sm),
            _Note(
              icon: Iconsax.user_search,
              color: XColors.warning,
              text:
                  'Punches from machine IDs that belong to no member: ${device.unknownIds.join(', ')}. Set the ID in '
                  'that member\'s details.',
            ),
          ],
        ],
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, {this.color = XColors.primary});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: XSizes.sm, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: Theme.of(context).textTheme.labelMedium!.apply(color: color)),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: XSizes.xs),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.labelMedium)),
      ],
    );
  }
}

/// -- What to set on the machine so it calls EDOX.
class XBiometricMachineSteps extends StatelessWidget {
  const XBiometricMachineSteps({super.key, required this.device});

  final BiometricDeviceModel device;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final address = device.serverAddress;
    final steps = [
      'On the machine open Menu > COMM. > Cloud Server Setting (some models: ADMS).',
      address == null
          ? 'Server address: ask EDOX support for it (Administration has not set it yet).'
          : 'Server address: $address  ·  Port: ${device.serverPort ?? '80'}  ·  Enable Domain Name: ON  ·  HTTPS: OFF',
      'Make sure the machine is on the internet (Wi-Fi or LAN cable) and its date and time are India time.',
      'Restart the machine. Within a minute this screen shows Online.',
      'Members with a machine ID are added to the machine. Enrol each finger there under that ID '
          '(User Mgt. > find the ID > Fingerprint).',
    ];
    return XRoundedContainer(
      key: const ValueKey('biometric_steps'),
      backgroundColor: XColors.info.withValues(alpha: 0.08),
      padding: const EdgeInsets.all(XSizes.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Set up the machine', style: textTheme.titleMedium),
          const SizedBox(height: XSizes.sm),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: XSizes.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 22, child: Text('${i + 1}.', style: textTheme.labelLarge)),
                  Expanded(
                    child: i == 1 && address != null
                        ? SelectableText(steps[i], style: textTheme.labelLarge)
                        : Text(steps[i], style: textTheme.labelMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
