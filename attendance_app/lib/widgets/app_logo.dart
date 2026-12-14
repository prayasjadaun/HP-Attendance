import 'package:flutter/material.dart';

/// HP Presence app logo (same art as the app icon), with iOS-style corners.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 48});
  final double size;

  static const asset = 'assets/logo/hp_presence_icon.png';

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.225),
    child: Image.asset(asset, width: size, height: size, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
  );
}
