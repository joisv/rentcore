import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/network_status_provider.dart';
import '../../../core/utils/debounced_search_controller.dart';
import '../../../core/utils/string_formatter.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../core/widgets/spotlight_guide_overlay.dart';
import '../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../shared/widgets/business_selector_sheet.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';
import '../../bookings/providers/booking_provider.dart';
import '../../inventory/presentation/add_product_sheet.dart';
import '../../inventory/providers/asset_provider.dart';
import '../../notifications/presentation/notification_center_screen.dart';
import '../../notifications/providers/notification_provider.dart';
import '../../onboarding/providers/onboarding_provider.dart';
import '../providers/dashboard_provider.dart';
import 'widgets/home_account_drawer.dart';
import 'widgets/home_active_queue_section.dart';
import 'widgets/home_kpi_summary_section.dart';
import 'widgets/progressive_checklist_banner.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final ValueChanged<int> onNavigateTab;
  final VoidCallback? onOpenDirectRental;

  const HomeScreen({
    super.key,
    required this.onNavigateTab,
    this.onOpenDirectRental,
  });

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  static const List<int> _queueLimitOptions = [5, 10, 25, 50, -1];

  final _searchController = TextEditingController();
  final _searchDebouncer = DebouncedSearchController();
  final _queueSectionKey = GlobalKey();
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _todaySummarySpotlightKey = HomeSpotlightTour.todaySummaryKey;
  Timer? _spotlightSettleTimer;
  bool _spotlightCheckScheduled = false;
  bool _isDrawerOpen = false;
  String _searchQuery = '';
  String _selectedQueueFilter = 'Semua';
  int _queueLimit = 10;
  DateTimeRange? _selectedDateRange;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ScreenTourManager.addVisibilityListener(_handleTourVisibilityTick);
    Future.microtask(() {
      if (!mounted) return;
      ref.read(notificationProvider.notifier).fetchUnreadCountOnly();
      _maybeScheduleSpotlightTour();
    });
  }

  void _handleTourVisibilityTick() {
    if (!mounted) return;
    final visible = ScreenTourManager.isContextVisible(
      context,
      screenKey: ScreenTourManager.homeKey,
    );
    if (!visible) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
        ScreenTourManager.nextGeneration();
      }
      if (ScreenTourManager.activeScreenKey == ScreenTourManager.homeKey ||
          ScreenTourManager.controller.hostContext == context) {
        ScreenTourManager.dismissActiveTour();
      }
    } else if (!_spotlightCheckScheduled) {
      _maybeScheduleSpotlightTour();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (!tickerEnabled) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
      }
      if (ScreenTourManager.activeScreenKey == ScreenTourManager.homeKey ||
          ScreenTourManager.controller.hostContext == context) {
        ScreenTourManager.dismissActiveTour();
      }
    } else {
      _maybeScheduleSpotlightTour();
    }
  }

  void _maybeScheduleSpotlightTour() {
    if (_spotlightCheckScheduled) return;
    if (!ScreenTourManager.isContextVisible(
      context,
      screenKey: ScreenTourManager.homeKey,
    )) {
      return;
    }
    final businessState = ref.read(businessProvider);
    final isSetupComplete =
        businessState.activeBusinessId != null || businessState.businesses.isNotEmpty;
    if (!isSetupComplete) return;
    if (ref.read(networkStatusProvider) == NetworkStatus.offline) return;
    if (ref.read(onboardingProvider).isChecklistCompleted) return;
    if (ref.read(firstBookingMenuGuideProvider) != null ||
        SpotlightGuideOverlay.isActive) {
      return;
    }

    _spotlightCheckScheduled = true;
    final scheduledGen = ScreenTourManager.tourGenerationId;
    _spotlightSettleTimer?.cancel();
    _spotlightSettleTimer = Timer(const Duration(milliseconds: 450), () async {
      if (!mounted) return;
      if (_scaffoldKey.currentState?.isDrawerOpen == true) {
        _spotlightCheckScheduled = false;
        return;
      }
      if (scheduledGen != ScreenTourManager.tourGenerationId ||
          !ScreenTourManager.isContextVisible(
            context,
            screenKey: ScreenTourManager.homeKey,
          )) {
        _spotlightCheckScheduled = false;
        return;
      }
      final started = await ScreenTourManager.maybeStartTour(
        context,
        screenKey: ScreenTourManager.homeKey,
        expectedGenerationId: scheduledGen,
        steps: HomeSpotlightTour.buildDefaultSteps(
          summaryKey: _todaySummarySpotlightKey,
        ),
      );
      if (!started && mounted) {
        final seen = await HomeSpotlightTour.hasCompleted();
        if (!seen) {
          _spotlightCheckScheduled = false;
        }
      }
    });
  }

  static const Duration _resumeNotifCooldown = Duration(seconds: 60);
  DateTime? _lastResumeNotifCheckAt;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final now = DateTime.now();
      if (_lastResumeNotifCheckAt != null &&
          now.difference(_lastResumeNotifCheckAt!) < _resumeNotifCooldown) {
        return;
      }
      _lastResumeNotifCheckAt = now;
      ref.read(notificationProvider.notifier).fetchUnreadCountOnly();
    }
  }

  @override
  void dispose() {
    ScreenTourManager.removeVisibilityListener(_handleTourVisibilityTick);
    _spotlightSettleTimer?.cancel();
    if (ScreenTourManager.activeScreenKey == ScreenTourManager.homeKey ||
        ScreenTourManager.controller.hostContext == context) {
      ScreenTourManager.dismissActiveTour();
    }
    WidgetsBinding.instance.removeObserver(this);
    _searchDebouncer.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _scrollToQueue([String? filter]) {
    if (filter != null && mounted) {
      setState(() {
        _selectedQueueFilter = filter;
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _queueSectionKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: 0.05,
        );
      }
    });
  }

  void _onSearchChanged(String val) {
    final isTestEnvironment =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    _searchDebouncer.run(
      val,
      (trimmed, _) {
        if (!mounted) return;
        setState(() {
          _searchQuery = trimmed;
        });
      },
      immediate: isTestEnvironment,
    );
  }

  void _clearSearch() {
    _searchController.clear();
    _searchDebouncer.cancelPending();
    setState(() {
      _searchQuery = '';
    });
  }

  Future<void> _pickDateRange(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: _selectedDateRange,
      helpText: 'Pilih Tanggal',
      cancelText: 'Batal',
      confirmText: 'Pilih',
      saveText: 'Pilih',
      builder: (context, child) {
        final baseTheme = Theme.of(context);
        return Theme(
          data: baseTheme.copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF111111),
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Color(0xFF111111),
              secondaryContainer: Color(0xFFE5E7EB),
              onSecondaryContainer: Color(0xFF111111),
            ),
            textTheme: baseTheme.textTheme.copyWith(
              headlineSmall: baseTheme.textTheme.headlineSmall?.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDateRange = picked;
      });
    }
  }

  void _showQueueLimitSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text(
                  'Jumlah Antrean Ditampilkan',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.obsidian,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ..._queueLimitOptions.map((option) {
                final isSelected = _queueLimit == option;
                final label = option == -1 ? 'Semua' : '$option antrean';
                return ListTile(
                  key: Key('home_queue_limit_option_$option'),
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  tileColor: isSelected ? AppColors.surfaceMuted : null,
                  title: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: AppColors.obsidian,
                    ),
                  ),
                  trailing: isSelected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: AppColors.obsidian,
                        )
                      : null,
                  onTap: () {
                    setState(() => _queueLimit = option);
                    Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleRefresh() async {
    await ref.read(businessProvider.notifier).refresh();
    ref.read(notificationProvider.notifier).fetchUnreadCountOnly();
    ref.invalidate(dashboardKpiProvider);
    ref.invalidate(dashboardQueueBookingsProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(
      authProvider.select((s) => normalizeEntityId(s.user?['id'])),
      (previous, next) {
        if (previous != next && mounted) {
          _searchController.clear();
          _searchDebouncer.cancelPending();
          setState(() {
            _searchQuery = '';
            _selectedQueueFilter = 'Semua';
            _selectedDateRange = null;
          });
        }
      },
    );
    ref.listen<FirstBookingMenuGuideTrigger?>(
      firstBookingMenuGuideProvider,
      (previous, next) {
        if (next != null && next != previous && mounted) {
          if (_searchQuery.isNotEmpty ||
              _selectedQueueFilter != 'Semua' ||
              _selectedDateRange != null) {
            _searchController.clear();
            _searchDebouncer.cancelPending();
            setState(() {
              _searchQuery = '';
              _selectedQueueFilter = 'Semua';
              _selectedDateRange = null;
            });
          }
        }
      },
    );
    ref.listen<BusinessState>(businessProvider, (previous, next) {
      if (previous?.activeBusinessId != next.activeBusinessId ||
          previous?.activeBranchId != next.activeBranchId) {
        ref.read(notificationProvider.notifier).fetchUnreadCountOnly();
      }
      if (previous?.activeBusinessId != next.activeBusinessId && mounted) {
        _searchController.clear();
        _searchDebouncer.cancelPending();
        setState(() {
          _searchQuery = '';
          _selectedQueueFilter = 'Semua';
          _selectedDateRange = null;
        });
      }
      if (next.activeBusinessId != null || next.businesses.isNotEmpty) {
        _maybeScheduleSpotlightTour();
      }
    });

    final authState = ref.watch(authProvider);
    final user = authState.user;
    final businessState = ref.watch(businessProvider);
    final kpiAsync = ref.watch(dashboardKpiProvider);

    return PopScope(
      canPop: !_isDrawerOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
          _scaffoldKey.currentState?.closeDrawer();
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: const Color(0xFFFFFFFF),
        onDrawerChanged: (isOpened) {
          if (_isDrawerOpen != isOpened && mounted) {
            setState(() => _isDrawerOpen = isOpened);
          }
          if (isOpened) {
            _spotlightSettleTimer?.cancel();
            ScreenTourManager.dismissActiveTour();
          }
        },
      drawer: HomeAccountDrawer(
        user: user,
        businessState: businessState,
      ),
      body: Column(
        children: [
          // 1. Threads-Style Single-Row Minimalist Header
          _buildHeader(context, businessState),

          // 2. Scrollable Dashboard Content (Reclaims vertical space naturally)
          Expanded(
            child: SafeArea(
              top: false,
              child: RefreshIndicator(
                color: AppColors.obsidian,
                onRefresh: _handleRefresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(
                    left: context.isTablet ? 24 : 16,
                    right: context.isTablet ? 24 : 16,
                    top: context.isTablet ? 16 : 12,
                    bottom: 24,
                  ),
                  child: ResponsiveContentBox(
                    maxWidth: 1024,
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (businessState.isConsolidated) ...[
                        _buildConsolidatedBanner(),
                        const SizedBox(height: 12),
                      ],

                      // 3. Business Sync / Connection Error Diagnostic Card
                      if (businessState.error != null) ...[
                        _buildBusinessErrorCard(context, ref, businessState.error!),
                        const SizedBox(height: 14),
                      ],

                      // 4. Progressive Setup Checklist Banner (Owner Only, Non-blocking & Dismissible)
                      // Only render once KPI data has loaded so offline/loading startup never flashes 0/4 cards.
                      if (businessState.activeBusinessId != null &&
                          kpiAsync.hasValue) ...[
                        ProgressiveChecklistBanner(
                          totalModelCount:
                              (kpiAsync.value?['kpi']?['models_total'] as num?)
                                      ?.toInt() ??
                                  (kpiAsync.value?['kpi']?['total_models'] as num?)
                                      ?.toInt() ??
                                  0,
                          totalAssetCount:
                              (kpiAsync.value?['kpi']?['units_total'] as num?)
                                      ?.toInt() ??
                                  (kpiAsync.value?['kpi']?['total_units'] as num?)
                                      ?.toInt() ??
                                  (kpiAsync.value?['kpi']?['total_assets'] as num?)
                                      ?.toInt() ??
                                  (kpiAsync.value?['stats']?['total_units'] as num?)
                                      ?.toInt() ??
                                  0,
                          onOpenCreateModel: () {
                            showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              backgroundColor: Colors.white,
                              builder: (_) => AddProductSheet(
                                onSuccess: () {
                                  ref.invalidate(dashboardKpiProvider);
                                  ref.invalidate(productsProvider);
                                },
                              ),
                            );
                          },
                          onOpenInventory: () => widget.onNavigateTab(2),
                        ),
                      ] else if (businessState.error == null &&
                          !businessState.isLoading &&
                          (businessState.activeBusinessId == null ||
                              businessState.businesses.isEmpty)) ...[
                        _buildOnboardingBanner(context),
                        const SizedBox(height: 16),
                      ],

                      // 5. Dynamic KPI & Operations Content (2x2 Grid & Embedded Rental Queue)
                      kpiAsync.when(
                        loading: () => _buildSkeletonLoading(),
                        error: (error, _) => _buildErrorCard(context, ref, error),
                        data: (data) =>
                            _buildDashboardContent(context, ref, data, user),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        ],
      ),
    ),
    );
  }

  // =========================================================================
  // 1. THREADS-STYLE SINGLE-ROW HEADER
  // =========================================================================
  Widget _buildHeader(
    BuildContext context,
    BusinessState businessState,
  ) {
    final isConsolidated = businessState.isConsolidated;
    final branchName = businessState.resolvedBranchName;
    final businessName = businessState.resolvedStoreName;

    final String storeTitle = businessName.isNotEmpty
        ? businessName
        : (branchName.isNotEmpty ? branchName : 'Toko Rental');
    final String? activeBranchLabel;
    if (businessName.isNotEmpty) {
      if (isConsolidated) {
        activeBranchLabel = 'Semua Cabang';
      } else if (branchName.isNotEmpty) {
        activeBranchLabel = branchName;
      } else {
        activeBranchLabel = null;
      }
    } else {
      activeBranchLabel = null;
    }

    final isTablet = context.isTablet;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: isTablet
            ? const Border(
                bottom: BorderSide(color: AppColors.borderSubtle, width: 1),
              )
            : null,
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: isTablet ? 60 : 56,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isTablet ? 24 : 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Left Slot: Two-Line Menu Icon (=)
                Tooltip(
                  message: 'Menu Akun',
                  child: InkWell(
                    key: const Key('home_header_menu_button'),
                    onTap: () => _scaffoldKey.currentState?.openDrawer(),
                    borderRadius: BorderRadius.circular(10),
                    child: const SizedBox(
                      width: 40,
                      height: 40,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _TwoLineMenuIcon(color: Color(0xFF1F2937)),
                      ),
                    ),
                  ),
                ),

                // Center Slot: Two-Line Store & Active Branch Selector
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Tooltip(
                        message: 'Ganti Cabang',
                        child: InkWell(
                          key: const Key('home_header_branch_button'),
                          onTap: () => BusinessSelectorSheet.show(context),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Text(
                                  storeTitle,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                    letterSpacing: -0.3,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                ),
                                if (activeBranchLabel != null) ...[
                                  const SizedBox(height: 1),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          StringFormatters.titleCase(activeBranchLabel),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: Color(0xFF64748B),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 16,
                                        color: Color(0xFF64748B),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Right Slot: Notification Bell with unread dot
                Tooltip(
                  message: 'Pusat Pemberitahuan',
                  child: InkWell(
                    key: const Key('home_header_notification_button'),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const NotificationCenterScreen(),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Consumer(
                        builder: (context, ref, _) {
                          final unreadCount = ref.watch(
                            notificationProvider.select((s) => s.unreadCount),
                          );
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              const Icon(
                                Icons.notifications_none_rounded,
                                color: Color(0xFF1F2937),
                                size: 22,
                              ),
                              if (unreadCount > 0)
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: Container(
                                    key: const Key(
                                      'home_header_notification_badge',
                                    ),
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEF4444),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConsolidatedBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 14,
            color: Color(0xFFD97706),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: const Color(0xFFD97706),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'KONSOLIDASI',
              style: TextStyle(
                color: Colors.white,
                fontSize: 8,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 6),
          const Expanded(
            child: Text(
              'Mode Konsolidasi: Melihat gabungan seluruh cabang. Beralih ke cabang tertentu untuk transaksi POS & kasir.',
              style: TextStyle(
                fontSize: 10,
                color: Color(0xFF92400E),
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 2. MAIN DASHBOARD CONTENT (2x2 GRID & EMBEDDED RENTAL QUEUE)
  // =========================================================================
  Widget _buildDashboardContent(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> data,
    Map<String, dynamic>? user,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeKpiSummarySection(
          data: data,
          todaySummarySpotlightKey: _todaySummarySpotlightKey,
          onNavigateTab: widget.onNavigateTab,
          onScrollToQueue: _scrollToQueue,
        ),
        SizedBox(height: context.isTablet ? 24 : 20),
        HomeActiveQueueSection(
          sectionKey: _queueSectionKey,
          searchController: _searchController,
          searchQuery: _searchQuery,
          selectedQueueFilter: _selectedQueueFilter,
          queueLimit: _queueLimit,
          selectedDateRange: _selectedDateRange,
          onSearchChanged: _onSearchChanged,
          onClearSearch: _clearSearch,
          onPickDateRange: () => _pickDateRange(context),
          onResetDateRange: () => setState(() => _selectedDateRange = null),
          onSelectFilter: (filter) =>
              setState(() => _selectedQueueFilter = filter),
          onResetFilters: () {
            if (_searchQuery.isNotEmpty) _clearSearch();
            if (_selectedQueueFilter != 'Semua' || _selectedDateRange != null) {
              setState(() {
                _selectedQueueFilter = 'Semua';
                _selectedDateRange = null;
              });
            }
          },
          onShowLimitSheet: () => _showQueueLimitSheet(context),
        ),
      ],
    );
  }

  // --- Onboarding Banner for users with 0 businesses ---
  Widget _buildOnboardingBanner(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.obsidian,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mulai Bisnis Rental Anda',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Kelola katalog produk, unit inventaris & rental secara mandiri',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Akun Anda belum memiliki bisnis rental terdaftar. Buat bisnis dan cabang utama Anda untuk mulai mengelola katalog produk, tarif rental, dan inventaris unit.',
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.obsidian,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.add_business_rounded, size: 16),
              label: const Text(
                'Daftarkan Bisnis Rental Baru',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
              onPressed: () => BusinessSelectorSheet.show(context),
            ),
          ),
        ],
      ),
    );
  }

  // --- Business Error Card ---
  Widget _buildBusinessErrorCard(
    BuildContext context,
    WidgetRef ref,
    String error,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.dangerLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.sync_problem_rounded,
            color: AppColors.danger,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Gagal Menyinkronkan Konteks Bisnis',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: AppColors.danger,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  error,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () {
              ref.read(businessProvider.notifier).refresh();
              ref.invalidate(dashboardKpiProvider);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              'Coba Lagi',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // --- Skeleton Loading Placeholder ---
  Widget _buildSkeletonLoading() {
    return const DashboardSkeletonView();
  }

  // --- Error State Widget with Retry Action ---
  Widget _buildErrorCard(BuildContext context, WidgetRef ref, Object error) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            color: AppColors.danger,
            size: 36,
          ),
          const SizedBox(height: 10),
          const Text(
            'Gagal Memuat Data Dashboard',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            '$error',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: () => ref.invalidate(dashboardKpiProvider),
            icon: const Icon(Icons.refresh_rounded, size: 14),
            label: const Text('Coba Lagi', style: TextStyle(fontSize: 12)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.obsidian,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TwoLineMenuIcon extends StatelessWidget {
  final Color color;

  const _TwoLineMenuIcon({required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      height: 16,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 2,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          const SizedBox(height: 5),
          Container(
            width: 15,
            height: 2,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ],
      ),
    );
  }
}
