import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/navigation_keys.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/auth/providers/business_provider.dart';
import 'features/onboarding/presentation/business_setup_wizard_screen.dart';
import 'features/onboarding/presentation/feature_walkthrough_screen.dart';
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
import 'shared/widgets/brand_logo.dart';
import 'shared/widgets/floating_capsule_dock.dart';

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
  const _BootstrapSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandLogo(),
            const SizedBox(height: 20),
            const CircularProgressIndicator(
              color: AppColors.obsidian,
              strokeWidth: 2.5,
            ),
          ],
        ),
      ),
    );
  }
}

class AuthRoutingGate extends ConsumerWidget {
  const AuthRoutingGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);

    // Stay on neutral splash until initial session check (including offline fallback) settles.
    if (authState.isCheckingSession) {
      return const _BootstrapSplash(key: Key('auth_bootstrap_splash'));
    }

    if (!authState.isAuthenticated) {
      return const LoginScreen();
    }

    final businessState = ref.watch(businessProvider);
    final onboardingState = ref.watch(onboardingProvider);

    // Initial session & business bootstrap only — never tear down MainShellScreen
    // during background refreshes or profile/password updates once loaded.
    final isPlatformAdmin = authState.user?['is_platform_admin'] == true;
    final isBootstrappingAuth = authState.isLoading && authState.user == null;
    final isBootstrappingBusiness =
        businessState.isLoading &&
        businessState.businesses.isEmpty &&
        businessState.activeBusinessId == null &&
        !isPlatformAdmin;
    final isBootstrappingOnboarding =
        onboardingState.isLoading && !onboardingState.hasCompletedWalkthrough;
    if (isBootstrappingAuth ||
        isBootstrappingBusiness ||
        isBootstrappingOnboarding) {
      return const _BootstrapSplash();
    }

    // Tenant Owner setup gate: 0 businesses registered
    if (businessState.businesses.isEmpty && !isPlatformAdmin) {
      return const BusinessSetupWizardScreen();
    }

    // Feature Walkthrough gate (Owners & Cashiers)
    if (!onboardingState.hasCompletedWalkthrough) {
      return const FeatureWalkthroughScreen();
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
    if (_currentTabIndex != index && mounted) {
      setState(() => _currentTabIndex = index);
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

    return Scaffold(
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
            child: IndexedStack(
              index: _currentTabIndex,
              children: [
                TickerMode(
                  enabled: _currentTabIndex == 0,
                  child: HomeScreen(onNavigateTab: _selectTab),
                ),
                TickerMode(
                  enabled: _currentTabIndex == 1,
                  child: const FinancialHubScreen(),
                ),
                TickerMode(
                  enabled: _currentTabIndex == 2,
                  child: const InventoryScreen(),
                ),
                TickerMode(
                  enabled: _currentTabIndex == 3,
                  child: const StoreSettingsScreen(),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: FloatingCapsuleDock(
        currentIndex: _currentTabIndex,
        onTabSelected: _selectTab,
        onAddTap: () => _openNewBookingSheet(context),
        centerAddButtonKey: HomeSpotlightTour.centerAddButtonKey,
        inventoryTabKey: HomeSpotlightTour.inventoryTabKey,
      ),
    );
  }
}
