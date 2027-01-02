import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/navigation_keys.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/auth/providers/business_provider.dart';
import 'features/onboarding/presentation/business_setup_wizard_screen.dart';
import 'features/onboarding/presentation/intro_onboarding_screen.dart';
import 'features/onboarding/providers/onboarding_provider.dart';
import 'features/cashier/presentation/financial_hub_screen.dart';
import 'features/bookings/presentation/direct_rental_screen.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/inventory/presentation/inventory_screen.dart';
import 'features/organization/presentation/store_settings_screen.dart';

import 'package:intl/date_symbol_data_local.dart';

import 'core/network/api_client.dart';
import 'core/constants/app_colors.dart';
import 'core/network/network_status_provider.dart';
import 'core/widgets/spotlight_tour_overlay.dart';
import 'shared/widgets/app_gate_overlay.dart';
import 'shared/widgets/floating_capsule_dock.dart';
import 'shared/widgets/responsive_layout.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID', null);
  await ApiClient().init();
  runApp(const ProviderScope(child: RentCoreApp()));
}

class RentCoreApp extends ConsumerWidget {
  const RentCoreApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [ScreenTourManager.routeObserver],
      title: 'SewaKasir',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: (context, child) =>
          AppConfigGateObserver(child: child ?? const SizedBox.shrink()),
      home: const AuthRoutingGate(),
      routes: {'/login': (context) => const AuthRoutingGate()},
    );
  }
}

class _BootstrapSplash extends StatelessWidget {
  final Animation<double> progressAnimation;

  const _BootstrapSplash({super.key, required this.progressAnimation});

  static const TextStyle _heroBaseStyle = TextStyle(
    fontFamily: 'Bahnschrift',
    fontFamilyFallback: ['Plus Jakarta Sans', 'sans-serif'],
    fontSize: 36,
    fontWeight: FontWeight.w700,
    height: 44 / 36,
    letterSpacing: -0.4,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 402),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(),
                  AnimatedBuilder(
                    animation: progressAnimation,
                    builder: (context, _) {
                      final value = progressAnimation.value.clamp(0.0, 1.0);
                      final percent = (value * 100).round();
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SewaKasir',
                            style: _heroBaseStyle.copyWith(
                              color: AppColors.obsidian,
                            ),
                          ),
                          Text(
                            'Smart Rental',
                            style: _heroBaseStyle.copyWith(
                              color: AppColors.obsidian,
                            ),
                          ),
                          Text(
                            'POS',
                            style: _heroBaseStyle.copyWith(
                              color: AppColors.inkMuted.withValues(alpha: 0.78),
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            key: const Key('ceramic_light_progress_segments'),
                            width: double.infinity,
                            height: 8,
                            child: CustomPaint(
                              painter: _SlantedSegmentsPainter(progress: value),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                              '$percent%',
                              key: const Key('ceramic_light_progress_percent'),
                              style: const TextStyle(
                                fontFamily: 'Bahnschrift',
                                fontFamilyFallback: [
                                  'Plus Jakarta Sans',
                                  'sans-serif',
                                ],
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.obsidian,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const Spacer(),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 24),
                    child: Text(
                      'Time:Shine.world',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.12,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlantedSegmentsPainter extends CustomPainter {
  final double progress;

  const _SlantedSegmentsPainter({required this.progress});

  static const int _segmentCount = 8;
  static const double _segWidth = 34.0;
  static const double _segHeight = 8.0;
  static const double _slantDx = 6.2;
  static const double _segStep = 36.5;
  static const double _designSpan = (_segmentCount - 1) * _segStep + _segWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width < _designSpan ? size.width / _designSpan : 1.0;
    final w = _segWidth * scale;
    final h = size.height > 0 ? size.height : _segHeight;
    final dx = _slantDx * scale;
    final run = w - dx;
    final step = _segStep * scale;
    final startX = size.width >= _designSpan + 1.0 ? 1.0 : 0.0;

    final scaledProgress = progress.clamp(0.0, 1.0) * _segmentCount;
    final trackPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = AppColors.hairlineBorder;
    final activePaint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < _segmentCount; i++) {
      final x = startX + i * step;
      final segFill = (scaledProgress - i).clamp(0.0, 1.0);

      final fullPath = Path()
        ..moveTo(x, h)
        ..lineTo(x + dx, 0)
        ..lineTo(x + w, 0)
        ..lineTo(x + w - dx, h)
        ..close();

      if (segFill <= 0.0) {
        canvas.drawPath(fullPath, trackPaint);
      } else if (segFill >= 1.0) {
        activePaint.color = AppColors.obsidian;
        canvas.drawPath(fullPath, activePaint);
      } else {
        canvas.drawPath(fullPath, trackPaint);
        final fillRun = run * segFill;
        final partialPath = Path()
          ..moveTo(x, h)
          ..lineTo(x + dx, 0)
          ..lineTo(x + dx + fillRun, 0)
          ..lineTo(x + fillRun, h)
          ..close();
        activePaint.color = AppColors.obsidian.withValues(
          alpha: 0.75 + 0.25 * segFill,
        );
        canvas.drawPath(partialPath, activePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SlantedSegmentsPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class AuthRoutingGate extends ConsumerStatefulWidget {
  const AuthRoutingGate({super.key});

  @override
  ConsumerState<AuthRoutingGate> createState() => _AuthRoutingGateState();
}

class _AuthRoutingGateState extends ConsumerState<AuthRoutingGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progressController;
  ProviderSubscription<AuthState>? _authSub;
  ProviderSubscription<BusinessState>? _businessSub;
  ProviderSubscription<IntroOnboardingState>? _introSub;
  Timer? _completionTimer;
  double _highestTarget = 0.0;
  bool _didShowSplash = false;
  bool _isCompletingTo100 = false;
  bool _splashCompleted = false;
  bool _didTriggerRevokedLogout = false;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(
      vsync: this,
      value: 0.0,
    );
    _introSub = ref.listenManual<IntroOnboardingState>(
      introOnboardingProvider,
      (_, _) => _evaluateBootstrapProgress(),
    );
    _authSub = ref.listenManual<AuthState>(
      authProvider,
      (_, _) => _evaluateBootstrapProgress(),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _completionTimer?.cancel();
    _introSub?.close();
    _businessSub?.close();
    _authSub?.close();
    _progressController.dispose();
    super.dispose();
  }

  void _ensureAuthenticatedSubscriptions(AuthState authState) {
    if (!authState.isCheckingSession && authState.isAuthenticated) {
      _businessSub ??= ref.listenManual<BusinessState>(
        businessProvider,
        (_, _) => _evaluateBootstrapProgress(),
      );
      if (!ref.read(introOnboardingProvider).hasSeen) {
        Future.microtask(
          () => ref.read(introOnboardingProvider.notifier).markSeen(),
        );
      }
    }
  }

  double? _resolveBootstrapStageTarget(
    AuthState authState,
    BusinessState? businessState,
    IntroOnboardingState introState,
  ) {
    if (authState.isCheckingSession) {
      return 0.65;
    }
    if (!authState.isAuthenticated) {
      if (introState.isLoading) {
        return 0.85;
      }
      return null;
    }
    final isPlatformAdmin = authState.user?['is_platform_admin'] == true;
    final isBootstrappingAuth = authState.isLoading && authState.user == null;
    if (isBootstrappingAuth) {
      return 0.72;
    }
    final isBootstrappingBusiness =
        businessState != null &&
        businessState.isLoading &&
        businessState.businesses.isEmpty &&
        businessState.activeBusinessId == null &&
        !isPlatformAdmin;
    if (isBootstrappingBusiness) {
      return 0.88;
    }
    return null;
  }

  void _evaluateBootstrapProgress() {
    if (!mounted || _splashCompleted) return;
    final authState = ref.read(authProvider);
    _ensureAuthenticatedSubscriptions(authState);

    final businessState =
        (!authState.isCheckingSession && authState.isAuthenticated)
        ? ref.read(businessProvider)
        : null;
    final introState = ref.read(introOnboardingProvider);

    final stageTarget = _resolveBootstrapStageTarget(
      authState,
      businessState,
      introState,
    );

    if (stageTarget != null) {
      _didShowSplash = true;
      if (stageTarget > _highestTarget && !_isCompletingTo100) {
        _highestTarget = stageTarget;
        _progressController.animateTo(
          _highestTarget,
          duration: const Duration(milliseconds: 520),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }

    if (!_didShowSplash) {
      _splashCompleted = true;
      return;
    }

    if (!_isCompletingTo100) {
      _isCompletingTo100 = true;
      _highestTarget = 1.0;
      _progressController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
      _completionTimer?.cancel();
      _completionTimer = Timer(const Duration(milliseconds: 380), () {
        if (!mounted) return;
        setState(() {
          _isCompletingTo100 = false;
          _splashCompleted = true;
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final introState = ref.watch(introOnboardingProvider);
    final businessState =
        (!authState.isCheckingSession && authState.isAuthenticated)
        ? ref.watch(businessProvider)
        : null;

    // Initial session & business bootstrap only — never tear down MainShellScreen
    // during background refreshes or profile/password updates once loaded.
    if (!_splashCompleted) {
      final stageTarget = _resolveBootstrapStageTarget(
        authState,
        businessState,
        introState,
      );
      if (stageTarget != null || _didShowSplash) {
        return _BootstrapSplash(
          key: const Key('auth_bootstrap_splash'),
          progressAnimation: _progressController,
        );
      }
    }

    if (!authState.isAuthenticated) {
      if (!introState.hasSeen) {
        return const IntroOnboardingScreen();
      }
      return const LoginScreen();
    }

    final BusinessState resolvedBusinessState =
        businessState ?? ref.watch(businessProvider);
    final isPlatformAdmin = authState.user?['is_platform_admin'] == true;

    // Existing authenticated sessions should never be sent back to intro on logout.
    if (!introState.hasSeen) {
      Future.microtask(
        () => ref.read(introOnboardingProvider.notifier).markSeen(),
      );
    }

    // Resigned/revoked staff with 0 remaining businesses: clear old session and return
    // to LoginScreen instead of sending them into new-owner Business Setup onboarding.
    if (resolvedBusinessState.membershipRevoked && !isPlatformAdmin) {
      if (!_didTriggerRevokedLogout) {
        _didTriggerRevokedLogout = true;
        Future.microtask(
          () => ref.read(authProvider.notifier).logoutWithNotice(
                'Akses usaha Anda telah berakhir. Sesi login telah diakhiri, silakan masuk kembali.',
              ),
        );
      }
      return const Scaffold(
        backgroundColor: AppColors.canvas,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    _didTriggerRevokedLogout = false;

    // Tenant Owner setup gate: 0 businesses registered
    if (resolvedBusinessState.businesses.isEmpty && !isPlatformAdmin) {
      return const BusinessSetupWizardScreen();
    }

    // Active Dashboard Workspace
    return const MainShellScreen();
  }
}

class MainShellScreen extends ConsumerStatefulWidget {
  const MainShellScreen({super.key});

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen> {
  int _currentTabIndex = 0;
  // Mount API-heavy offstage tabs (Cashier, Inventory) lazily on first visit to avoid cold-start storms.
  // Tab 3 (StoreSettingsScreen) makes zero API calls at mount and initializes local printer state.
  final Set<int> _visitedTabs = {0, 3};

  @override
  void initState() {
    super.initState();
    ScreenTourManager.setActiveTabIndex(_currentTabIndex);
    HomeSpotlightTour.onSwitchToHomeTab = (index) {
      if (mounted) {
        _selectTab(index);
      }
    };
  }

  void _selectTab(int index) {
    ScreenTourManager.setActiveTabIndex(index);
    if ((_currentTabIndex != index || !_visitedTabs.contains(index)) && mounted) {
      setState(() {
        _visitedTabs.add(index);
        _currentTabIndex = index;
      });
    }
  }

  @override
  void dispose() {
    ScreenTourManager.setActiveTabIndex(null);
    if (HomeSpotlightTour.onSwitchToHomeTab != null) {
      HomeSpotlightTour.onSwitchToHomeTab = null;
    }
    super.dispose();
  }

  void _openNewBookingSheet(BuildContext context) {
    if (context.isTablet) {
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(builder: (_) => const DirectRentalScreen()),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      showDragHandle: false,
      isDismissible: false,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (_) =>
          const SizedBox.expand(child: DirectRentalScreen(showAppBar: false)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final networkStatus = ref.watch(networkStatusProvider);
    final isTablet = context.isTablet;

    final tabContent = IndexedStack(
      index: _currentTabIndex,
      children: [
        TickerMode(
          enabled: _currentTabIndex == 0,
          child: HomeScreen(onNavigateTab: _selectTab),
        ),
        _visitedTabs.contains(1)
            ? TickerMode(
                enabled: _currentTabIndex == 1,
                child: const FinancialHubScreen(),
              )
            : const SizedBox.shrink(),
        _visitedTabs.contains(2)
            ? TickerMode(
                enabled: _currentTabIndex == 2,
                child: const InventoryScreen(),
              )
            : const SizedBox.shrink(),
        _visitedTabs.contains(3)
            ? TickerMode(
                enabled: _currentTabIndex == 3,
                child: const StoreSettingsScreen(),
              )
            : const SizedBox.shrink(),
      ],
    );

    return ResponsiveNavigationScope(
      hasBottomDock: !isTablet,
      child: Scaffold(
        body: Column(
          children: [
            if (networkStatus == NetworkStatus.offline)
              Container(
                width: double.infinity,
                color: AppColors.danger,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.wifi_off_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Koneksi Terputus (Mode Offline). Menunggu jaringan...',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => ref
                            .read(networkStatusProvider.notifier)
                            .checkConnectivity(),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Coba Ulang',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (networkStatus == NetworkStatus.checking)
              Container(
                width: double.infinity,
                color: AppColors.warning,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: const SafeArea(
                  bottom: false,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Memeriksa ketersediaan server...',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: isTablet
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TabletNavigationRail(
                          currentIndex: _currentTabIndex,
                          onTabSelected: _selectTab,
                          onAddTap: () => _openNewBookingSheet(context),
                          centerAddButtonKey:
                              HomeSpotlightTour.centerAddButtonKey,
                          inventoryTabKey: HomeSpotlightTour.inventoryTabKey,
                        ),
                        Expanded(child: tabContent),
                      ],
                    )
                  : tabContent,
            ),
          ],
        ),
        bottomNavigationBar: isTablet
            ? null
            : FloatingCapsuleDock(
                currentIndex: _currentTabIndex,
                onTabSelected: _selectTab,
                onAddTap: () => _openNewBookingSheet(context),
                centerAddButtonKey: HomeSpotlightTour.centerAddButtonKey,
                inventoryTabKey: HomeSpotlightTour.inventoryTabKey,
              ),
      ),
    );
  }
}
