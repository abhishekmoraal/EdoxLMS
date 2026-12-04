import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../utils/assets/app_assets.dart';
import '../../../utils/constants/colors.dart';

/// -- The EDOX Library logo (XAssets.logo). Falls back to a book icon if the file is missing.
class XLogo extends StatelessWidget {
  const XLogo({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      XAssets.logo,
      key: const ValueKey('edox_logo'),
      width: size,
      height: size,
      semanticLabel: 'EDOX Library',
      errorBuilder: (_, _, _) => Icon(Iconsax.book_1, size: size * 0.8, color: XColors.primary),
    );
  }
}

/// -- A small image icon from XAssets (e.g. the Google "G"). Shows nothing if the file is missing.
class XAssetIcon extends StatelessWidget {
  const XAssetIcon(this.path, {super.key, this.size = 22});

  final String path;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      path,
      width: size,
      height: size,
      errorBuilder: (_, _, _) => SizedBox(width: size, height: size),
    );
  }
}
