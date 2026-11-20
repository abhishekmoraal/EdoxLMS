import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/utils/formatters.dart';

enum LoginRole { admin, administration }

/// Mobile-number login. WhatsApp OTP sending is wired up in the login step;
/// for now this validates the number and, in debug builds, offers a preview
/// shortcut into the app.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.role});

  final LoginRole role;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _mobile = TextEditingController();

  bool get _isAdministration => widget.role == LoginRole.administration;

  @override
  void dispose() {
    _mobile.dispose();
    super.dispose();
  }

  void _sendOtp() {
    if (!_formKey.currentState!.validate()) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('WhatsApp OTP will be connected in the login build step.'),
      ),
    );
  }

  void _previewApp() => context.go(
        _isAdministration ? AppRoutes.administration : AppRoutes.home,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isAdministration ? 'Administration login' : 'Admin login'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Enter your mobile number',
                        style: theme.textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(
                      _isAdministration
                          ? 'Only approved Administration numbers can sign in.'
                          : 'We will send a one-time code on WhatsApp.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _mobile,
                      keyboardType: TextInputType.phone,
                      autofillHints: const [AutofillHints.telephoneNumberNational],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(10),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Mobile number',
                        prefixText: '+91 ',
                      ),
                      validator: (value) => isValidIndianMobile(value ?? '')
                          ? null
                          : 'Enter a valid 10-digit mobile number',
                      onFieldSubmitted: (_) => _sendOtp(),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _sendOtp,
                      child: const Text('Send OTP on WhatsApp'),
                    ),
                    if (kDebugMode) ...[
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _previewApp,
                        child: const Text('Skip to app (developer preview)'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
