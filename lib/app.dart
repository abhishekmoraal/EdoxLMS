import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/authentication/controllers/session_guard.dart';
import 'features/authentication/screens/guest/guest_widgets.dart';
import 'features/personalization/controllers/theme_controller.dart';
import 'routes/app_router.dart';
import 'utils/constants/text_strings.dart';
import 'utils/popups/loaders.dart';
import 'utils/theme/theme.dart';

/// -- Use this Class to Setup themes, the router, and much more.
class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: XTexts.appName,
      debugShowCheckedModeBanner: false,
      themeMode: ref.watch(themeControllerProvider),
      theme: XAppTheme.lightTheme,
      darkTheme: XAppTheme.darkTheme,
      scaffoldMessengerKey: XLoaders.messengerKey,
      routerConfig: ref.watch(appRouterProvider),

      /// Max 3 devices: signs this device out when a newer login removed its session.
      builder: (context, child) => XSessionGuard(child: XGuestGate(child: child ?? const SizedBox.shrink())),
    );
  }
}
