import 'package:flutter/material.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../utils/constants/sizes.dart';
import 'widgets/plans_view.dart';

/// -- Plans: choose a plan and a period, see the server's price, pay. Also used to renew and to upgrade.
class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key, this.reason});

  /// e.g. "All 50 seats of your plan are in use."
  final String? reason;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const XAppBar(title: Text('Plans'), showBackArrow: true),
      body: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          if (reason != null) ...[
            Text(reason!, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: XSizes.spaceBtwItems),
          ],
          const XPlansView(),
        ],
      ),
    );
  }
}
