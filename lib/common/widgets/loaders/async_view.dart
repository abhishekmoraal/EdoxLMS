import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../utils/constants/colors.dart';
import '../../../utils/constants/sizes.dart';
import '../../../utils/exceptions/exception_handler.dart';
import 'animation_view.dart';

/// -- Shows a loader, an error with "Try again", or the data of an [AsyncValue].
class XAsyncView<T> extends StatelessWidget {
  const XAsyncView({super.key, required this.value, required this.builder, this.onRetry});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (value.hasValue) return builder(value.value as T);
    if (value.hasError) return XErrorView(error: value.error!, onRetry: onRetry);
    return const Center(
      child: Padding(padding: EdgeInsets.all(XSizes.xl), child: CircularProgressIndicator()),
    );
  }
}

class XErrorView extends StatelessWidget {
  const XErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Iconsax.warning_2, size: 40, color: XColors.warning),
            const SizedBox(height: XSizes.spaceBtwItems),
            Text(
              XExceptionHandler.message(error),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (onRetry != null) ...[
              const SizedBox(height: XSizes.spaceBtwItems),
              OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ],
        ),
      ),
    );
  }
}

/// -- Nothing to show yet, with an optional action.
class XEmptyState extends StatelessWidget {
  const XEmptyState({super.key, required this.icon, required this.title, this.subTitle, this.action, this.animation});

  final IconData icon;

  /// A Lottie file from XAssets shown instead of [icon] (plays once; [icon] stays the fallback).
  final String? animation;
  final String title;
  final String? subTitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (animation != null)
              XAnimation(animation!, size: 120, fallbackIcon: icon)
            else
              Icon(icon, size: 48, color: XColors.primary),
            const SizedBox(height: XSizes.spaceBtwItems),
            Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
            if (subTitle != null) ...[
              const SizedBox(height: XSizes.sm),
              Text(subTitle!, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium),
            ],
            if (action != null) ...[const SizedBox(height: XSizes.spaceBtwSections), action!],
          ],
        ),
      ),
    );
  }
}
