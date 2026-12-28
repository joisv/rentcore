import 'package:flutter/material.dart';

import 'responsive_layout.dart';

/// Constant height allocated for the floating capsule bottom dock
/// including vertical floating margins and shadow clearance.
const double kDockHeight = 96.0;

/// A spacer widget placed at the bottom of scroll views to ensure the last
/// items or interactive buttons are never obscured behind FloatingCapsuleDock.
class DockClearance extends StatelessWidget {
  final double extra;

  const DockClearance({
    super.key,
    this.extra = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;
    final hasDock = ResponsiveNavigationScope.hasBottomDockOf(context);
    return SizedBox(height: (hasDock ? kDockHeight : 16.0) + bottomSafeArea + extra);
  }
}
