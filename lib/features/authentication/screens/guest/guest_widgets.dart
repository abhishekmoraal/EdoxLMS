import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../data/repositories/guest/guest_mode.dart';
import '../../../../routes/app_router.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/guest/guest.dart';
import '../../controllers/guest_reset.dart';

/// -- Around the whole app: when a guest tries to save or change something (the guest backend refuses it), shows
/// "Create your account to do this" and remembers the screen, so the app comes back to it after sign in.
class XGuestGate extends ConsumerStatefulWidget {
  const XGuestGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<XGuestGate> createState() => _XGuestGateState();
}

class _XGuestGateState extends ConsumerState<XGuestGate> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    XGuest.onAccountNeeded = _show;
  }

  @override
  void dispose() {
    if (XGuest.onAccountNeeded == _show) XGuest.onAccountNeeded = null;
    super.dispose();
  }

  Future<void> _show() async {
    if (_open || !mounted || !ref.read(guestModeProvider)) return;
    final router = ref.read(appRouterProvider);
    final navigatorContext = router.routerDelegate.navigatorKey.currentContext;
    if (navigatorContext == null) return;
    ref.read(guestReturnProvider.notifier).remember(router.routerDelegate.currentConfiguration.uri.toString());
    _open = true;
    await XGuestAccountSheet.show(navigatorContext, router);
    _open = false;
  }

  @override
  Widget build(BuildContext context) {
    // Demo and real data never mix: rebuild the library data on every switch (sign in / sign up / sign out).
    ref.listen(guestModeProvider, (was, now) {
      if (was == null || was == now) return;
      XGuestReset.clear(ref);
      // Signed out: back to Guest mode on Home (nothing of the account stays on screen).
      if (now) {
        ref.read(guestReturnProvider.notifier).clear();
        WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(appRouterProvider).go(XRoutes.home));
      }
    });
    return widget.child;
  }
}

/// -- "Create your account to do this" with Sign up / Sign in.
class XGuestAccountSheet extends StatelessWidget {
  const XGuestAccountSheet({super.key, required this.onSignUp, required this.onSignIn});

  final VoidCallback onSignUp, onSignIn;

  static Future<void> show(BuildContext context, GoRouter router) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => XGuestAccountSheet(
        onSignUp: () {
          Navigator.of(sheetContext).pop();
          router.push(XRoutes.signUp);
        },
        onSignIn: () {
          Navigator.of(sheetContext).pop();
          router.push(XRoutes.login);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      key: const ValueKey('guest_sheet'),
      padding: const EdgeInsets.fromLTRB(XSizes.defaultSpace, XSizes.md, XSizes.defaultSpace, XSizes.defaultSpace),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              padding: const EdgeInsets.all(XSizes.md),
              decoration: BoxDecoration(color: XColors.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: const Icon(Iconsax.user_add, color: XColors.primary, size: 32),
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
          Text('Create your account to do this', style: textTheme.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: XSizes.sm),
          Text(
            'You are exploring a demo library. Create your free account to save your own members, seats, fees and '
            'attendance.',
            style: textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: XSizes.spaceBtwSections),
          ElevatedButton(key: const ValueKey('guest_sign_up'), onPressed: onSignUp, child: const Text('Sign up')),
          const SizedBox(height: XSizes.sm),
          OutlinedButton(key: const ValueKey('guest_sign_in'), onPressed: onSignIn, child: const Text('Sign in')),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Not now')),
        ],
      ),
    );
  }
}

/// -- The banner on top of the app in Guest mode.
class XGuestBanner extends StatelessWidget {
  const XGuestBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialBanner(
      key: const ValueKey('guest_banner'),
      backgroundColor: XColors.primary.withValues(alpha: 0.12),
      leading: const Icon(Iconsax.user_octagon, color: XColors.primary),
      content: const Text('You are in Guest mode. Create your account to start using your library.'),
      actions: [
        TextButton(
          key: const ValueKey('guest_get_started'),
          onPressed: () => context.push(XRoutes.signUp),
          child: const Text('Get started'),
        ),
      ],
    );
  }
}

/// -- Settings in Guest mode: create an account or sign in.
class XGuestSettingsCard extends StatelessWidget {
  const XGuestSettingsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return XRoundedContainer(
      key: const ValueKey('guest_settings'),
      showBorder: true,
      borderColor: XColors.primary.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(XSizes.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Iconsax.user_octagon, color: XColors.primary),
              const SizedBox(width: XSizes.sm),
              Expanded(child: Text('You are in Guest mode', style: textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: XSizes.xs),
          Text(
            'Everything here is sample data. Create your account to set up your own library: details, location, '
            'shifts and prices. It starts on the free plan.',
            style: textTheme.labelMedium,
          ),
          const SizedBox(height: XSizes.spaceBtwItems),
          ElevatedButton(
            key: const ValueKey('guest_create_account'),
            onPressed: () => context.push(XRoutes.signUp),
            child: const Text('Create account'),
          ),
          const SizedBox(height: XSizes.sm),
          OutlinedButton(
            key: const ValueKey('guest_settings_sign_in'),
            onPressed: () => context.push(XRoutes.login),
            child: const Text('Sign in'),
          ),
        ],
      ),
    );
  }
}
