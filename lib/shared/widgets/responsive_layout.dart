import 'package:flutter/material.dart';

/// Breakpoints aligned with the SewaKasir Stitch tablet responsive specs.
class AppBreakpoints {
  AppBreakpoints._();

  /// Switches bottom dock -> left side-rail, 4-col KPI, 2-col home queue.
  static const double tablet = 640.0;

  /// Activates Settings master-detail split view (350px master + detail pane).
  static const double split = 840.0;

  /// Activates 2-column form/detail/inventory/kasir grids and 3-col home queue.
  static const double wide = 900.0;

  /// Activates 2-column Bulk Import split workspace.
  static const double importWide = 960.0;

  static const double maxContentWidth = 1080.0;
}

extension ResponsiveContext on BuildContext {
  double get screenWidth => MediaQuery.sizeOf(this).width;

  /// Portrait phones (including raw-pixel 1080x2400 / 1080x1920 phone viewports)
  /// have tall aspect ratios (>= 1.75) and stay in mobile layout.
  bool get isTallPhoneAspect {
    final size = MediaQuery.sizeOf(this);
    return size.width > 0 && (size.height / size.width) >= 1.75;
  }

  bool get isTablet => !isTallPhoneAspect && screenWidth >= AppBreakpoints.tablet;
  bool get isSplit => !isTallPhoneAspect && screenWidth >= AppBreakpoints.split;
  bool get isWide => !isTallPhoneAspect && screenWidth >= AppBreakpoints.wide;
  bool get isImportWide =>
      !isTallPhoneAspect && screenWidth >= AppBreakpoints.importWide;
}

/// Propagates whether the active shell renders a bottom navigation dock.
/// Defaults to `true` outside `MainNavigationShell` so standalone tests keep
/// existing mobile [DockClearance] expectations intact.
class ResponsiveNavigationScope extends InheritedWidget {
  final bool hasBottomDock;
  final bool isSplitDetail;

  const ResponsiveNavigationScope({
    super.key,
    required this.hasBottomDock,
    this.isSplitDetail = false,
    required super.child,
  });

  static bool hasBottomDockOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<ResponsiveNavigationScope>();
    return scope?.hasBottomDock ?? true;
  }

  static bool isSplitDetailOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<ResponsiveNavigationScope>();
    return scope?.isSplitDetail ?? false;
  }

  @override
  bool updateShouldNotify(ResponsiveNavigationScope oldWidget) =>
      hasBottomDock != oldWidget.hasBottomDock ||
      isSplitDetail != oldWidget.isSplitDetail;
}

/// Centers content on tablet/wide viewports with a bounded max-width.
class ResponsiveContentBox extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;

  const ResponsiveContentBox({
    super.key,
    required this.child,
    this.maxWidth = AppBreakpoints.maxContentWidth,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    Widget content = child;
    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: content,
      ),
    );
  }
}

/// Stacks [left] and [right] vertically below [breakpoint], and places them
/// side-by-side with [leftFlex] : [rightFlex] proportions at or above it.
class ResponsiveSplitView extends StatelessWidget {
  final Widget left;
  final Widget right;
  final double breakpoint;
  final int leftFlex;
  final int rightFlex;
  final double gap;
  final double verticalGap;
  final CrossAxisAlignment crossAxisAlignment;

  const ResponsiveSplitView({
    super.key,
    required this.left,
    required this.right,
    this.breakpoint = AppBreakpoints.wide,
    this.leftFlex = 1,
    this.rightFlex = 1,
    this.gap = 18,
    this.verticalGap = 16,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Match Stitch CSS `@media (min-width: ...)` viewport breakpoints while
        // still preventing narrow embedded sheets/cards from splitting.
        final shouldSplit =
            !context.isTallPhoneAspect &&
            context.screenWidth >= breakpoint &&
            constraints.maxWidth >= 560;
        if (!shouldSplit) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              left,
              SizedBox(height: verticalGap),
              right,
            ],
          );
        }
        return Row(
          crossAxisAlignment: crossAxisAlignment,
          children: [
            Expanded(flex: leftFlex, child: left),
            SizedBox(width: gap),
            Expanded(flex: rightFlex, child: right),
          ],
        );
      },
    );
  }
}

/// Dynamic-height multi-column grid using [Wrap] + [LayoutBuilder].
/// Safe for cards with varying heights without fixed-aspect-ratio overflows.
class ResponsiveWrapGrid extends StatelessWidget {
  final List<Widget> children;
  final int columns;
  final double spacing;
  final double runSpacing;
  final bool equalHeightRows;

  const ResponsiveWrapGrid({
    super.key,
    required this.children,
    required this.columns,
    this.spacing = 12,
    this.runSpacing = 12,
    this.equalHeightRows = false,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    if (columns <= 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: runSpacing),
            children[i],
          ],
        ],
      );
    }

    if (equalHeightRows) {
      final colCount = columns.clamp(1, 4);
      final rows = <Widget>[];
      for (var i = 0; i < children.length; i += colCount) {
        if (i > 0 && runSpacing > 0) rows.add(SizedBox(height: runSpacing));
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < colCount; c++) ...[
                  if (c > 0) SizedBox(width: spacing),
                  Expanded(
                    child: (i + c) < children.length
                        ? children[i + c]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: rows,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final colCount = columns.clamp(1, 4);
        final itemWidth =
            ((constraints.maxWidth - spacing * (colCount - 1)) / colCount)
                .clamp(0.0, double.infinity);
        return Wrap(
          spacing: spacing,
          runSpacing: runSpacing,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}
