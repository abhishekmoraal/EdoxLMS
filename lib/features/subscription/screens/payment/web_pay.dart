import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../data/repositories/subscription/subscription_repository.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/exceptions/exception_handler.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/helpers/launcher_helper.dart';
import '../../../authentication/controllers/auth_controller.dart';
import '../../../library/controllers/library_controller.dart';
import '../../models/subscription_models.dart';
import '../widgets/subscription_widgets.dart';

/// -- The website's payment page opened from the Android / iOS app ("Payment on web"): `/pay?token=<one-time token>`.
/// The token signs the same user in (no second OTP), opens that library and shows what to pay. After paying,
/// "Back to app" returns to the app, which refreshes the subscription.
class WebPayScreen extends ConsumerStatefulWidget {
  const WebPayScreen({super.key, this.token});

  final String? token;

  @override
  ConsumerState<WebPayScreen> createState() => _WebPayScreenState();
}

class _WebPayScreenState extends ConsumerState<WebPayScreen> {
  String? _error;
  String? _libraryId;
  PaymentIntent? _intent;
  SubscriptionQuote? _quote;

  @override
  void initState() {
    super.initState();
    _redeem();
  }

  Future<void> _redeem() async {
    final token = widget.token;
    if (token == null || token.isEmpty) {
      setState(() => _error = 'Open this page with the Pay button in the EDOX Library app.');
      return;
    }
    try {
      final repository = ref.read(subscriptionRepositoryProvider);
      final redeemed = await repository.redeemWebHandoff(token);
      await ref.read(activeRoleProvider.notifier).openLibrary(redeemed.libraryId);
      ref.invalidate(myLibrariesProvider);
      final intent = redeemed.intent;
      final quote = intent.type == PaymentType.extraSeats || intent.planId != null || intent.months != null
          ? await repository.quote(redeemed.libraryId, intent)
          : null;
      if (!mounted) return;
      if (quote == null) {
        context.go(XRoutes.subscription); // nothing chosen yet: the library's subscription page
        return;
      }
      setState(() {
        _libraryId = redeemed.libraryId;
        _intent = intent;
        _quote = quote;
      });
    } catch (e) {
      if (mounted) setState(() => _error = XExceptionHandler.message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: const XAppBar(title: Text('Payment')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(XSizes.defaultSpace),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: _error != null
                ? Column(
                    key: const ValueKey('web_pay_error'),
                    children: [
                      const Icon(Iconsax.link_21, size: 56, color: XColors.error),
                      const SizedBox(height: XSizes.spaceBtwItems),
                      Text(_error!, textAlign: TextAlign.center, style: textTheme.titleMedium),
                      const SizedBox(height: XSizes.spaceBtwSections),
                      OutlinedButton.icon(
                        onPressed: () => XLauncher.openUrl(XRoutes.appSubscriptionLink),
                        icon: const Icon(Iconsax.mobile),
                        label: const Text('Back to app'),
                      ),
                    ],
                  )
                : _quote == null
                ? const Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: XSizes.spaceBtwItems),
                      Text('Opening your payment page...'),
                    ],
                  )
                : Column(
                    key: const ValueKey('web_pay_ready'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_intent!.type.label, style: textTheme.headlineSmall),
                      const SizedBox(height: XSizes.spaceBtwItems),
                      XQuoteBox(quote: _quote!),
                      const SizedBox(height: XSizes.spaceBtwSections),
                      XAsyncButton(
                        label: 'Pay ${XHelperFunctions.formatRupees(_quote!.amount)}',
                        icon: Iconsax.card,
                        errorTitle: 'Could not start the payment',
                        onPressed: () => XPayments.start(context, ref, _intent!, fromApp: true, libraryId: _libraryId),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
