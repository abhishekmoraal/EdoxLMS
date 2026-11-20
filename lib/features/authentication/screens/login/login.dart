import 'package:flutter/material.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import 'widgets/login_form.dart';
import 'widgets/login_header.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key, required this.role});

  final LoginRole role;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const XAppBar(showBackArrow: true),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  /// Title and SubTitle
                  LoginHeader(role: role),

                  /// Form
                  LoginForm(role: role),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
