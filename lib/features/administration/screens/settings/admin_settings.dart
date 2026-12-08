import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../common/widgets/texts/section_heading.dart';
import '../../../../data/repositories/administration/administration_repository.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/exceptions/exception_handler.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../app_control/controllers/app_config_controller.dart';
import '../../../app_control/models/app_config.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../controllers/administration_controller.dart';

/// -- One setting on the screen.
enum SettingKind { number, text, multiline, toggle, paymentMode, webPaymentMode }

class SettingField {
  const SettingField(this.key, this.label, this.kind, {this.help, this.fallback = ''});

  final String key, label;
  final SettingKind kind;
  final String? help;
  final String fallback;
}

/// -- Every Administration setting, in sections. All are stored in app_settings and apply without an app release.
const adminSettingSections = <(String, List<SettingField>)>[
  (
    'Login',
    [
      SettingField(
        'auth_otp_signup',
        'Require OTP on sign up',
        SettingKind.toggle,
        help: 'On: "Create your ID" sends an OTP to the mobile number (WhatsApp / SMS by MSG91). Off: no OTP.',
        fallback: 'false',
      ),
      SettingField(
        'auth_otp_signin',
        'Require OTP on sign in',
        SettingKind.toggle,
        help: 'On: Sign in needs the password and an OTP. Off: mobile number and password only.',
        fallback: 'false',
      ),
    ],
  ),
  (
    'Authentication',
    [
      SettingField(
        'auth_require_email_verification',
        'Require email verification on sign up',
        SettingKind.toggle,
        help: 'On: new accounts open the link we email before they can sign in. Off: they start right away.',
        fallback: 'true',
      ),
      SettingField(
        'auth_show_google',
        'Show Google Sign-In',
        SettingKind.toggle,
        help: 'Shows "Continue with Google" on "Login with email" (old accounts). Off: Google sign-in is refused.',
        fallback: 'false',
      ),
    ],
  ),
  (
    'Devices',
    [
      SettingField(
        'device_limit',
        'Devices per account',
        SettingKind.number,
        help: 'Android, iOS and web together. One more login logs out the oldest.',
        fallback: '3',
      ),
    ],
  ),
  (
    'Payments',
    [
      SettingField('payment_mode_android', 'Android app', SettingKind.paymentMode, fallback: 'razorpay'),
      SettingField('payment_mode_ios', 'iOS app', SettingKind.paymentMode, fallback: 'razorpay'),
      SettingField('payment_mode_web', 'Website', SettingKind.webPaymentMode, fallback: 'razorpay'),
      SettingField(
        'web_app_url',
        'Website address',
        SettingKind.text,
        help: 'Used by "Payment on web", e.g. https://app.edoxlibrary.com',
      ),
    ],
  ),
  (
    'Trial and plans',
    [
      SettingField('free_trial_days', 'Free trial (days)', SettingKind.number, fallback: '30'),
      SettingField(
        'grace_days',
        'Grace period (days)',
        SettingKind.number,
        help: 'After the plan ends: read-only and can pay. Then only the Reactivate screen.',
        fallback: '3',
      ),
      SettingField('plan_reminder_days', 'Plan-expiry reminder (days before)', SettingKind.number, fallback: '7'),
    ],
  ),
  (
    'Maintenance',
    [
      SettingField(
        'maintenance_mode',
        'Maintenance mode',
        SettingKind.toggle,
        help: 'The library apps show only the message below. Administration still works.',
        fallback: 'false',
      ),
      SettingField('maintenance_message', 'Maintenance message', SettingKind.multiline),
    ],
  ),
  (
    'Force update',
    [
      SettingField('min_version_android', 'Minimum Android version', SettingKind.text, fallback: '1.0.0'),
      SettingField('min_version_ios', 'Minimum iOS version', SettingKind.text, fallback: '1.0.0'),
    ],
  ),
  (
    'Data retention',
    [
      SettingField(
        'member_data_retention_days',
        'Delete member details after expiry (days)',
        SettingKind.number,
        help: 'Name, mobile, Aadhaar, address and email are removed. Payment records are always kept.',
        fallback: '30',
      ),
      SettingField('bin_retention_days', 'Empty the Bin after (days)', SettingKind.number, fallback: '30'),
    ],
  ),
  (
    'Limits',
    [
      SettingField('max_libraries_per_account', 'Libraries per account', SettingKind.number, fallback: '5'),
      SettingField('max_staff_per_library', 'Staff per library', SettingKind.number, fallback: '10'),
    ],
  ),
  (
    'Support contact',
    [
      SettingField(
        'support_whatsapp',
        'Support WhatsApp number',
        SettingKind.text,
        help: 'With country code, e.g. 919876543210',
      ),
      SettingField('support_email', 'Support email', SettingKind.text),
    ],
  ),
  (
    'Daily summary',
    [
      SettingField(
        'daily_summary_template',
        'Daily summary message',
        SettingKind.multiline,
        help: 'Placeholders: {today_earning} {monthly_earning} {members_added} {expiring}',
      ),
    ],
  ),
];

/// -- Administration > Settings.
class AdminSettingsScreen extends ConsumerStatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  ConsumerState<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends ConsumerState<AdminSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  final _values = <String, String>{};
  Map<String, String> _saved = const {};
  bool _loaded = false;
  String? _error;

  static Iterable<SettingField> get _fields => adminSettingSections.expand((s) => s.$2);

  static const _otpKeys = ['auth_otp_signup', 'auth_otp_signin'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final saved = await ref.read(administrationRepositoryProvider).fetchSettings();
      if (!mounted) return;
      setState(() {
        _saved = saved;
        for (final f in _fields) {
          final value = saved[f.key] ?? f.fallback;
          _values[f.key] = value;
          _controllers.putIfAbsent(f.key, TextEditingController.new).text = value;
        }
        _loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = XExceptionHandler.message(e));
    }
  }

  String _current(SettingField f) => switch (f.kind) {
    SettingKind.toggle || SettingKind.paymentMode || SettingKind.webPaymentMode => _values[f.key] ?? f.fallback,
    _ => _controllers[f.key]!.text.trim(),
  };

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final changed = {
      for (final f in _fields)
        if (_current(f) != (_saved[f.key] ?? f.fallback)) f.key: _current(f),
    };
    if (changed.isEmpty) {
      XLoaders.infoSnackBar(title: 'Nothing changed');
      return;
    }
    // An OTP setting can only be turned on once the server can send OTPs (MSG91 secrets in Supabase).
    final otpTurnedOn = _otpKeys.any((k) => changed[k] == 'true');
    if (otpTurnedOn && !await ref.read(authControllerProvider).otpProviderReady()) {
      throw 'OTP cannot be sent yet. Add the MSG91 secrets in Supabase > Edge Functions > Secrets first '
          '(see docs/SETUP.md), then turn this on.';
    }
    if (!mounted) return;
    // Sign-in settings change how everyone signs up or in: confirm first.
    final auth = [
      for (final f in adminSettingSections.take(2).expand((s) => s.$2))
        if (changed.containsKey(f.key)) '${f.label}: ${changed[f.key] == 'true' ? 'On' : 'Off'}',
    ];
    if (auth.isNotEmpty) {
      final ok = await XDialogs.confirm(
        context,
        title: 'Change sign-in settings?',
        message:
            '${auth.join('\n')}\n\nThis applies to new sign-ups and sign-ins at once. Existing accounts '
            'are not changed.',
        confirmLabel: 'Save',
        destructive: false,
      );
      if (!ok) return;
    }
    await ref.read(administrationRepositoryProvider).saveSettings(changed);
    _saved = {..._saved, ...changed};
    ref.invalidate(appConfigProvider);
    ref.invalidate(adminAuditLogProvider);
    XLoaders.successSnackBar(title: 'Settings saved', message: '${changed.length} changed. Apps pick them up at once.');
  }

  Widget _field(SettingField f) {
    final textTheme = Theme.of(context).textTheme;
    switch (f.kind) {
      case SettingKind.toggle:
        return SwitchListTile(
          key: ValueKey('setting_${f.key}'),
          contentPadding: EdgeInsets.zero,
          title: Text(f.label),
          subtitle: f.help == null ? null : Text(f.help!),
          value: _values[f.key] == 'true',
          onChanged: (v) => setState(() => _values[f.key] = '$v'),
        );
      case SettingKind.paymentMode:
      case SettingKind.webPaymentMode:
        final modes = f.kind == SettingKind.webPaymentMode
            ? const [PaymentMode.razorpay, PaymentMode.off]
            : PaymentMode.values;
        return Padding(
          padding: const EdgeInsets.only(bottom: XSizes.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(f.label, style: textTheme.titleSmall),
              const SizedBox(height: XSizes.xs),
              SegmentedButton<String>(
                key: ValueKey('setting_${f.key}'),
                showSelectedIcon: false,
                segments: [
                  for (final m in modes)
                    ButtonSegment(
                      value: m.value,
                      label: Text(
                        m == PaymentMode.razorpay && f.kind == SettingKind.webPaymentMode ? 'Razorpay' : m.label,
                      ),
                    ),
                ],
                selected: {_values[f.key] ?? f.fallback},
                onSelectionChanged: (s) => setState(() => _values[f.key] = s.first),
              ),
            ],
          ),
        );
      case SettingKind.number:
      case SettingKind.text:
      case SettingKind.multiline:
        return Padding(
          padding: const EdgeInsets.only(bottom: XSizes.spaceBtwInputFields),
          child: TextFormField(
            key: ValueKey('setting_${f.key}'),
            controller: _controllers[f.key],
            maxLines: f.kind == SettingKind.multiline ? 3 : 1,
            keyboardType: f.kind == SettingKind.number ? TextInputType.number : null,
            inputFormatters: f.kind == SettingKind.number ? [FilteringTextInputFormatter.digitsOnly] : null,
            validator: f.kind == SettingKind.number ? (v) => (v ?? '').trim().isEmpty ? 'Enter a number' : null : null,
            decoration: InputDecoration(
              labelText: f.label,
              helperText: f.help,
              helperMaxLines: 2,
              alignLabelWithHint: true,
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(myRolesProvider).value?.permissions.settings ?? false;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const XAppBar(title: Text('Settings'), showBackArrow: true),
      body: _error != null
          ? Center(child: Text(_error!))
          : !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(XSizes.defaultSpace),
                children: [
                  if (!canEdit)
                    XRoundedContainer(
                      backgroundColor: XColors.warning.withValues(alpha: 0.12),
                      child: Text(
                        'You can see the settings but not change them (no "Settings" permission).',
                        style: textTheme.titleSmall,
                      ),
                    ),
                  for (final (title, fields) in adminSettingSections) ...[
                    const SizedBox(height: XSizes.spaceBtwItems),
                    XSectionHeading(title: title, showActionButton: false),
                    const SizedBox(height: XSizes.sm),
                    for (final f in fields) _field(f),
                  ],
                  const SizedBox(height: XSizes.spaceBtwSections),
                  XAsyncButton(
                    label: 'Save settings',
                    icon: Iconsax.tick_circle,
                    errorTitle: 'Could not save',
                    onPressed: canEdit ? _save : null,
                  ),
                  const SizedBox(height: XSizes.spaceBtwSections),
                ],
              ),
            ),
    );
  }
}
