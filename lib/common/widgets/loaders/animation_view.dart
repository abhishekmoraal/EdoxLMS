import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../../utils/constants/colors.dart';

/// -- A Lottie animation from XAssets (e.g. XAssets.lottieSuccess). When the phone asks for less motion it shows
/// the last frame; if the file is missing or broken it shows [fallbackIcon] instead.
class XAnimation extends StatelessWidget {
  const XAnimation(this.path, {super.key, this.size = 140, this.repeat = false, this.fallbackIcon});

  final String path;
  final double size;

  /// Loop (loading); otherwise it plays once.
  final bool repeat;
  final IconData? fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return SizedBox(
      width: size,
      height: size,
      child: Lottie.asset(
        path,
        repeat: repeat && !still,
        // Less motion: show the finished picture (the last frame).
        controller: still ? const AlwaysStoppedAnimation(1.0) : null,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Icon(fallbackIcon ?? Icons.image_outlined, size: size * 0.5, color: XColors.primary),
      ),
    );
  }
}
