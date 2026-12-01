import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Alias for [SpotlightTourStep] used across per-screen 3-step tours.
typedef SpotlightStep = SpotlightTourStep;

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

  /// Strict validation for a step's [GlobalKey]:
  /// 1. `key.currentContext != null` and `key.currentContext!.mounted`
  /// 2. `TickerMode.of(key.currentContext!) == true`
  /// 3. No ancestor `Offstage` widget has `offstage == true` and not in an inactive `IndexedStack` branch
  /// 4. Target's `RenderBox` is `attached`, `hasSize`, has `size.width > 0 && size.height > 0`,
  ///    and its global rect intersects the visible screen bounds.
  static bool isKeyValidAndVisible(GlobalKey? key, {Size? screenSize}) {
    final ctx = key?.currentContext;
    if (ctx == null || !ctx.mounted) return false;
    if (!TickerMode.valuesOf(ctx).enabled) return false;

    bool hasOffstageAncestor = false;
    ctx.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is Offstage && widget.offstage) {
        hasOffstageAncestor = true;
        return false;
      }
      return true;
    });
    if (hasOffstageAncestor) return false;

    final renderObj = ctx.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.attached || !renderObj.hasSize) {
      return false;
    }
    if (!isRenderObjectVisibleInAncestors(renderObj)) {
      return false;
    }

    final size = renderObj.size;
    if (size.width <= 0 || size.height <= 0) {
      return false;
    }

    final Offset topLeft;
    try {
      topLeft = renderObj.localToGlobal(Offset.zero);
    } catch (_) {
      return false;
    }
    if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) {
      return false;
    }

    final globalRect = topLeft & size;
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
  static bool _frameCallbackRegistered = false;
  static final Set<VoidCallback> _visibilityListeners = <VoidCallback>{};

  static void _ensureFrameObserverRegistered() {
    if (_frameCallbackRegistered) return;
    _frameCallbackRegistered = true;
    WidgetsBinding.instance.addPersistentFrameCallback(_onFrameEnd);
  }

  static bool _postFrameCheckQueued = false;

  static void _onFrameEnd(Duration _) {
    if (_postFrameCheckQueued) return;
    _postFrameCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameCheckQueued = false;
      // 1. Immediately dismiss any active spotlight overlay whose host became invisible
      //    (e.g. IndexedStack tab switched away or ModalRoute no longer current).
      if (controller.isActive) {
        final host = controller.hostContext;
        if (host == null ||
            !isContextVisible(host, screenKey: _activeScreenKey)) {
          dismissActiveTour();
        }
      }

      // 2. Notify screens observing tab/route visibility transitions.
      if (_visibilityListeners.isNotEmpty) {
        final snapshot = List<VoidCallback>.from(_visibilityListeners);
        for (final listener in snapshot) {
          listener();
        }
      }
    });
  }

  /// Registers a lightweight post-frame visibility observer for screens inside an [IndexedStack].
  static void addVisibilityListener(VoidCallback listener) {
    _ensureFrameObserverRegistered();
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

  /// Immediately dismisses any active spotlight overlay and increments [_tourGenerationId]
  /// so pending timers from previous screens/tabs cannot fire.
  static void dismissActiveTour() {
    ++_tourGenerationId;
    _activeScreenKey = null;
    controller.dismiss();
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

    _ensureFrameObserverRegistered();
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
        color: Color(0xFF64748B),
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
    with RouteAware {
  static const Color _kScrimColor = Color(0x990F172A);
  static const Color _kCardFill = Color(0xFFFFFFFF);
  static const Color _kCardBorder = Color(0xFFE2E8F0);
  static const Color _kPrimaryInk = Color(0xFF0F172A);
  static const Color _kBodyInk = Color(0xFF475569);
  static const Color _kMutedInk = Color(0xFF64748B);
  static const Color _kAccent = Color(0xFF2563EB);
  static const Color _kAccentSoft = Color(0xFFEFF6FF);
  static const Color _kAccentBorder = Color(0xFFBFDBFE);

  Rect? _previousTargetRect;
  Animation<double>? _hostSecondaryAnimation;
  ModalRoute<dynamic>? _subscribedRoute;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _attachHostRouteListener();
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
    }
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      ScreenTourManager.routeObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _hostSecondaryAnimation?.removeListener(_onHostRouteAnimationChanged);
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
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

  Rect? _resolveStepRect(
    BuildContext context,
    SpotlightTourStep step,
    int stepIndex,
    Size screenSize,
  ) {
    RenderBox? box;

    final resolvedKey = step.resolveValidKey(screenSize: screenSize);
    final keyContext = resolvedKey?.currentContext;
    if (keyContext != null && keyContext.mounted) {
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
      final topLeft = box.localToGlobal(Offset.zero);
      final rawRect = topLeft & box.size;
      if (rawRect.width > 0 && rawRect.height > 0) {
        return Rect.fromLTRB(
          (rawRect.left - step.spotlightPadding.left)
              .clamp(4.0, screenSize.width - 8.0),
          (rawRect.top - step.spotlightPadding.top)
              .clamp(4.0, screenSize.height - 8.0),
          (rawRect.right + step.spotlightPadding.right)
              .clamp(8.0, screenSize.width - 4.0),
          (rawRect.bottom + step.spotlightPadding.bottom)
              .clamp(8.0, screenSize.height - 4.0),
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
      type: MaterialType.transparency,
      child: TweenAnimationBuilder<Rect?>(
        key: const Key('spotlight_tour_cutout_animator'),
        tween: RectTween(begin: beginRect, end: targetRect),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        builder: (context, animatedRect, _) {
          final effectiveRect = animatedRect ?? targetRect;

          const double horizontalMargin = 16.0;
          final double maxAllowedWidth =
              math.max(200.0, screenSize.width - (horizontalMargin * 2));
          final double cardWidth = math.min(320.0, maxAllowedWidth);

          final double maxLeft = math.max(
            horizontalMargin,
            screenSize.width - horizontalMargin - cardWidth,
          );
          final double cardLeft = (effectiveRect.center.dx - (cardWidth / 2))
              .clamp(horizontalMargin, maxLeft);

          final double spaceAbove =
              effectiveRect.top - safePadding.top - 16.0;
          final double spaceBelow =
              screenSize.height - safePadding.bottom - effectiveRect.bottom - 16.0;
          final bool placeBelow =
              spaceBelow >= 185.0 || spaceBelow >= spaceAbove;

          const double estimatedCardHeight = 176.0;
          final double minTop = safePadding.top + 12.0;
          final double maxTop = math.max(
            minTop,
            screenSize.height - safePadding.bottom - estimatedCardHeight - 12.0,
          );

          final double cardTop = placeBelow
              ? (effectiveRect.bottom + 12.0).clamp(minTop, maxTop)
              : (effectiveRect.top - estimatedCardHeight - 12.0)
                  .clamp(minTop, maxTop);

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
                    painter: _SpotlightScrimPainter(
                      spotlightRect: effectiveRect,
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
                  child: Container(
                    key: const Key('spotlight_tour_tooltip_card'),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: _kCardFill,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _kCardBorder, width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: _kPrimaryInk.withValues(alpha: 0.10),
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
                                color: _kAccentSoft,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _kAccentBorder,
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                '${currentIndex + 1} dari $totalSteps',
                                key: const Key('spotlight_tour_step_indicator'),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: _kAccent,
                                ),
                              ),
                            ),
                            TextButton(
                              key: const Key('spotlight_tour_skip_button'),
                              onPressed: widget.controller.skip,
                              style: TextButton.styleFrom(
                                foregroundColor: _kMutedInk,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Lewati',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: _kMutedInk,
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
                            color: _kPrimaryInk,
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
                            color: _kBodyInk,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Primary Lanjut / Selesai CTA (#2563EB fill, #FFFFFF text, borderRadius: 10, height: 38)
                        SizedBox(
                          height: 38,
                          child: Material(
                            key: const Key('spotlight_tour_next_surface'),
                            color: _kAccent,
                            borderRadius: BorderRadius.circular(10),
                            child: InkWell(
                              key: const Key('spotlight_tour_next_button'),
                              onTap: widget.controller.next,
                              borderRadius: BorderRadius.circular(10),
                              child: Center(
                                child: Text(
                                  isLastStep ? 'Selesai' : 'Lanjut',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: _kCardFill,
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
            ],
          );
        },
      ),
    );
  }
}

class _SpotlightScrimPainter extends CustomPainter {
  final Rect spotlightRect;
  final double borderRadius;
  final Color scrimColor;

  const _SpotlightScrimPainter({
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
      ..color = const Color(0xFF2563EB).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);
    canvas.drawRRect(spotlightRRect, glowPaint);

    final borderPaint = Paint()
      ..color = const Color(0xFF2563EB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75;
    canvas.drawRRect(spotlightRRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightScrimPainter oldDelegate) {
    return oldDelegate.spotlightRect != spotlightRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.scrimColor != scrimColor;
  }
}
