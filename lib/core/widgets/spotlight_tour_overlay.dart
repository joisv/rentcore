import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_colors.dart';
import '../theme/app_theme.dart';

/// Describes a single target and tooltip card in the interactive spotlight tour.
class SpotlightTourStep {
  final GlobalKey? targetKey;
  final List<GlobalKey> candidateKeys;
  final Key? fallbackKey;
  final String title;
  final String description;
  final EdgeInsets spotlightPadding;
  final double borderRadius;
  final bool allowFallbackWithoutGlobalKey;

  const SpotlightTourStep({
    this.targetKey,
    this.candidateKeys = const [],
    this.fallbackKey,
    required this.title,
    required this.description,
    this.spotlightPadding = const EdgeInsets.all(6),
    this.borderRadius = 16.0,
    this.allowFallbackWithoutGlobalKey = false,
  });

  /// Returns the first [GlobalKey] (from [targetKey] or [candidateKeys]) that passes
  /// strict mounted, TickerMode, Offstage, RenderBox, and viewport bounds validation.
  GlobalKey? get resolvedTargetKey => resolveValidKey();

  GlobalKey? resolveValidKey({Size? screenSize}) {
    if (isKeyValidAndVisible(targetKey, screenSize: screenSize)) {
      return targetKey;
    }
    for (final key in candidateKeys) {
      if (isKeyValidAndVisible(key, screenSize: screenSize)) {
        return key;
      }
    }
    return null;
  }

  /// Checks whether [renderObject] is hidden by any ancestor [RenderOffstage]
  /// or an inactive branch of any ancestor [RenderIndexedStack].
  static bool isRenderObjectVisibleInAncestors(RenderObject? renderObject) {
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

  /// Measures [key]'s attached, visible global [Rect], returning `null` if the
  /// widget is unmounted, hidden/offstage, inactive in an [IndexedStack]/[TickerMode],
  /// zero-sized, or has non-finite bounds.
  static Rect? measureAttachedTargetRect(GlobalKey? key) {
    final ctx = key?.currentContext;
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
    if (!isRenderObjectVisibleInAncestors(renderObj)) {
      return null;
    }

    final size = renderObj.size;
    if (size.width <= 0 || size.height <= 0) {
      return null;
    }

    final Offset topLeft;
    try {
      topLeft = renderObj.localToGlobal(Offset.zero);
    } catch (_) {
      return null;
    }
    if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) {
      return null;
    }

    return topLeft & size;
  }

  /// Strict validation for a step's [GlobalKey], allowing targets further down
  /// inside a scrollable viewport that can be reached by auto-scrolling.
  static bool isKeyValidAndVisible(GlobalKey? key, {Size? screenSize}) {
    final globalRect = measureAttachedTargetRect(key);
    if (globalRect == null) return false;
    final ctx = key!.currentContext!;
    final effectiveScreenSize = screenSize ?? MediaQuery.maybeSizeOf(ctx);
    if (effectiveScreenSize != null &&
        effectiveScreenSize.width > 0 &&
        effectiveScreenSize.height > 0) {
      double maxReachableBottom = effectiveScreenSize.height;
      final scrollableState = Scrollable.maybeOf(ctx);
      if (scrollableState != null &&
          scrollableState.position.hasContentDimensions) {
        final maxExtent = scrollableState.position.maxScrollExtent;
        if (maxExtent.isFinite && maxExtent > 0) {
          maxReachableBottom += maxExtent;
        }
      }
      final validBounds = Rect.fromLTWH(
        0,
        0,
        effectiveScreenSize.width,
        maxReachableBottom,
      );
      final intersection = globalRect.intersect(validBounds);
      if (intersection.isEmpty ||
          intersection.width <= 0 ||
          intersection.height <= 0) {
        return false;
      }
    }

    return true;
  }

  /// Checks whether this step has a valid mounted & visible target widget.
  bool get hasMountedTarget =>
      resolvedTargetKey != null || allowFallbackWithoutGlobalKey;
}

/// RouteObserver that automatically dismisses any active spotlight tour
/// when a new route, dialog, or modal bottom sheet is pushed or popped.
class SpotlightTourRouteObserver extends RouteObserver<ModalRoute<dynamic>> {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute != null) {
      ScreenTourManager.dismissActiveTour();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    ScreenTourManager.dismissActiveTour();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    ScreenTourManager.dismissActiveTour();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    ScreenTourManager.dismissActiveTour();
  }
}

/// Zero-dependency controller managing a multi-step driver.js-style spotlight tour overlay.
class SpotlightTourController extends ChangeNotifier {
  List<SpotlightTourStep> _steps = const [];
  int _currentIndex = 0;
  bool _isActive = false;
  OverlayEntry? _overlayEntry;
  BuildContext? _hostContext;
  VoidCallback? _onComplete;
  VoidCallback? _onSkip;

  List<SpotlightTourStep> get steps => _steps;
  int get currentIndex => _currentIndex;
  int get totalSteps => _steps.length;
  bool get isActive => _isActive;
  BuildContext? get hostContext => _hostContext;

  SpotlightTourStep? get currentStep {
    if (!_isActive || _currentIndex < 0 || _currentIndex >= _steps.length) {
      return null;
    }
    return _steps[_currentIndex];
  }

  bool start(
    BuildContext context, {
    required List<SpotlightTourStep> steps,
    bool filterUnmountedTargets = false,
    VoidCallback? onComplete,
    VoidCallback? onSkip,
  }) {
    if (!ScreenTourManager.isContextVisible(context)) {
      return false;
    }

    final effectiveSteps = filterUnmountedTargets
        ? ScreenTourManager.filterMountedSteps(steps, hostContext: context)
        : steps;
    if (effectiveSteps.isEmpty) return false;

    dismiss();

    // Final top-most route & visibility verification right before Overlay.insert
    if (!ScreenTourManager.isContextVisible(context)) {
      return false;
    }
    final modalRoute = ModalRoute.of(context);
    if (modalRoute != null && !modalRoute.isCurrent) {
      return false;
    }

    final overlayState =
        Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.maybeOf(context);
    if (overlayState == null) return false;

    _steps = List<SpotlightTourStep>.unmodifiable(effectiveSteps);
    _currentIndex = 0;
    _isActive = true;
    _hostContext = context;
    _onComplete = onComplete;
    _onSkip = onSkip;

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) => SpotlightTourOverlay(
        controller: this,
        hostContext: context,
      ),
    );

    overlayState.insert(_overlayEntry!);
    notifyListeners();
    return true;
  }

  void next() {
    if (!_isActive) return;
    final host = _hostContext;
    if (host != null && !ScreenTourManager.isContextVisible(host)) {
      dismiss();
      return;
    }
    final screenSize = host != null ? MediaQuery.maybeSizeOf(host) : null;
    int nextIdx = _currentIndex + 1;
    while (nextIdx < _steps.length) {
      final candidate = _steps[nextIdx];
      if (candidate.resolveValidKey(screenSize: screenSize) != null ||
          candidate.allowFallbackWithoutGlobalKey) {
        break;
      }
      nextIdx++;
    }
    if (nextIdx < _steps.length) {
      _currentIndex = nextIdx;
      _overlayEntry?.markNeedsBuild();
      notifyListeners();
    } else {
      complete();
    }
  }

  void skip() {
    if (!_isActive) return;
    final callback = _onSkip ?? _onComplete;
    dismiss();
    callback?.call();
  }

  void complete() {
    if (!_isActive) return;
    final callback = _onComplete;
    dismiss();
    callback?.call();
  }

  void dismiss() {
    if (!_isActive && _overlayEntry == null) return;
    _isActive = false;
    _hostContext = null;
    final entry = _overlayEntry;
    _overlayEntry = null;
    if (entry != null) {
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (entry.mounted) {
            entry.remove();
          }
        });
      } else if (entry.mounted) {
        entry.remove();
      }
    }
    notifyListeners();
  }
}

/// Manages per-screen 3-step spotlight tours, persistence flags, safe target filtering,
/// generation locking, tab/route visibility guards, and global tour reset.
class ScreenTourManager {
  ScreenTourManager._();

  static const String homeKey = 'tour_seen_home';
  static const String inventoryKey = 'tour_seen_inventory';
  static const String bookingsKey = 'tour_seen_bookings';
  static const String cashierKey = 'tour_seen_cashier';
  static const String legacyHomeKey = 'has_completed_home_spotlight_tour';

  static const List<String> allScreenKeys = [
    homeKey,
    inventoryKey,
    bookingsKey,
    cashierKey,
  ];

  static final SpotlightTourController controller = SpotlightTourController();
  static final SpotlightTourRouteObserver routeObserver =
      SpotlightTourRouteObserver();

  static int _tourGenerationId = 0;
  static int? _activeTabIndex;
  static String? _activeScreenKey;
  static bool _visibilityNotifyQueued = false;
  static final Set<VoidCallback> _visibilityListeners = <VoidCallback>{};

  static void _notifyVisibilityListeners() {
    if (_visibilityListeners.isEmpty || _visibilityNotifyQueued) return;
    _visibilityNotifyQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityNotifyQueued = false;
      if (_visibilityListeners.isEmpty) return;
      final snapshot = List<VoidCallback>.from(_visibilityListeners);
      for (final listener in snapshot) {
        listener();
      }
    });
  }

  /// Registers an event-driven visibility observer for screens inside an [IndexedStack].
  static void addVisibilityListener(VoidCallback listener) {
    _visibilityListeners.add(listener);
  }

  /// Unregisters a previously added visibility observer on widget dispose.
  static void removeVisibilityListener(VoidCallback listener) {
    _visibilityListeners.remove(listener);
  }

  /// Current generation ID incremented on every tour start, dismiss, tab change, or route transition.
  static int get tourGenerationId => _tourGenerationId;

  /// Increments and returns the new generation ID, invalidating any stale delayed callbacks.
  static int nextGeneration() => ++_tourGenerationId;

  /// Active bottom-navigation shell tab index (when inside [MainShellScreen]), or null when standalone.
  static int? get activeTabIndex => _activeTabIndex;

  /// Screen key of the currently displayed tour, if any.
  static String? get activeScreenKey =>
      controller.isActive ? _activeScreenKey : null;

  /// Updates the active bottom-navigation tab index and immediately dismisses any active
  /// or pending tour from the previous tab.
  static void setActiveTabIndex(int? tabIndex) {
    if (_activeTabIndex != tabIndex) {
      _activeTabIndex = tabIndex;
      dismissActiveTour();
    }
  }

  /// Optional hook for auxiliary one-shot overlays (e.g. SpotlightGuideOverlay)
  /// to dismiss cleanly without creating a circular import.
  static VoidCallback? onDismissAuxiliaryOverlay;

  /// Immediately dismisses any active spotlight overlay and increments [_tourGenerationId]
  /// so pending timers from previous screens/tabs cannot fire.
  static void dismissActiveTour() {
    ++_tourGenerationId;
    _activeScreenKey = null;
    controller.dismiss();
    onDismissAuxiliaryOverlay?.call();
    _notifyVisibilityListeners();
  }

  /// Checks whether [screenKey] matches the active bottom navigation tab when inside [MainShellScreen].
  static bool isScreenTabActive(String screenKey) {
    final tabIdx = _activeTabIndex;
    if (tabIdx == null) return true;
    final normalized = normalizeKey(screenKey);
    switch (normalized) {
      case homeKey:
        return tabIdx == 0;
      case cashierKey:
        return tabIdx == 1;
      case inventoryKey:
        return tabIdx == 2;
      default:
        return true;
    }
  }

  /// Normalizes short screen identifiers (e.g. 'home' -> 'tour_seen_home').
  static String normalizeKey(String screenKey) {
    final trimmed = screenKey.trim();
    switch (trimmed) {
      case 'home':
      case homeKey:
      case legacyHomeKey:
        return homeKey;
      case 'inventory':
      case inventoryKey:
        return inventoryKey;
      case 'bookings':
      case bookingsKey:
        return bookingsKey;
      case 'cashier':
      case cashierKey:
        return cashierKey;
      default:
        return trimmed.startsWith('tour_seen_')
            ? trimmed
            : 'tour_seen_$trimmed';
    }
  }

  /// Checks whether the spotlight tour for [screenKey] has already been seen.
  static Future<bool> hasSeenTour(String screenKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = normalizeKey(screenKey);
      if (key == homeKey) {
        return (prefs.getBool(homeKey) ?? false) ||
            (prefs.getBool(legacyHomeKey) ?? false);
      }
      return prefs.getBool(key) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Marks the spotlight tour for [screenKey] as seen in [SharedPreferences].
  static Future<void> markTourSeen(String screenKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = normalizeKey(screenKey);
      await prefs.setBool(key, true);
      if (key == homeKey) {
        await prefs.setBool(legacyHomeKey, true);
      }
    } catch (_) {}
  }

  /// Resets the completion flag for a single [screenKey].
  static Future<void> resetTour(String screenKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = normalizeKey(screenKey);
      await prefs.setBool(key, false);
      if (key == homeKey) {
        await prefs.setBool(legacyHomeKey, false);
      }
    } catch (_) {}
  }

  /// Clears all per-screen tour completion flags in [SharedPreferences].
  static Future<void> resetAllTours() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in allScreenKeys) {
        await prefs.setBool(key, false);
      }
      await prefs.setBool(legacyHomeKey, false);
    } catch (_) {}
  }

  /// Filters out any [SpotlightTourStep] whose target [GlobalKey] fails mounted,
  /// TickerMode, Offstage, RenderBox, or viewport bounds validation.
  static List<SpotlightTourStep> filterMountedSteps(
    List<SpotlightTourStep> steps, {
    BuildContext? hostContext,
  }) {
    if (hostContext != null && !isContextVisible(hostContext)) {
      return const [];
    }
    final screenSize =
        hostContext != null ? MediaQuery.maybeSizeOf(hostContext) : null;
    final mounted = <SpotlightTourStep>[];
    for (final step in steps) {
      final resolvedKey = step.resolveValidKey(screenSize: screenSize);
      if (resolvedKey != null) {
        mounted.add(
          SpotlightTourStep(
            targetKey: resolvedKey,
            candidateKeys: step.candidateKeys,
            fallbackKey: step.fallbackKey,
            title: step.title,
            description: step.description,
            spotlightPadding: step.spotlightPadding,
            borderRadius: step.borderRadius,
            allowFallbackWithoutGlobalKey: step.allowFallbackWithoutGlobalKey,
          ),
        );
      } else if (step.allowFallbackWithoutGlobalKey) {
        if (hostContext == null || isContextVisible(hostContext)) {
          mounted.add(step);
        }
      }
    }
    return mounted;
  }

  /// Checks whether [context] is currently visible on screen:
  /// 1. `context.mounted`
  /// 2. `TickerMode.of(context) == true`
  /// 3. No ancestor `Offstage` widget has `offstage == true` and not in an inactive `IndexedStack` branch
  /// 4. `ModalRoute.of(context)?.isCurrent == true` (when a ModalRoute exists)
  /// 5. Active shell tab matches [screenKey] (when inside [MainShellScreen])
  static bool isContextVisible(BuildContext context, {String? screenKey}) {
    if (!context.mounted) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;

    bool hasOffstageAncestor = false;
    context.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is Offstage && widget.offstage) {
        hasOffstageAncestor = true;
        return false;
      }
      return true;
    });
    if (hasOffstageAncestor) return false;

    final renderObj = context.findRenderObject();
    if (renderObj != null &&
        !SpotlightTourStep.isRenderObjectVisibleInAncestors(renderObj)) {
      return false;
    }

    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    if (screenKey != null && !isScreenTabActive(screenKey)) {
      return false;
    }

    return true;
  }

  /// Launches a screen's spotlight tour immediately after verifying visibility,
  /// top-most route, and valid mounted target rects.
  /// If any guard fails, aborts without marking [screenKey] as seen.
  static bool startTour(
    BuildContext context, {
    required String screenKey,
    required List<SpotlightTourStep> steps,
    SpotlightTourController? tourController,
    bool markSeenOnStart = true,
    bool force = false,
    VoidCallback? onFinished,
  }) {
    if (!isContextVisible(
      context,
      screenKey: force ? null : screenKey,
    )) {
      return false;
    }

    final mountedSteps = filterMountedSteps(steps, hostContext: context);
    if (mountedSteps.isEmpty) return false;

    final activeController = tourController ?? controller;
    ++_tourGenerationId;

    final started = activeController.start(
      context,
      steps: mountedSteps,
      onComplete: () {
        _activeScreenKey = null;
        markTourSeen(screenKey);
        onFinished?.call();
      },
      onSkip: () {
        _activeScreenKey = null;
        markTourSeen(screenKey);
        onFinished?.call();
      },
    );

    if (!started) {
      return false;
    }

    _activeScreenKey = normalizeKey(screenKey);
    if (markSeenOnStart) {
      markTourSeen(screenKey);
    }
    return true;
  }

  /// Checks if [screenKey] has been seen; if not (or if [force] is true), launches the tour.
  /// Verifies generation ID and visibility before and after async checks so stale callbacks no-op.
  static Future<bool> maybeStartTour(
    BuildContext context, {
    required String screenKey,
    required List<SpotlightTourStep> steps,
    SpotlightTourController? tourController,
    bool force = false,
    int? expectedGenerationId,
    VoidCallback? onFinished,
  }) async {
    if (!isContextVisible(
      context,
      screenKey: force ? null : screenKey,
    )) {
      return false;
    }

    final int capturedGen = expectedGenerationId ?? _tourGenerationId;
    if (capturedGen != _tourGenerationId) {
      return false;
    }

    if (!force) {
      final seen = await hasSeenTour(screenKey);
      if (!context.mounted) {
        return false;
      }
      if (capturedGen != _tourGenerationId) {
        return false;
      }
      if (seen || !isContextVisible(context, screenKey: screenKey)) {
        return false;
      }
    }

    if (!context.mounted) return false;
    final activeController = tourController ?? controller;
    if (!force && activeController.isActive) return false;

    return startTour(
      context,
      screenKey: screenKey,
      steps: steps,
      tourController: activeController,
      markSeenOnStart: true,
      force: force,
      onFinished: onFinished,
    );
  }

  /// Builds the subtle Airy Minimalist `?` (`Icons.help_outline_rounded`, 20dp, `#64748B`)
  /// AppBar replay trigger icon button.
  static Widget buildHelpActionButton({
    Key? key,
    required VoidCallback onPressed,
    String tooltip = 'Panduan Layar',
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      padding: EdgeInsets.zero,
      splashRadius: 18,
      icon: const Icon(
        Icons.help_outline_rounded,
        size: 20,
        color: AppColors.inkMuted,
      ),
    );
  }
}

/// Coordinates the 3-step first-install spotlight coach-mark tour on `HomeScreen`.
class HomeSpotlightTour {
  HomeSpotlightTour._();

  static const String prefKeyCompleted = 'has_completed_home_spotlight_tour';

  static final GlobalKey centerAddButtonKey =
      GlobalKey(debugLabel: 'home_spotlight_center_add_button');
  static final GlobalKey inventoryTabKey =
      GlobalKey(debugLabel: 'home_spotlight_inventory_tab');
  static final GlobalKey todaySummaryKey =
      GlobalKey(debugLabel: 'home_spotlight_today_summary');

  static SpotlightTourController get controller => ScreenTourManager.controller;

  /// Tracks optional tab navigation callback so Settings can switch back to Home tab on replay.
  static ValueChanged<int>? onSwitchToHomeTab;

  static List<SpotlightTourStep> buildDefaultSteps({
    GlobalKey? centerAddKey,
    GlobalKey? inventoryKey,
    GlobalKey? summaryKey,
  }) {
    return [
      SpotlightTourStep(
        targetKey: centerAddKey ?? centerAddButtonKey,
        fallbackKey: const Key('nav_center_add_button'),
        title: 'Catat Transaksi Cepat',
        description:
            'Buat transaksi sewa langsung atau catat booking pelanggan baru dalam hitungan detik.',
        spotlightPadding: const EdgeInsets.all(6),
        borderRadius: 16,
        allowFallbackWithoutGlobalKey: true,
      ),
      SpotlightTourStep(
        targetKey: inventoryKey ?? inventoryTabKey,
        fallbackKey: const Key('nav_inventory_tab'),
        title: 'Kelola Barang & Harga Sewa',
        description:
            'Tambah jenis barang, atur tarif durasi, atau impor daftar stok dari WhatsApp & Excel.',
        spotlightPadding: const EdgeInsets.all(6),
        borderRadius: 16,
        allowFallbackWithoutGlobalKey: true,
      ),
      SpotlightTourStep(
        targetKey: summaryKey ?? todaySummaryKey,
        fallbackKey: const Key('home_kpi_matrix_container'),
        title: 'Pantau Operasional Harian',
        description:
            'Lihat pendapatan hari ini, unit yang sedang disewa, dan jadwal jatuh tempo secara real-time.',
        spotlightPadding: const EdgeInsets.all(6),
        borderRadius: 16,
        allowFallbackWithoutGlobalKey: true,
      ),
    ];
  }

  static Future<bool> hasCompleted() =>
      ScreenTourManager.hasSeenTour(ScreenTourManager.homeKey);

  static Future<void> markCompleted() =>
      ScreenTourManager.markTourSeen(ScreenTourManager.homeKey);

  static Future<void> resetCompletion() =>
      ScreenTourManager.resetTour(ScreenTourManager.homeKey);

  static void show(
    BuildContext context, {
    SpotlightTourController? tourController,
    List<SpotlightTourStep>? steps,
    bool markCompletedOnFinish = true,
    VoidCallback? onFinished,
  }) {
    if (!ScreenTourManager.isContextVisible(context)) {
      return;
    }
    final activeController = tourController ?? controller;
    final rawSteps = steps ?? buildDefaultSteps();
    final mountedSteps = ScreenTourManager.filterMountedSteps(
      rawSteps,
      hostContext: context,
    );
    if (mountedSteps.isEmpty) return;

    ScreenTourManager.nextGeneration();
    final started = activeController.start(
      context,
      steps: mountedSteps,
      onComplete: () {
        if (markCompletedOnFinish) {
          markCompleted();
        }
        onFinished?.call();
      },
      onSkip: () {
        if (markCompletedOnFinish) {
          markCompleted();
        }
        onFinished?.call();
      },
    );
    if (started && markCompletedOnFinish) {
      markCompleted();
    }
  }
}

/// Animated overlay widget rendering the dark scrim with a morphed rounded-rect spotlight cutout
/// and an Airy Minimalist coach-mark tooltip card.
class SpotlightTourOverlay extends StatefulWidget {
  final SpotlightTourController controller;
  final BuildContext hostContext;

  const SpotlightTourOverlay({
    super.key,
    required this.controller,
    required this.hostContext,
  });

  @override
  State<SpotlightTourOverlay> createState() => _SpotlightTourOverlayState();
}

class _SpotlightTourOverlayState extends State<SpotlightTourOverlay>
    with RouteAware, WidgetsBindingObserver {
  static final Color _kScrimColor = AppColors.inkPrimary.withValues(alpha: 0.6);

  final GlobalKey _overlayKey = GlobalKey();
  Rect? _previousTargetRect;
  Animation<double>? _hostSecondaryAnimation;
  ModalRoute<dynamic>? _subscribedRoute;
  bool _isAutoScrolling = false;
  int _syncGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
    _attachHostRouteListener();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_syncTargetIntoView());
    });
  }

  void _attachHostRouteListener() {
    _hostSecondaryAnimation?.removeListener(_onHostRouteAnimationChanged);
    _hostSecondaryAnimation = null;
    if (_subscribedRoute != null) {
      ScreenTourManager.routeObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    if (widget.hostContext.mounted) {
      final hostRoute = ModalRoute.of(widget.hostContext);
      if (hostRoute != null) {
        _subscribedRoute = hostRoute;
        ScreenTourManager.routeObserver.subscribe(this, hostRoute);
        _hostSecondaryAnimation = hostRoute.secondaryAnimation;
        _hostSecondaryAnimation?.addListener(_onHostRouteAnimationChanged);
      }
    }
  }

  void _onHostRouteAnimationChanged() {
    if (!mounted) return;
    if (!widget.hostContext.mounted) {
      ScreenTourManager.dismissActiveTour();
      return;
    }
    final hostRoute = ModalRoute.of(widget.hostContext);
    final secAnim = _hostSecondaryAnimation;
    if ((hostRoute != null && !hostRoute.isCurrent) ||
        (secAnim != null &&
            (secAnim.value > 0.0 ||
                secAnim.status != AnimationStatus.dismissed))) {
      ScreenTourManager.dismissActiveTour();
      return;
    }
    setState(() {});
  }

  @override
  void didPushNext() {
    // Another route / modal was pushed on top of the host route -> immediately remove overlay
    ScreenTourManager.dismissActiveTour();
  }

  @override
  void didPop() {
    // The host route itself is popping -> immediately remove overlay
    ScreenTourManager.dismissActiveTour();
  }

  @override
  void didUpdateWidget(covariant SpotlightTourOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (oldWidget.hostContext != widget.hostContext) {
      _attachHostRouteListener();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_syncTargetIntoView());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_subscribedRoute != null) {
      ScreenTourManager.routeObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _hostSecondaryAnimation?.removeListener(_onHostRouteAnimationChanged);
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!mounted || !widget.controller.isActive) return;
    setState(() => _previousTargetRect = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_syncTargetIntoView());
    });
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {});
        unawaited(_syncTargetIntoView());
      });
      return;
    }
    setState(() {});
    unawaited(_syncTargetIntoView());
  }

  Offset _overlayOrigin() {
    final box = _overlayKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      return box.localToGlobal(Offset.zero);
    }
    return Offset.zero;
  }

  Rect? _globalRectOf(BuildContext ctx) {
    final box = ctx.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _endAutoScroll() {
    if (!mounted || !_isAutoScrolling) return;
    setState(() => _isAutoScrolling = false);
  }

  /// Scrolls a step target that sits (partly) outside its [Scrollable] viewport
  /// into view, then remeasures. The cutout/tooltip is faded while scrolling so
  /// no stale off-screen highlight flashes.
  Future<void> _syncTargetIntoView() async {
    final int generation = ++_syncGeneration;
    final step = widget.controller.currentStep;
    if (step == null || !widget.controller.isActive) {
      _endAutoScroll();
      return;
    }

    final targetContext = step.resolveValidKey()?.currentContext;
    if (targetContext == null || !targetContext.mounted) {
      _endAutoScroll();
      return;
    }
    final scrollable = Scrollable.maybeOf(targetContext);
    if (scrollable == null) {
      _endAutoScroll();
      return;
    }

    final viewportRect = _globalRectOf(scrollable.context);
    final targetRect = _globalRectOf(targetContext);
    if (viewportRect == null || targetRect == null) {
      _endAutoScroll();
      return;
    }

    final visibleViewport = viewportRect.deflate(1);
    if (visibleViewport.contains(targetRect.topLeft) &&
        visibleViewport.contains(targetRect.bottomRight)) {
      _endAutoScroll();
      return;
    }

    setState(() => _isAutoScrolling = true);
    await Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOut,
      alignment: 0.35,
    );
    if (!mounted || !targetContext.mounted || generation != _syncGeneration) {
      if (generation == _syncGeneration) _endAutoScroll();
      return;
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !targetContext.mounted || generation != _syncGeneration) {
      if (generation == _syncGeneration) _endAutoScroll();
      return;
    }
    setState(() {
      _isAutoScrolling = false;
      _previousTargetRect = null;
    });
  }

  RenderBox? _findRenderBoxByKey(BuildContext rootContext, Key targetKey) {
    RenderBox? found;

    void visitor(Element element) {
      if (found != null) return;
      if (element.widget.key == targetKey) {
        final renderObj = element.renderObject;
        if (renderObj is RenderBox && renderObj.hasSize && renderObj.attached) {
          found = renderObj;
          return;
        }
      }
      element.visitChildren(visitor);
    }

    try {
      rootContext.visitChildElements(visitor);
    } catch (_) {}
    return found;
  }

  /// Safe drawable area for the highlight. Inside a [Scrollable] its viewport
  /// already excludes the AppBar and the shell's bottom dock; otherwise fall
  /// back to the screen minus device safe-area insets.
  Rect _visibleBoundsFor(
    BuildContext? targetContext,
    Size screenSize,
    EdgeInsets safePadding,
  ) {
    final safeRect = Rect.fromLTRB(
      0,
      safePadding.top,
      screenSize.width,
      screenSize.height - safePadding.bottom,
    );
    if (targetContext == null) return safeRect;

    final scrollable = Scrollable.maybeOf(targetContext);
    if (scrollable == null) return safeRect;
    final viewport = _globalRectOf(scrollable.context);
    if (viewport == null) return safeRect;

    final clipped = viewport.shift(-_overlayOrigin()).intersect(safeRect);
    if (clipped.width >= 16 && clipped.height >= 16) return clipped;
    return safeRect;
  }

  Rect _clampToBounds(Rect rect, Rect bounds) {
    final double left = rect.left.clamp(bounds.left + 4, bounds.right - 8);
    final double top = rect.top.clamp(bounds.top + 4, bounds.bottom - 8);
    final double right = rect.right.clamp(bounds.left + 8, bounds.right - 4);
    final double bottom = rect.bottom.clamp(bounds.top + 8, bounds.bottom - 4);
    return Rect.fromLTRB(
      left,
      top,
      math.max(left, right),
      math.max(top, bottom),
    );
  }

  Rect? _resolveStepRect(
    BuildContext context,
    SpotlightTourStep step,
    int stepIndex,
    Size screenSize,
    EdgeInsets safePadding,
  ) {
    RenderBox? box;
    BuildContext? targetContext;

    final resolvedKey = step.resolveValidKey(screenSize: screenSize);
    final keyContext = resolvedKey?.currentContext;
    if (keyContext != null && keyContext.mounted) {
      targetContext = keyContext;
      final renderObj = keyContext.findRenderObject();
      if (renderObj is RenderBox && renderObj.hasSize && renderObj.attached) {
        box = renderObj;
      }
    }

    if (box == null && step.fallbackKey != null) {
      if (widget.hostContext.mounted) {
        box = _findRenderBoxByKey(widget.hostContext, step.fallbackKey!);
      }
      box ??= _findRenderBoxByKey(context, step.fallbackKey!);
    }

    if (box != null) {
      final rawRect =
          (box.localToGlobal(Offset.zero) - _overlayOrigin()) & box.size;
      if (rawRect.width > 0 && rawRect.height > 0) {
        final bounds = _visibleBoundsFor(
          targetContext,
          screenSize,
          safePadding,
        );
        return _clampToBounds(
          Rect.fromLTRB(
            rawRect.left - step.spotlightPadding.left,
            rawRect.top - step.spotlightPadding.top,
            rawRect.right + step.spotlightPadding.right,
            rawRect.bottom + step.spotlightPadding.bottom,
          ),
          bounds,
        );
      }
    }

    if (!step.allowFallbackWithoutGlobalKey) {
      return null;
    }

    // Fallback spotlight rects when a target widget is not mounted in a standalone HomeScreen test
    if (stepIndex == 0) {
      const width = 60.0;
      const height = 48.0;
      return Rect.fromCenter(
        center: Offset(screenSize.width / 2, screenSize.height - 36),
        width: width,
        height: height,
      );
    } else if (stepIndex == 1) {
      const width = 60.0;
      const height = 48.0;
      return Rect.fromCenter(
        center: Offset(screenSize.width * 0.7, screenSize.height - 36),
        width: width,
        height: height,
      );
    } else {
      const horizontalPad = 16.0;
      final width = math.max(120.0, screenSize.width - horizontalPad * 2);
      return Rect.fromLTWH(horizontalPad, 80.0, width, 160.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.controller.currentStep;
    if (step == null || !widget.controller.isActive) {
      return const SizedBox.shrink();
    }
    if (!ScreenTourManager.isContextVisible(widget.hostContext)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScreenTourManager.dismissActiveTour();
      });
      return const SizedBox.shrink();
    }

    final mediaQuery = MediaQuery.of(context);
    final screenSize = mediaQuery.size;
    final safePadding = mediaQuery.padding;
    final currentIndex = widget.controller.currentIndex;
    final totalSteps = widget.controller.totalSteps;

    final targetRect = _resolveStepRect(
      context,
      step,
      currentIndex,
      screenSize,
      safePadding,
    );
    if (targetRect == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (widget.controller.isActive) {
          widget.controller.next();
        }
      });
      return const SizedBox.shrink();
    }

    final beginRect = _previousTargetRect ?? targetRect;
    _previousTargetRect = targetRect;

    return Material(
      key: _overlayKey,
      type: MaterialType.transparency,
      child: TweenAnimationBuilder<Rect?>(
        key: const Key('spotlight_tour_cutout_animator'),
        tween: RectTween(begin: beginRect, end: targetRect),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        builder: (context, animatedRect, _) {
          final effectiveRect = animatedRect ?? targetRect;

          const double horizontalMargin = 16.0;
          final double maxAllowedWidth = math.max(
            200.0,
            screenSize.width - (horizontalMargin * 2),
          );
          final double cardWidth = math.min(320.0, maxAllowedWidth);

          final double maxLeft = math.max(
            horizontalMargin,
            screenSize.width - horizontalMargin - cardWidth,
          );
          final double cardLeft = (effectiveRect.center.dx - (cardWidth / 2))
              .clamp(horizontalMargin, maxLeft);

          // Tooltip goes below targets in the upper half, above targets in the
          // lower half, then stays clamped inside the safe area.
          final bool placeBelow =
              effectiveRect.center.dy <= screenSize.height / 2;

          const double estimatedCardHeight = 176.0;
          final double minTop = safePadding.top + 12.0;
          final double maxTop = math.max(
            minTop,
            screenSize.height - safePadding.bottom - estimatedCardHeight - 12.0,
          );

          final double cardTop = placeBelow
              ? (effectiveRect.bottom + 12.0).clamp(minTop, maxTop)
              : (effectiveRect.top - estimatedCardHeight - 12.0).clamp(
                  minTop,
                  maxTop,
                );

          final bool isLastStep = currentIndex == totalSteps - 1;

          return Stack(
            key: const Key('home_spotlight_tour_overlay'),
            children: [
              // Smoothly animated dark scrim with rounded-rectangle spotlight cutout
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: true,
                  child: CustomPaint(
                    key: const Key('spotlight_tour_scrim_paint'),
                    painter: SpotlightScrimPainter(
                      spotlightRect: _isAutoScrolling
                          ? Rect.zero
                          : effectiveRect,
                      borderRadius: step.borderRadius,
                      scrimColor: _kScrimColor,
                    ),
                  ),
                ),
              ),

              // Airy Minimalist Tooltip Card clamped within SafeArea
              Positioned(
                left: cardLeft,
                top: cardTop,
                width: cardWidth,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 150),
                    opacity: _isAutoScrolling ? 0 : 1,
                    child: Container(
                      key: const Key('spotlight_tour_tooltip_card'),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(AppRadius.card),
                        border: Border.all(
                          color: AppColors.hairlineBorder,
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.inkPrimary.withValues(alpha: 0.10),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Header Row: Step Indicator Pill (1 dari 3) + Lewati Button
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                key: const Key('spotlight_tour_step_badge'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.accentSoft,
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.badge,
                                  ),
                                  border: Border.all(
                                    color: AppColors.accentBorder,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  '${currentIndex + 1} dari $totalSteps',
                                  key: const Key(
                                    'spotlight_tour_step_indicator',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.accent,
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const Key('spotlight_tour_skip_button'),
                                onPressed: widget.controller.skip,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.inkMuted,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text(
                                  'Lewati',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Bold Title (15sp w700 #0F172A)
                          Text(
                            step.title,
                            key: const Key('spotlight_tour_title'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkPrimary,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 6),

                          // Concise 2-3 Line Description (13sp #475569, height: 1.45)
                          Text(
                            step.description,
                            key: const Key('spotlight_tour_description'),
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: AppColors.inkSecondary,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Primary Lanjut / Selesai CTA (#2563EB fill, #FFFFFF text, borderRadius: 10, height: 38)
                          SizedBox(
                            height: 38,
                            child: Material(
                              key: const Key('spotlight_tour_next_surface'),
                              color: AppColors.accent,
                              borderRadius: BorderRadius.circular(
                                AppRadius.control,
                              ),
                              child: InkWell(
                                key: const Key('spotlight_tour_next_button'),
                                onTap: widget.controller.next,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.control,
                                ),
                                child: Center(
                                  child: Text(
                                    isLastStep ? 'Selesai' : 'Lanjut',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.canvas,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class SpotlightScrimPainter extends CustomPainter {
  final Rect spotlightRect;
  final double borderRadius;
  final Color scrimColor;

  const SpotlightScrimPainter({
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

    final combinedPath = Path.combine(
      PathOperation.difference,
      fullScreenPath,
      cutoutPath,
    );

    final scrimPaint = Paint()
      ..color = scrimColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(combinedPath, scrimPaint);

    // Cobalt Blue spotlight ring glow + crisp ring stroke
    final glowPaint = Paint()
      ..color = AppColors.accent.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);
    canvas.drawRRect(spotlightRRect, glowPaint);

    final borderPaint = Paint()
      ..color = AppColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75;
    canvas.drawRRect(spotlightRRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant SpotlightScrimPainter oldDelegate) {
    return oldDelegate.spotlightRect != spotlightRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.scrimColor != scrimColor;
  }
}
