import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../constants/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../theme/app_theme.dart';

/// Lightweight, one-shot native [OverlayEntry] spotlight coach mark that dims
/// the screen around a target [GlobalKey] and positions an Airy Minimalist
/// [AppColors.surface] tooltip card above or below the target without overflow.
class SpotlightGuideOverlay {
  SpotlightGuideOverlay._();

  static OverlayEntry? _activeEntry;
  static GlobalKey? _activeTargetKey;

  /// Whether a spotlight guide overlay is currently visible.
  static bool get isActive => _activeEntry != null && _activeEntry!.mounted;

  /// Dismisses any currently displayed spotlight guide overlay safely.
  static void dismissActive() {
    final entry = _activeEntry;
    _activeEntry = null;
    _activeTargetKey = null;
    if (entry == null) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (entry.mounted) entry.remove();
      });
    } else if (entry.mounted) {
      entry.remove();
    }
  }

  /// Dismisses the active spotlight guide only if it targets [targetKey].
  static void dismissForTarget(GlobalKey targetKey) {
    if (_activeTargetKey == targetKey) {
      dismissActive();
    }
  }

  /// Measures [targetKey]'s visible on-screen bounds in global coordinates.
  /// Returns `null` if the widget is unmounted, hidden/offstage, inactive in an
  /// [IndexedStack]/[TickerMode], zero-sized, or off-screen.
  static Rect? measureTargetRect(
    GlobalKey targetKey, {
    BuildContext? hostContext,
  }) {
    final ctx = targetKey.currentContext;
    if (ctx == null || !ctx.mounted) return null;
    if (!TickerMode.valuesOf(ctx).enabled) return null;

    bool hasOffstageAncestor = false;
    ctx.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is Offstage && widget.offstage) {
        hasOffstageAncestor = true;
        return false;
      }
      return true;
    });
    if (hasOffstageAncestor) return null;

    final renderObj = ctx.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.attached || !renderObj.hasSize) {
      return null;
    }
    if (!_isVisibleInAncestors(renderObj)) return null;

    final size = renderObj.size;
    if (size.width <= 0 || size.height <= 0) return null;

    final Offset topLeft;
    try {
      topLeft = renderObj.localToGlobal(Offset.zero);
    } catch (_) {
      return null;
    }
    if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) return null;

    final rect = topLeft & size;
    final mq =
        MediaQuery.maybeOf(hostContext ?? ctx) ?? MediaQuery.maybeOf(ctx);
    if (mq != null && mq.size.width > 0 && mq.size.height > 0) {
      final visibleScreen = Rect.fromLTRB(
        0,
        mq.padding.top,
        mq.size.width,
        mq.size.height - mq.padding.bottom,
      );
      final screenOverlap = rect.intersect(visibleScreen);
      if (screenOverlap.isEmpty ||
          screenOverlap.width < math.min(8.0, size.width) ||
          screenOverlap.height < math.min(8.0, size.height)) {
        return null;
      }
    }

    // Also verify the target is actually visible within any enclosing Scrollable.
    final scrollable = Scrollable.maybeOf(ctx);
    if (scrollable != null) {
      final viewportObj = scrollable.context.findRenderObject();
      if (viewportObj is RenderBox &&
          viewportObj.attached &&
          viewportObj.hasSize) {
        final viewportRect =
            viewportObj.localToGlobal(Offset.zero) & viewportObj.size;
        final overlap = rect.intersect(viewportRect);
        if (overlap.isEmpty ||
            overlap.width < math.min(8.0, size.width) ||
            overlap.height < math.min(8.0, size.height)) {
          return null;
        }
      }
    }

    return rect;
  }

  static bool _isVisibleInAncestors(RenderObject? renderObject) {
    RenderObject? current = renderObject;
    while (current != null) {
      if (current is RenderOffstage && current.offstage) {
        return false;
      }
      final parent = current.parent;
      if (parent is RenderIndexedStack) {
        final activeIndex = parent.index;
        if (activeIndex == null) return false;
        int childIndex = 0;
        RenderBox? child = parent.firstChild;
        while (child != null && child != current) {
          child = parent.childAfter(child);
          childIndex++;
        }
        if (child != current || childIndex != activeIndex) {
          return false;
        }
      }
      current = parent;
    }
    return true;
  }

  /// Inserts a one-shot spotlight guide overlay around [targetKey].
  /// Returns `null` without inserting if [context] is not visible/current or
  /// [targetKey] is unmounted or off-screen.
  static OverlayEntry? show({
    required BuildContext context,
    required GlobalKey targetKey,
    required String title,
    required List<String> bullets,
    String primaryActionLabel = 'Lihat Menu',
    String secondaryActionLabel = 'Mengerti',
    VoidCallback? onPrimaryAction,
    VoidCallback? onDismiss,
    EdgeInsets spotlightPadding = const EdgeInsets.all(6),
    double spotlightRadius = AppRadius.control,
  }) {
    if (!context.mounted) return null;
    if (!TickerMode.valuesOf(context).enabled) return null;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return null;

    final targetRect = measureTargetRect(targetKey, hostContext: context);
    if (targetRect == null) return null;

    final overlayState =
        Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.maybeOf(context);
    if (overlayState == null) return null;

    dismissActive();

    late final OverlayEntry entry;
    bool handled = false;

    void closeAndNotify({required bool invokePrimary}) {
      if (handled) return;
      handled = true;
      if (_activeEntry == entry) {
        _activeEntry = null;
        _activeTargetKey = null;
      }
      if (entry.mounted) {
        entry.remove();
      }
      onDismiss?.call();
      if (invokePrimary) {
        onPrimaryAction?.call();
      }
    }

    entry = OverlayEntry(
      builder: (_) => _SpotlightGuideOverlayView(
        targetKey: targetKey,
        initialTargetRect: targetRect,
        title: title,
        bullets: bullets,
        primaryActionLabel: primaryActionLabel,
        secondaryActionLabel: secondaryActionLabel,
        spotlightPadding: spotlightPadding,
        spotlightRadius: spotlightRadius,
        onDismiss: () => closeAndNotify(invokePrimary: false),
        onPrimaryAction: () => closeAndNotify(invokePrimary: true),
      ),
    );

    _activeEntry = entry;
    _activeTargetKey = targetKey;
    overlayState.insert(entry);
    return entry;
  }
}

class _SpotlightGuideOverlayView extends StatelessWidget {
  final GlobalKey targetKey;
  final Rect initialTargetRect;
  final String title;
  final List<String> bullets;
  final String primaryActionLabel;
  final String secondaryActionLabel;
  final EdgeInsets spotlightPadding;
  final double spotlightRadius;
  final VoidCallback onDismiss;
  final VoidCallback onPrimaryAction;

  const _SpotlightGuideOverlayView({
    required this.targetKey,
    required this.initialTargetRect,
    required this.title,
    required this.bullets,
    required this.primaryActionLabel,
    required this.secondaryActionLabel,
    required this.spotlightPadding,
    required this.spotlightRadius,
    required this.onDismiss,
    required this.onPrimaryAction,
  });

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final screenSize = mediaQuery.size;
    final safePadding = mediaQuery.padding;

    final liveRect =
        SpotlightGuideOverlay.measureTargetRect(
          targetKey,
          hostContext: context,
        ) ??
        initialTargetRect;

    final spotlightRect = Rect.fromLTRB(
      (liveRect.left - spotlightPadding.left).clamp(4.0, screenSize.width - 8.0),
      (liveRect.top - spotlightPadding.top)
          .clamp(safePadding.top + 4.0, screenSize.height - safePadding.bottom - 8.0),
      (liveRect.right + spotlightPadding.right)
          .clamp(8.0, screenSize.width - 4.0),
      (liveRect.bottom + spotlightPadding.bottom)
          .clamp(safePadding.top + 8.0, screenSize.height - safePadding.bottom - 4.0),
    );

    const double edgeMargin = 16.0;
    const double tooltipGap = 12.0;
    final double cardWidth = math.min(
      320.0,
      math.max(200.0, screenSize.width - edgeMargin * 2),
    );
    final double maxLeft = math.max(
      edgeMargin,
      screenSize.width - edgeMargin - cardWidth,
    );
    final double cardLeft =
        (spotlightRect.center.dx - cardWidth / 2).clamp(edgeMargin, maxLeft);

    final double safeTop = safePadding.top + edgeMargin;
    final double safeBottom = screenSize.height - safePadding.bottom - edgeMargin;
    final double spaceBelow = safeBottom - (spotlightRect.bottom + tooltipGap);
    final double spaceAbove = (spotlightRect.top - tooltipGap) - safeTop;
    final bool placeBelow = spaceBelow >= 220.0 || spaceBelow >= spaceAbove;

    final double? cardTop = placeBelow
        ? (spotlightRect.bottom + tooltipGap).clamp(safeTop, safeBottom)
        : null;
    final double? cardBottom = placeBelow
        ? null
        : (screenSize.height - (spotlightRect.top - tooltipGap))
            .clamp(safePadding.bottom + edgeMargin, screenSize.height - safeTop);
    final double maxCardHeight = math.max(
      80.0,
      placeBelow ? (safeBottom - cardTop!) : (screenSize.height - cardBottom! - safeTop),
    );

    return Material(
      key: const Key('spotlight_guide_overlay'),
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // Translucent dimmed backdrop with crisp spotlight cutout; tapping dismisses.
          Positioned.fill(
            child: GestureDetector(
              key: const Key('spotlight_guide_backdrop'),
              behavior: HitTestBehavior.opaque,
              onTap: onDismiss,
              child: CustomPaint(
                key: const Key('spotlight_guide_scrim_paint'),
                painter: _SpotlightGuideScrimPainter(
                  spotlightRect: spotlightRect,
                  borderRadius: spotlightRadius,
                  scrimColor: AppColors.inkPrimary.withValues(alpha: 0.56),
                ),
              ),
            ),
          ),

          // Dynamically positioned Airy Minimalist tooltip card (above or below target).
          Positioned(
            left: cardLeft,
            top: cardTop,
            bottom: cardBottom,
            width: cardWidth,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: cardWidth,
                maxHeight: maxCardHeight,
              ),
              child: SingleChildScrollView(
                child: Container(
                  key: const Key('spotlight_guide_card'),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    border: Border.all(
                      color: AppColors.hairlineBorder,
                      width: 1,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: AppColors.accentSoft,
                              borderRadius: BorderRadius.circular(AppRadius.badge),
                              border: Border.all(
                                color: AppColors.accentBorder,
                                width: 1,
                              ),
                            ),
                            child: const Icon(
                              Icons.more_vert_rounded,
                              size: 16,
                              color: AppColors.accent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              title,
                              key: const Key('spotlight_guide_title'),
                              style: AppTextStyles.pageHeader.copyWith(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (bullets.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        for (var i = 0; i < bullets.length; i++) ...[
                          if (i > 0) const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: SizedBox(
                                  width: 5,
                                  height: 5,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: AppColors.accent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  bullets[i],
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w400,
                                    color: AppColors.inkSecondary,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          TextButton(
                            key: const Key('spotlight_guide_dismiss_button'),
                            onPressed: onDismiss,
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.inkMuted,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              minimumSize: const Size(0, 40),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.control,
                                ),
                              ),
                            ),
                            child: Text(
                              secondaryActionLabel,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              key: const Key('spotlight_guide_primary_button'),
                              onPressed: onPrimaryAction,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: AppColors.canvas,
                                elevation: 0,
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.control,
                                  ),
                                ),
                              ),
                              child: Text(
                                primaryActionLabel,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotlightGuideScrimPainter extends CustomPainter {
  final Rect spotlightRect;
  final double borderRadius;
  final Color scrimColor;

  const _SpotlightGuideScrimPainter({
    required this.spotlightRect,
    required this.borderRadius,
    required this.scrimColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fullScreenPath = Path()..addRect(Offset.zero & size);
    final spotlightRRect = RRect.fromRectAndRadius(
      spotlightRect,
      Radius.circular(borderRadius),
    );
    final cutoutPath = Path()..addRRect(spotlightRRect);

    final dimmedPath = Path.combine(
      PathOperation.difference,
      fullScreenPath,
      cutoutPath,
    );

    canvas.drawPath(
      dimmedPath,
      Paint()
        ..color = scrimColor
        ..style = PaintingStyle.fill,
    );

    // Subtle Cobalt Blue spotlight ring highlighting the cutout target.
    canvas.drawRRect(
      spotlightRRect,
      Paint()
        ..color = AppColors.accent.withValues(alpha: 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
    );

    canvas.drawRRect(
      spotlightRRect,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.75,
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightGuideScrimPainter oldDelegate) {
    return oldDelegate.spotlightRect != spotlightRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.scrimColor != scrimColor;
  }
}
