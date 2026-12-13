import 'package:flutter/material.dart';

/// Single source of truth for the SewaKasir brand logo, used by the
/// bootstrap splash and the login screen so both render the exact same asset.
class BrandLogo extends StatelessWidget {
  final double width;

  const BrandLogo({super.key, this.width = 160});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/branding/splash_logo.png',
      key: const Key('app_brand_logo'),
      width: width,
      fit: BoxFit.contain,
    );
  }
}
