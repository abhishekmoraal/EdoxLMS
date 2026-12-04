import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../constants/colors.dart';
import '../guest/guest.dart';

class XLoaders {
  /// Given to MaterialApp in app.dart so snack bars can be shown from controllers too.
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();

  static void successSnackBar({required String title, String message = ''}) {
    _show(title, message, XColors.success, Iconsax.tick_circle);
  }

  static void warningSnackBar({required String title, String message = ''}) {
    _show(title, message, XColors.warning, Iconsax.warning_2);
  }

  static void errorSnackBar({required String title, String message = ''}) {
    _show(title, message, XColors.error, Iconsax.close_circle);
  }

  static void infoSnackBar({required String title, String message = ''}) {
    _show(title, message, XColors.info, Iconsax.info_circle);
  }

  static void _show(String title, String message, Color color, IconData icon) {
    // Guest mode: the "Create your account" sheet is shown instead of an error.
    if (message == XGuest.message) return;
    final messenger = messengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: color,
          duration: const Duration(seconds: 3),
          margin: const EdgeInsets.all(16),
          content: Row(
            children: [
              Icon(icon, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                    if (message.isNotEmpty) Text(message, style: const TextStyle(color: Colors.white)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
  }
}
