import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../common/widgets/buttons/async_button.dart';
import '../../../../../common/widgets/images/logo.dart';
import '../../../../../utils/assets/app_assets.dart';
import '../../../../../utils/constants/text_strings.dart';
import '../../../controllers/auth_controller.dart';

/// -- "Continue with Google": opens Google's account picker (Supabase Auth). Used by Sign in and Create your ID.
class XGoogleButton extends ConsumerWidget {
  const XGoogleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return XAsyncButton(
      key: const ValueKey('google_sign_in'),
      label: XTexts.continueWithGoogle,
      outlined: true,
      leading: const XAssetIcon(XAssets.googleIcon, size: 20),
      errorTitle: 'Could not sign in',
      onPressed: () => ref.read(authControllerProvider).signInWithGoogle(),
    );
  }
}
