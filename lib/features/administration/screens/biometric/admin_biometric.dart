import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../data/repositories/biometric/biometric_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../biometric/controllers/biometric_controller.dart';
import '../../../biometric/models/biometric_device_model.dart';

/// -- Administration > Biometric: every library's machine setup (read-only) and the global on/off switch.
class AdminBiometricScreen extends ConsumerStatefulWidget {
  const AdminBiometricScreen({super.key});

  @override
  ConsumerState<AdminBiometricScreen> createState() => _AdminBiometricScreenState();
}

enum _Filter { all, enabled, notEnabled }

class _AdminBiometricScreenState extends ConsumerState<AdminBiometricScreen> {
  _Filter _filter = _Filter.all;

  Future<void> _setAllowed(bool value) async {
    await xRun(() async {
      await ref
          .read(administrationRepositoryProvider)
          .saveSetting(BiometricRepository.allowedSettingKey, value ? 'true' : 'false');
      ref.invalidate(biometricAllowedProvider);
      XLoaders.successSnackBar(title: value ? 'Biometric setup allowed' : 'Biometric setup turned off');
    }, errorTitle: 'Could not save');
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final allowed = ref.watch(biometricAllowedProvider);

    return Scaffold(
      appBar: const XAppBar(title: Text('Biometric'), showBackArrow: true),
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(biometricAllowedProvider);
          return ref.refresh(adminBiometricListProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          children: [
            /// Global setting
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Iconsax.finger_scan),
              title: const Text('Allow biometric setup for libraries'),
              subtitle: const Text('When off, "Biometric" is hidden in Manage for every library.'),
              value: allowed.value ?? false,
              onChanged: allowed.hasValue ? _setAllowed : null,
            ),
            const SizedBox(height: XSizes.spaceBtwItems),

            /// Where machines call (the relay), shown to owners in their setup steps
            const XBiometricServerCard(),
            const SizedBox(height: XSizes.spaceBtwItems),

            /// Filter
            SegmentedButton<_Filter>(
              segments: const [
                ButtonSegment(value: _Filter.all, label: Text('All')),
                ButtonSegment(value: _Filter.enabled, label: Text('Enabled')),
                ButtonSegment(value: _Filter.notEnabled, label: Text('Not enabled')),
              ],
              selected: {_filter},
              onSelectionChanged: (selection) => setState(() => _filter = selection.first),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),

            /// Libraries
            XAsyncView<List<AdminBiometricRow>>(
              value: ref.watch(adminBiometricListProvider),
              onRetry: () => ref.invalidate(adminBiometricListProvider),
              builder: (rows) {
                final shown = rows.where(
                  (r) => switch (_filter) {
                    _Filter.all => true,
                    _Filter.enabled => r.enabled,
                    _Filter.notEnabled => !r.enabled,
                  },
                );
                if (shown.isEmpty) {
                  return const XEmptyState(icon: Iconsax.finger_scan, title: 'No libraries here');
                }
                return Column(
                  children: [
                    for (final r in shown) ...[
                      InkWell(
                        onTap: () => _showDetails(context, r),
                        borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                        child: XRoundedContainer(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text(r.libraryName, style: textTheme.titleLarge)),
                                  XStatusChip(label: r.statusLabel, color: biometricStatusColor(r.status)),
                                ],
                              ),
                              const SizedBox(height: XSizes.xs),
                              Text(
                                'Enabled: ${r.enabled ? 'Yes' : 'No'}${r.brand != null ? ' · ${r.brand}' : ''}',
                                style: textTheme.bodyMedium,
                              ),
                              if (r.serialNumber != null)
                                Text('Serial: ${r.serialNumber}', style: textTheme.labelMedium),
                              if (r.updatedAt != null)
                                Text(
                                  'Last updated ${XHelperFunctions.formatDateTime(r.updatedAt!)}',
                                  style: textTheme.labelMedium,
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: XSizes.sm),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Read-only details of one library's machine.
  Future<void> _showDetails(BuildContext context, AdminBiometricRow row) {
    return XDialogs.sheet(
      context,
      title: row.libraryName,
      child: Consumer(
        builder: (context, ref, _) => XAsyncView<BiometricDeviceModel?>(
          value: ref.watch(adminBiometricDeviceProvider(row.libraryId)),
          builder: (d) => d == null
              ? const Text('This library has not set up a biometric machine.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    XInfoRow(label: 'Enabled', value: d.enabled ? 'Yes' : 'No', icon: Iconsax.finger_scan),
                    XInfoRow(label: 'Status', value: d.statusLabel, icon: Iconsax.radar),
                    XInfoRow(label: 'Brand', value: d.brand, icon: Iconsax.tag),
                    XInfoRow(label: 'Model', value: d.model, icon: Iconsax.mobile),
                    XInfoRow(label: 'Serial number', value: d.serialNumber, icon: Iconsax.barcode),
                    XInfoRow(label: 'Last contact', value: d.lastContactLabel, icon: Iconsax.clock),
                    XInfoRow(label: 'Firmware', value: d.firmware, icon: Iconsax.cpu),
                    XInfoRow(
                      label: 'Members',
                      value: '${d.linkedMembers} linked · ${d.membersOnMachine} on the machine',
                      icon: Iconsax.people,
                    ),
                    XInfoRow(
                      label: 'Rules',
                      value: [
                        if (d.recordAttendance) 'records attendance',
                        if (d.blockOnExpiry) 'blocks ${d.graceDays} day(s) after the plan ends',
                      ].join(', '),
                      icon: Iconsax.setting_2,
                    ),
                    if (d.lastError != null)
                      XInfoRow(label: 'Last problem', value: d.lastError, icon: Iconsax.warning_2),
                    XInfoRow(label: 'Location', value: d.location, icon: Iconsax.location),
                    XInfoRow(label: 'Notes', value: d.notes, icon: Iconsax.note),
                    XInfoRow(
                      label: 'Last updated',
                      value: d.updatedAt == null ? null : XHelperFunctions.formatDateTime(d.updatedAt!),
                      icon: Iconsax.calendar_1,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// -- Status colour on the Administration list.
Color biometricStatusColor(BiometricStatus status) => switch (status) {
  BiometricStatus.online => XColors.success,
  BiometricStatus.offline => XColors.warning,
  BiometricStatus.notConnected => XColors.darkGrey,
};

/// -- The address and port of the ADMS relay (docs/SETUP.md section 12). Owners see it in their setup steps.
class XBiometricServerCard extends ConsumerStatefulWidget {
  const XBiometricServerCard({super.key});

  @override
  ConsumerState<XBiometricServerCard> createState() => _XBiometricServerCardState();
}

class _XBiometricServerCardState extends ConsumerState<XBiometricServerCard> {
  final _address = TextEditingController();
  final _port = TextEditingController(text: '80');
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    ref.read(administrationRepositoryProvider).fetchSettings().then((values) {
      if (!mounted) return;
      setState(() {
        _address.text = values[BiometricRepository.serverAddressKey] ?? '';
        _port.text = (values[BiometricRepository.serverPortKey] ?? '').isEmpty
            ? '80'
            : values[BiometricRepository.serverPortKey]!;
        _loaded = true;
      });
    }, onError: (_) => setState(() => _loaded = true));
  }

  @override
  void dispose() {
    _address.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await ref.read(administrationRepositoryProvider).saveSettings({
      BiometricRepository.serverAddressKey: _address.text.trim(),
      BiometricRepository.serverPortKey: _port.text.trim(),
    });
    XLoaders.successSnackBar(title: 'Machine server address saved');
  }

  @override
  Widget build(BuildContext context) {
    return XRoundedContainer(
      showBorder: true,
      padding: const EdgeInsets.all(XSizes.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Machine server address', style: Theme.of(context).textTheme.titleMedium),
          Text(
            'The relay domain the machines call (no http://). Owners see it in their setup steps.',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextField(
            key: const ValueKey('biometric_server_address'),
            controller: _address,
            enabled: _loaded,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Server address', hintText: 'adms.example.com'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          TextField(
            key: const ValueKey('biometric_server_port'),
            controller: _port,
            enabled: _loaded,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Port'),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          XAsyncButton(label: 'Save address', onPressed: _loaded ? _save : null),
        ],
      ),
    );
  }
}
