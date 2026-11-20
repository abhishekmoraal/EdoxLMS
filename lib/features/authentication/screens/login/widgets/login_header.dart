import 'package:flutter/material.dart';

import '../../../../../utils/constants/enums.dart';
import '../../../../../utils/constants/sizes.dart';
import '../../../../../utils/constants/text_strings.dart';

class LoginHeader extends StatelessWidget {
  const LoginHeader({super.key, required this.role});

  final LoginRole role;

  @override
  Widget build(BuildContext context) {
    final isAdministration = role == LoginRole.administration;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isAdministration ? XTexts.administrationLoginTitle : XTexts.adminLoginTitle,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: XSizes.sm),
        Text(XTexts.loginHeading, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: XSizes.xs),
        Text(
          isAdministration ? XTexts.administrationLoginSubTitle : XTexts.adminLoginSubTitle,
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ],
    );
  }
}
