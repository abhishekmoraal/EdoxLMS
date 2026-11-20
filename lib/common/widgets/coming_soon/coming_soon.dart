import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../utils/constants/colors.dart';
import '../../../utils/constants/sizes.dart';
import '../../../utils/constants/text_strings.dart';
import '../appbar/appbar.dart';

/// -- Placeholder body for screens that later build steps will fill in.
class XComingSoon extends StatelessWidget {
  const XComingSoon({super.key, required this.title, this.icon});

  final String title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon ?? Iconsax.timer_1, size: 48, color: XColors.primary),
            const SizedBox(height: XSizes.spaceBtwItems),
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: XSizes.sm),
            Text(XTexts.xComingSoon, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium),
          ],
        ),
      ),
    );
  }
}

/// -- A full page with an app bar around [XComingSoon].
class XComingSoonScreen extends StatelessWidget {
  const XComingSoonScreen({super.key, required this.title, this.icon, this.showBackArrow = false});

  final String title;
  final IconData? icon;
  final bool showBackArrow;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: XAppBar(title: Text(title), showBackArrow: showBackArrow),
      body: XComingSoon(title: title, icon: icon),
    );
  }
}
