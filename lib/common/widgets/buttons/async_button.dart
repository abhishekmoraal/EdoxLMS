import 'package:flutter/material.dart';

import '../../../utils/exceptions/exception_handler.dart';
import '../../../utils/popups/loaders.dart';

/// -- Full-width button that runs an async action: shows a loader, blocks double taps, and shows
/// errors as a snack bar. Returns normally on success so the caller can close the screen.
class XAsyncButton extends StatefulWidget {
  const XAsyncButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.errorTitle = 'Could not save',
    this.outlined = false,
    this.icon,
    this.leading,
  });

  final String label, errorTitle;
  final Future<void> Function()? onPressed;
  final bool outlined;
  final IconData? icon;

  /// A widget shown before the label instead of [icon] (e.g. the Google mark).
  final Widget? leading;

  @override
  State<XAsyncButton> createState() => _XAsyncButtonState();
}

class _XAsyncButtonState extends State<XAsyncButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy || widget.onPressed == null) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } catch (e) {
      XLoaders.errorSnackBar(title: widget.errorTitle, message: XExceptionHandler.message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _busy
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : Text(widget.label);
    final onPressed = widget.onPressed == null || _busy ? null : _run;
    final icon = _busy ? null : widget.leading ?? (widget.icon == null ? null : Icon(widget.icon));
    return SizedBox(
      width: double.infinity,
      child: widget.outlined
          ? OutlinedButton.icon(onPressed: onPressed, icon: icon, label: child)
          : ElevatedButton.icon(onPressed: onPressed, icon: icon, label: child),
    );
  }
}

/// -- Runs an action from a menu or list tile with the same error handling.
Future<bool> xRun(Future<void> Function() action, {String errorTitle = 'Something went wrong', String? success}) async {
  try {
    await action();
    if (success != null) XLoaders.successSnackBar(title: success);
    return true;
  } catch (e) {
    XLoaders.errorSnackBar(title: errorTitle, message: XExceptionHandler.message(e));
    return false;
  }
}
