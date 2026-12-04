import 'package:flutter/material.dart';

import '../../../../../utils/constants/sizes.dart';

/// -- Title and subtitle of the Sign in and Create your ID screens.
class LoginHeader extends StatelessWidget {
  const LoginHeader({super.key, required this.title, required this.subTitle});

  final String title, subTitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: XSizes.sm),
        Text(subTitle, style: Theme.of(context).textTheme.labelMedium),
      ],
    );
  }
}
