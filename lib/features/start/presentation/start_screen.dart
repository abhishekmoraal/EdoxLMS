import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/config/app_info.dart';

/// First screen: Admin login is the main action; Administration is a small,
/// low-visibility link, since the product is for library owners.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 40,
                        backgroundColor: scheme.primaryContainer,
                        child: Icon(Icons.local_library_rounded,
                            size: 40, color: scheme.onPrimaryContainer),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'Welcome to ${AppInfo.productName}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Manage members, seats and fees for your library in one place.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 40),
                      FilledButton.icon(
                        onPressed: () => context.push(AppRoutes.adminLogin),
                        icon: const Icon(Icons.storefront_outlined),
                        label: const Text('You are Admin'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: TextButton(
                onPressed: () => context.push(AppRoutes.administrationLogin),
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                  textStyle: theme.textTheme.labelSmall,
                ),
                child: const Text('Administration? Click here'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
