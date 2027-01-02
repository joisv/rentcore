import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/debounced_search_controller.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../shared/widgets/business_selector_sheet.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../auth/providers/business_provider.dart';
import '../../bookings/presentation/rental_queue_actions.dart';
import '../../cashier/presentation/widgets/report_shared_widgets.dart';
import '../../home/providers/dashboard_provider.dart';
import '../../transfers/presentation/transfers_screen.dart';
import '../../trash/presentation/trash_screen.dart';
import '../providers/asset_provider.dart';
import 'add_product_sheet.dart';
import 'bulk_inventory_import_screen.dart';
import 'widgets/add_asset_sheet.dart';
import 'widgets/edit_asset_sheet.dart';
import 'widgets/filter_aset_bottom_sheet.dart';
import 'widgets/inventory_empty_states.dart';
import 'widgets/inventory_filter_bar.dart';
import 'widgets/inventory_model_card.dart';
import 'widgets/inventory_sheet_helpers.dart';

class InventoryScreen extends ConsumerStatefulWidget {
  final String? initialStatusFilter;
  final int initialTabIndex;

  const InventoryScreen({
    super.key,
    this.initialStatusFilter,
    this.initialTabIndex = 0,
  });

  /// Displays the chained bottom sheet after an asset model is created.
  static Future<void> showModelCreatedBottomSheet(
    BuildContext context, {
    required Map<String, dynamic> model,
    VoidCallback? onRegisterUnit,
  }) {
    final modelName = model['name']?.toString() ?? 'Model Baru';

    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              // Centered status indicator badge & header
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.success,
                    size: 32,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Center(
                child: Text(
                  'Model Berhasil Dibuat!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.textSecondary,
                    ),
                    children: [
                      const TextSpan(
                        text: 'Langkah berikutnya: Daftarkan nomor seri atau identitas fisik untuk ',
                      ),
                      TextSpan(
                        text: modelName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const TextSpan(
                        text: ' agar siap disewakan.',
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                key: const Key('register_unit_now_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.obsidian,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  elevation: 0,
                ),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text(
                  'Daftarkan Unit Fisik Sekarang',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  onRegisterUnit?.call();
                },
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('dismiss_model_created_button'),
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Selesai / Nanti Saja',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  final DebouncedSearchController _searchDebouncer = DebouncedSearchController();
  final ScrollController _scrollController = ScrollController();
  final Set<String> _expandedModelKeys = <String>{};
  String _searchQuery = '';

  final GlobalKey _emptyStepsStripSpotlightKey =
      GlobalKey(debugLabel: 'inventory_empty_steps_strip_spotlight');
  final GlobalKey _populatedModelConceptSpotlightKey =
      GlobalKey(debugLabel: 'inventory_populated_model_concept_spotlight');
  final GlobalKey _emptyImportSpotlightKey =
      GlobalKey(debugLabel: 'inventory_empty_import_spotlight');
  final GlobalKey _populatedImportSpotlightKey =
      GlobalKey(debugLabel: 'inventory_populated_import_spotlight');
  final GlobalKey _emptyAddModelSpotlightKey =
      GlobalKey(debugLabel: 'inventory_empty_add_model_spotlight');
  final GlobalKey _populatedAddModelSpotlightKey =
      GlobalKey(debugLabel: 'inventory_populated_add_model_spotlight');

  Timer? _spotlightSettleTimer;
  bool _spotlightCheckScheduled = false;

  final List<Map<String, dynamic>> _extraAssets = [];
  int _currentAssetPage = 1;
  bool _hasMoreAssets = true;
  bool _isLoadingMoreAssets = false;
  int _paginationGeneration = 0;
  final Set<int> _loadingModelUnits = <int>{};
  final Set<int> _loadedModelUnits = <int>{};
  bool _isZeroUnitCatalogExpanded = false;

  void _resetAssetPagination() {
    _paginationGeneration++;
    _extraAssets.clear();
    _loadingModelUnits.clear();
    _loadedModelUnits.clear();
    _expandedModelKeys.clear();
    _isZeroUnitCatalogExpanded = false;
    _currentAssetPage = 1;
    _hasMoreAssets = true;
    _isLoadingMoreAssets = false;
  }

  int? _resolveUnitBranchId(Map<String, dynamic> unit) {
    final rawAff = unit['affiliate'] ?? unit['branch'];
    return parseEntityIntId(
      unit['affiliate_id'] ??
          unit['branch_id'] ??
          (rawAff is Map ? rawAff['id'] : null),
    );
  }

  Future<void> _loadUnitsForModel(int modelId) async {
    if (_loadingModelUnits.contains(modelId) ||
        _loadedModelUnits.contains(modelId)) {
      return;
    }
    final bizState = ref.read(businessProvider);
    if (bizState.activeBusinessId == null) return;
    final gen = _paginationGeneration;
    setState(() => _loadingModelUnits.add(modelId));
    final messenger = ScaffoldMessenger.of(context);
    try {
      final units = await ref.read(assetRepositoryProvider).fetchAssetsForModel(
            modelId,
            branchId: bizState.activeBranchId,
            allBranches: bizState.isConsolidated,
          );
      if (!mounted || gen != _paginationGeneration) return;
      setState(() {
        final seenIds = <dynamic>{};
        for (final a in _extraAssets) {
          final id = a['id'];
          if (id != null) seenIds.add(id);
        }
        final baseAssets = ref.read(inventoryListProvider).value ?? [];
        for (final a in baseAssets) {
          final id = a['id'];
          if (id != null) seenIds.add(id);
        }
        _extraAssets.addAll(units.where((u) {
          final id = u['id'];
          return id == null || seenIds.add(id);
        }));
        _loadingModelUnits.remove(modelId);
        _loadedModelUnits.add(modelId);
      });
    } catch (e) {
      if (!mounted || gen != _paginationGeneration) return;
      setState(() => _loadingModelUnits.remove(modelId));
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(e, fallback: 'Gagal memuat unit.'),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _onAssetsScroll() async {
    if (!_scrollController.hasClients ||
        _isLoadingMoreAssets ||
        !_hasMoreAssets) {
      return;
    }
    if (_scrollController.position.maxScrollExtent <= 0 ||
        _scrollController.position.pixels <= 0) {
      return;
    }
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 250) {
      final bizState = ref.read(businessProvider);
      if (bizState.activeBusinessId == null) return;
      final repo = ref.read(assetRepositoryProvider);
      final status = ref.read(selectedAssetStatusFilterProvider);
      final categoryId = ref.read(selectedAssetCategoryFilterProvider);
      final search = _searchQuery.trim();
      final gen = _paginationGeneration;

      setState(() => _isLoadingMoreAssets = true);
      try {
        final nextPage = _currentAssetPage + 1;
        final cancelToken = _searchDebouncer.nextCancelToken('Pagination superseded');
        final res = await repo.fetchAssetsPaginated(
          status: status,
          categoryId: categoryId,
          search: search.isEmpty ? null : search,
          branchId: bizState.activeBranchId,
          allBranches: bizState.isConsolidated,
          page: nextPage,
          cancelToken: cancelToken,
        );

        if (mounted && gen == _paginationGeneration) {
          final existingIds = <dynamic>{};
          for (final a in _extraAssets) {
            final id = a['id'];
            if (id != null) existingIds.add(id);
          }
          final currentBaseAssets = ref.read(inventoryListProvider).value ?? [];
          for (final a in currentBaseAssets) {
            final id = a['id'];
            if (id != null) existingIds.add(id);
          }

          final uniqueNewItems = res.items.where((item) {
            final id = item['id'];
            return id == null || existingIds.add(id);
          }).toList();

          setState(() {
            _currentAssetPage = nextPage;
            _hasMoreAssets = res.hasMore;
            _extraAssets.addAll(uniqueNewItems);
            _isLoadingMoreAssets = false;
          });
        }
      } catch (_) {
        if (mounted && gen == _paginationGeneration) {
          setState(() => _isLoadingMoreAssets = false);
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onAssetsScroll);
    ScreenTourManager.addVisibilityListener(_handleInventoryVisibilityTick);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialStatusFilter != null) {
        ref
            .read(selectedAssetStatusFilterProvider.notifier)
            .setFilter(widget.initialStatusFilter);
      }
      ref.read(assetSearchQueryProvider.notifier).setSearch('');
      ref.read(catalogSearchQueryProvider.notifier).setSearch('');
    });
  }

  void _handleInventoryVisibilityTick() {
    if (!mounted) return;
    final visible = ScreenTourManager.isContextVisible(
      context,
      screenKey: ScreenTourManager.inventoryKey,
    );
    if (!visible) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
        ScreenTourManager.nextGeneration();
      }
      if (ScreenTourManager.activeScreenKey == ScreenTourManager.inventoryKey ||
          ScreenTourManager.controller.hostContext == context) {
        ScreenTourManager.dismissActiveTour();
      }
    } else if (!_spotlightCheckScheduled) {
      final hasBusiness = ref.read(businessProvider).activeBusinessId != null;
      final assetsAsync = ref.read(inventoryListProvider);
      final productsAsync = ref.read(productsProvider);
      final isInitialLoading =
          (assetsAsync.isLoading && !assetsAsync.hasValue) &&
          (productsAsync.isLoading && !productsAsync.hasValue);
      _maybeScheduleInventorySpotlightTour(
        hasBusiness: hasBusiness,
        isInitialLoading: isInitialLoading,
      );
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
      if (ScreenTourManager.activeScreenKey == ScreenTourManager.inventoryKey ||
          ScreenTourManager.controller.hostContext == context) {
        ScreenTourManager.dismissActiveTour();
      }
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleInventoryVisibilityTick();
      });
    }
  }

  @override
  void dispose() {
    ScreenTourManager.removeVisibilityListener(_handleInventoryVisibilityTick);
    _spotlightSettleTimer?.cancel();
    if (ScreenTourManager.activeScreenKey == ScreenTourManager.inventoryKey ||
        ScreenTourManager.controller.hostContext == context) {
      ScreenTourManager.dismissActiveTour();
    }
    _searchDebouncer.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<SpotlightTourStep> _buildInventorySpotlightTourSteps() {
    return [
      SpotlightTourStep(
        targetKey: _emptyStepsStripSpotlightKey,
        candidateKeys: [_populatedModelConceptSpotlightKey],
        title: 'Bedakan Model & Unit Fisik',
        description:
            'Model menyimpan nama barang & paket tarif sewa, sedangkan Unit adalah stok fisik nyata lengkap dengan kode stiker atau plat nomor.',
      ),
      SpotlightTourStep(
        targetKey: _emptyImportSpotlightKey,
        candidateKeys: [_populatedImportSpotlightKey],
        title: 'Impor Sekaligus dari WA & Excel',
        description:
            'Punya daftar stok di catatan WhatsApp atau file Excel? Tempel teks atau unggah spreadsheet untuk memasukkan puluhan unit dalam 30 detik.',
      ),
      SpotlightTourStep(
        targetKey: _emptyAddModelSpotlightKey,
        candidateKeys: [_populatedAddModelSpotlightKey],
        title: 'Tambah Barang Secara Manual',
        description:
            'Buat model barang baru satu per satu, atur tarif per jam atau harian, lalu daftarkan unit fisiknya secara manual.',
      ),
    ];
  }

  void _startInventorySpotlightTour({bool force = false, int? expectedGen}) {
    if (!mounted) return;
    if (force) {
      ScreenTourManager.startTour(
        context,
        screenKey: ScreenTourManager.inventoryKey,
        steps: _buildInventorySpotlightTourSteps(),
        force: true,
      );
      return;
    }
    ScreenTourManager.maybeStartTour(
      context,
      screenKey: ScreenTourManager.inventoryKey,
      expectedGenerationId: expectedGen,
      steps: _buildInventorySpotlightTourSteps(),
    ).then((started) async {
      if (!started && mounted) {
        final seen =
            await ScreenTourManager.hasSeenTour(ScreenTourManager.inventoryKey);
        if (!seen) {
          _spotlightCheckScheduled = false;
        }
      }
    });
  }

  void _maybeScheduleInventorySpotlightTour({
    required bool hasBusiness,
    required bool isInitialLoading,
  }) {
    if (!ScreenTourManager.isContextVisible(
      context,
      screenKey: ScreenTourManager.inventoryKey,
    )) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
      }
      return;
    }
    if (_spotlightCheckScheduled || !hasBusiness || isInitialLoading) return;

    _spotlightCheckScheduled = true;
    final scheduledGen = ScreenTourManager.tourGenerationId;
    _spotlightSettleTimer?.cancel();
    _spotlightSettleTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      if (scheduledGen != ScreenTourManager.tourGenerationId ||
          !ScreenTourManager.isContextVisible(
            context,
            screenKey: ScreenTourManager.inventoryKey,
          )) {
        _spotlightCheckScheduled = false;
        return;
      }
      _startInventorySpotlightTour(force: false, expectedGen: scheduledGen);
    });
  }

  void _onSearchChanged(String val) {
    final isTestEnvironment =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    _searchDebouncer.run(
      val,
      (trimmed, _) {
        if (!mounted) return;
        _resetAssetPagination();
        setState(() => _searchQuery = trimmed);
        ref.read(assetSearchQueryProvider.notifier).setSearch(trimmed);
        ref.read(catalogSearchQueryProvider.notifier).setSearch(trimmed);
      },
      immediate: isTestEnvironment,
    );
  }

  void _refreshAll() {
    _searchDebouncer.cancelPending();
    _resetAssetPagination();
    ref.invalidate(inventoryListProvider);
    ref.invalidate(productsProvider);
    ref.invalidate(categoriesProvider);
    ref.invalidate(catalogModelsProvider);
    ref.invalidate(allCatalogModelsProvider);
    ref.invalidate(dashboardKpiProvider);
  }

  void _clearSearch() {
    _searchController.clear();
    _searchDebouncer.cancelPending();
    _resetAssetPagination();
    setState(() => _searchQuery = '');
    ref.read(assetSearchQueryProvider.notifier).setSearch('');
    ref.read(catalogSearchQueryProvider.notifier).setSearch('');
  }

  void _resetAllFilters() {
    ref.read(selectedAssetStatusFilterProvider.notifier).setFilter(null);
    ref.read(selectedAssetCategoryFilterProvider.notifier).setFilter(null);
  }

  @override
  Widget build(BuildContext context) {
    final bizState = ref.watch(businessProvider);
    final hasBusiness = bizState.activeBusinessId != null;
    final canManageCatalog =
        bizState.isCurrentUserOwner || bizState.currentUserRole == 'admin';

    final statusFilter = ref.watch(selectedAssetStatusFilterProvider);
    final categoryFilter = ref.watch(selectedAssetCategoryFilterProvider);

    final categoriesAsync = ref.watch(categoriesProvider);
    final assetsAsync = ref.watch(inventoryListProvider);
    final productsAsync = ref.watch(productsProvider);

    final products = productsAsync.value ?? const <Map<String, dynamic>>[];
    final rawAssets = assetsAsync.value ?? const <Map<String, dynamic>>[];
    final hasAnyItems =
        products.isNotEmpty || rawAssets.isNotEmpty || _extraAssets.isNotEmpty;
    final hasAnySearchOrFilter =
        _searchQuery.trim().isNotEmpty ||
        statusFilter != null ||
        categoryFilter != null;
    final isEmptyState = !hasAnyItems && !hasAnySearchOrFilter;
    final bool isInitialLoading =
        (assetsAsync.isLoading && !assetsAsync.hasValue) &&
        (productsAsync.isLoading && !productsAsync.hasValue);

    _maybeScheduleInventorySpotlightTour(
      hasBusiness: hasBusiness,
      isInitialLoading: isInitialLoading,
    );

    ref.listen<(int?, int?, bool)>(
      businessProvider.select(
        (s) => (s.activeBusinessId, s.activeBranchId, s.isConsolidated),
      ),
      (prev, next) {
        if (prev != next) {
          _searchDebouncer.cancelPending();
          setState(_resetAssetPagination);
        }
      },
    );
    ref.listen<AsyncValue<List<Map<String, dynamic>>>>(
      inventoryListProvider,
      (previous, next) {
        if (!next.isLoading && (previous?.isLoading ?? false)) {
          setState(_resetAssetPagination);
        }
      },
    );

    final isTablet = context.isTablet;
    final showBranchChip =
        bizState.isConsolidated || bizState.activeBranches.length > 1;
    final tabletBranchLabel = bizState.isConsolidated
        ? 'Semua Cabang'
        : (bizState.resolvedBranchName.isNotEmpty
            ? formatReportBranchName(bizState.resolvedBranchName)
            : 'Pilih Cabang');

    final isWide = context.isWide;
    final deduplicatedAssets = hasBusiness
        ? _deduplicateAssets([
            ...(assetsAsync.hasError
                ? const <Map<String, dynamic>>[]
                : (assetsAsync.value ?? const <Map<String, dynamic>>[])),
            ..._extraAssets,
          ])
        : const <Map<String, dynamic>>[];
    final allGroups = hasBusiness
        ? _buildModelAssetGroups(
            productsAsync.hasError
                ? const <Map<String, dynamic>>[]
                : (productsAsync.value ?? const <Map<String, dynamic>>[]),
            deduplicatedAssets,
          )
        : const <InventoryModelAssetGroup>[];
    final showTabletSubtitle =
        isWide && !isEmptyState && !isInitialLoading && allGroups.isNotEmpty;
    final showMobileSubtitle =
        !isWide && !isEmptyState && !isInitialLoading && allGroups.isNotEmpty;
    final Widget appBarUtilityActions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ScreenTourManager.buildHelpActionButton(
          key: const Key('inventory_tour_help_button'),
          tooltip: 'Panduan Daftar Aset',
          onPressed: () => _startInventorySpotlightTour(force: true),
        ),
        if (canManageCatalog || bizState.hasMultipleBranches)
          PopupMenuButton<String>(
            key: const Key('inventory_overflow_menu_button'),
            tooltip: 'Menu Lainnya',
            icon: const Icon(
              Icons.more_horiz_rounded,
              size: 20,
              color: AppColors.inkPrimary,
            ),
            color: AppColors.canvas,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
              side: const BorderSide(color: AppColors.hairlineBorder),
            ),
            onSelected: (value) {
              if (value == 'transfers') {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const TransfersScreen()),
                );
              } else if (value == 'trash') {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const TrashScreen()),
                );
              }
            },
            itemBuilder: (_) => [
              if (bizState.hasMultipleBranches)
                const PopupMenuItem<String>(
                  value: 'transfers',
                  key: Key('inventory_menu_transfers'),
                  child: Row(
                    children: [
                      Icon(
                        Icons.swap_horiz_rounded,
                        size: 18,
                        color: AppColors.inkPrimary,
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Mutasi Unit',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              if (canManageCatalog)
                const PopupMenuItem<String>(
                  value: 'trash',
                  key: Key('inventory_menu_trash'),
                  child: Row(
                    children: [
                      Icon(
                        Icons.restore_from_trash_outlined,
                        size: 18,
                        color: AppColors.inkPrimary,
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Sampah & Pemulihan',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: hasBusiness
          ? AppBar(
              backgroundColor: Colors.white,
              elevation: 0,
              scrolledUnderElevation: 0,
              surfaceTintColor: Colors.transparent,
              centerTitle: false,
              automaticallyImplyLeading: false,
              titleSpacing: isTablet ? 28 : 16,
              toolbarHeight: showTabletSubtitle
                  ? 74
                  : (isWide ? 62 : (showMobileSubtitle ? 60 : 56)),
              bottom: !isWide
                  ? const PreferredSize(
                      preferredSize: Size.fromHeight(1),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: Color(0xFFF1F5F9),
                      ),
                    )
                  : null,
              title: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                isWide ? 'Inventaris' : 'Daftar Aset',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: isWide
                                      ? FontWeight.w600
                                      : FontWeight.w700,
                                  fontSize: isWide ? 20 : 19,
                                  color: const Color(0xFF0F172A),
                                  letterSpacing: isWide ? -0.35 : -0.4,
                                ),
                              ),
                            ),
                            if (isTablet && showBranchChip) ...[
                              const SizedBox(width: 10),
                              Material(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => BusinessSelectorSheet.show(context),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: AppColors.hairlineBorder,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.storefront_outlined,
                                          size: 14,
                                          color: AppColors.inkSecondary,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          tabletBranchLabel,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.inkSecondary,
                                          ),
                                        ),
                                        const SizedBox(width: 3),
                                        const Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 15,
                                          color: AppColors.inkMuted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (showTabletSubtitle) ...[
                          const SizedBox(height: 3),
                          Text(
                            '${allGroups.length} model katalog • ${deduplicatedAssets.length} unit fisik terdaftar',
                            key: const Key('inventory_tablet_subtitle'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: AppColors.inkMuted,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ] else if (showMobileSubtitle) ...[
                          const SizedBox(height: 1),
                          Text(
                            '${allGroups.length} model • ${deduplicatedAssets.length} unit fisik',
                            key: const Key('inventory_mobile_subtitle'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w400,
                              color: AppColors.inkMuted,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isWide)
                    Expanded(
                      flex: 1,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              appBarUtilityActions,
                              if (bizState.canRegisterUnits && !isEmptyState) ...[
                                const SizedBox(width: 4),
                                SizedBox(
                                  key: _populatedImportSpotlightKey,
                                  height: 38,
                                  child: OutlinedButton.icon(
                                    key: const Key('inventory_import_button'),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: const Color(0xFF0F172A),
                                      elevation: 0,
                                      side: const BorderSide(
                                        color: Color(0xFFE2E8F0),
                                        width: 1,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    onPressed: () =>
                                        _openBulkImportScreen(context),
                                    icon: const Icon(
                                      Icons.upload_file_outlined,
                                      size: 16,
                                      color: Color(0xFF0F172A),
                                    ),
                                    label: const Text(
                                      'Import Massal',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                                if (canManageCatalog) ...[
                                  const SizedBox(width: 10),
                                  SizedBox(
                                    key: _populatedAddModelSpotlightKey,
                                    height: 38,
                                    child: ElevatedButton.icon(
                                      key: const Key(
                                        'inventory_add_model_button',
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.accent,
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 15,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            AppRadius.control,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          _openAddProductSheet(context),
                                      icon: const Icon(
                                        Icons.add_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Tambah Model',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    appBarUtilityActions,
                ],
              ),
            )
          : null,
      body: !hasBusiness
          ? const InventoryNoBusinessView()
          : Column(
              children: [
                if (!isTablet && showBranchChip)
                  InventoryBranchBar(bizState: bizState),
                if (!isWide && bizState.canRegisterUnits && !isEmptyState)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      (!isTablet && showBranchChip) ? 2 : 10,
                      20,
                      10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            key: _populatedImportSpotlightKey,
                            height: 40,
                            child: OutlinedButton.icon(
                              key: const Key('inventory_import_button'),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: const Color(0xFF0F172A),
                                elevation: 0,
                                side: const BorderSide(
                                  color: Color(0xFFE2E8F0),
                                  width: 1,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () => _openBulkImportScreen(context),
                              icon: const Icon(
                                Icons.upload_file_outlined,
                                size: 15,
                                color: Color(0xFF0F172A),
                              ),
                              label: const Text(
                                'Import Massal',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (canManageCatalog) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              key: _populatedAddModelSpotlightKey,
                              height: 40,
                              child: ElevatedButton.icon(
                                key: const Key('inventory_add_model_button'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.accent,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: () => _openAddProductSheet(context),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text(
                                  'Tambah Model',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (!bizState.canRegisterUnits)
                  const InventoryOwnerOnlyPolicyBanner(),
                Expanded(
                  child: _buildUnifiedBody(
                    context: context,
                    bizState: bizState,
                    statusFilter: statusFilter,
                    categoryFilter: categoryFilter,
                    categoriesAsync: categoriesAsync,
                    assetsAsync: assetsAsync,
                    productsAsync: productsAsync,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildUnifiedBody({
    required BuildContext context,
    required BusinessState bizState,
    required String? statusFilter,
    required int? categoryFilter,
    required AsyncValue<List<Map<String, dynamic>>> categoriesAsync,
    required AsyncValue<List<Map<String, dynamic>>> assetsAsync,
    required AsyncValue<List<Map<String, dynamic>>> productsAsync,
  }) {
    final bool isInitialLoading =
        assetsAsync.isReloading ||
        productsAsync.isReloading ||
        ((assetsAsync.isLoading && !assetsAsync.hasValue) &&
            (productsAsync.isLoading && !productsAsync.hasValue));
    if (isInitialLoading) {
      return const PhysicalUnitsTabSkeleton(count: 5);
    }

    final products = productsAsync.hasError
        ? const <Map<String, dynamic>>[]
        : (productsAsync.value ?? const <Map<String, dynamic>>[]);
    final rawAssets = assetsAsync.hasError
        ? const <Map<String, dynamic>>[]
        : (assetsAsync.value ?? const <Map<String, dynamic>>[]);

    if (assetsAsync.hasError && !assetsAsync.isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: AppColors.danger,
              ),
              const SizedBox(height: 12),
              Text(
                'Gagal memuat inventaris: ${assetsAsync.error}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF475569)),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _refreshAll,
                child: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    final deduplicatedAssets = _deduplicateAssets([
      ...rawAssets,
      ..._extraAssets,
    ]);
    final allGroups = _buildModelAssetGroups(products, deduplicatedAssets);
    final hasAnySearchOrFilter =
        _searchQuery.trim().isNotEmpty ||
        statusFilter != null ||
        categoryFilter != null;

    if (allGroups.isEmpty && !hasAnySearchOrFilter) {
      return InventoryOnboardingEmptyState(
        hasModels: false,
        canRegisterUnits: bizState.canRegisterUnits,
        onCreateModel: () => _openAddProductSheet(context),
        onOpenBulkImport: () => _openBulkImportScreen(context),
        onRefresh: () async => _refreshAll(),
        stepsStripSpotlightKey: _emptyStepsStripSpotlightKey,
        addModelSpotlightKey: _emptyAddModelSpotlightKey,
        importSpotlightKey: _emptyImportSpotlightKey,
      );
    }

    final filteredGroups = _filterModelAssetGroups(
      allGroups,
      searchQuery: _searchQuery,
      statusFilter: statusFilter,
      categoryFilter: categoryFilter,
    );

    final categories = _resolveCategories(categoriesAsync, allGroups);
    final useTabletToolbar = context.isWide;

    int totalUnitsCount = 0;
    int readyUnitsCount = 0;
    int rentedUnitsCount = 0;
    int maintenanceUnitsCount = 0;
    for (final a in deduplicatedAssets) {
      totalUnitsCount++;
      final st = (a['status'] ?? '').toString().toLowerCase();
      if (st == 'ready' || st == 'available') {
        readyUnitsCount++;
      } else if (st == 'rented' || st == 'booked' || st == 'reserved') {
        rentedUnitsCount++;
      } else if (st == 'maintenance' || st == 'quarantine') {
        maintenanceUnitsCount++;
      }
    }

    return Column(
      children: [
        KeyedSubtree(
          key: _populatedModelConceptSpotlightKey,
          child: InventoryTabletFilterToolbar(
            isCompact: !useTabletToolbar,
            searchController: _searchController,
            activeStatusFilter: statusFilter,
            activeCategoryId: categoryFilter,
            categories: categories,
            totalUnits: totalUnitsCount,
            readyUnits: readyUnitsCount,
            rentedUnits: rentedUnitsCount,
            maintenanceUnits: maintenanceUnitsCount,
            onSearchChanged: _onSearchChanged,
            onClearSearch: _clearSearch,
            onSelectStatus: (st) => ref
                .read(selectedAssetStatusFilterProvider.notifier)
                .setFilter(st),
            onSelectCategory: (catId) => ref
                .read(selectedAssetCategoryFilterProvider.notifier)
                .setFilter(catId),
            onOpenFilterModal: () => _openFilterModal(context),
          ),
        ),
        Expanded(
          child: _buildGroupsContent(
            context: context,
            bizState: bizState,
            filteredGroups: filteredGroups,
            hasSearch: _searchQuery.trim().isNotEmpty,
            hasFilter: statusFilter != null || categoryFilter != null,
            hasActiveStatusOrSearch:
                _searchQuery.trim().isNotEmpty || statusFilter != null,
          ),
        ),
      ],
    );
  }

  List<Map<String, dynamic>> _deduplicateAssets(
    List<Map<String, dynamic>> source,
  ) {
    final seenIds = <dynamic>{};
    final result = <Map<String, dynamic>>[];
    for (final asset in source) {
      final id = asset['id'];
      if (id == null || seenIds.add(id)) {
        result.add(asset);
      }
    }
    return result;
  }

  List<InventoryModelAssetGroup> _buildModelAssetGroups(
    List<Map<String, dynamic>> products,
    List<Map<String, dynamic>> assets,
  ) {
    final Map<String, Map<String, dynamic>> modelByKey = {};
    final Map<String, List<Map<String, dynamic>>> unitsByKey = {};
    final List<String> orderedKeys = [];

    String keyForModelId(dynamic id, [String? fallbackName]) {
      if (id != null) return 'model_$id';
      return 'orphan_${(fallbackName ?? 'item').trim().toLowerCase()}';
    }

    final sortedAssets = sortAssetsNewestFirst(assets);
    for (final asset in sortedAssets) {
      final rawModel = asset['model'];
      final embeddedModel = rawModel is Map
          ? Map<String, dynamic>.from(rawModel)
          : null;
      final modelId = asset['model_id'] ?? embeddedModel?['id'];
      final key = keyForModelId(
        modelId,
        embeddedModel?['name']?.toString() ?? asset['asset_code']?.toString(),
      );

      if (!modelByKey.containsKey(key)) {
        orderedKeys.add(key);
        modelByKey[key] = embeddedModel ??
            <String, dynamic>{
              'id': modelId,
              'name': asset['model_name']?.toString() ?? 'Jenis / Model Barang',
            };
      }
      unitsByKey.putIfAbsent(key, () => []).add(asset);
    }

    for (final product in products) {
      final key = keyForModelId(product['id'], product['name']?.toString());
      if (!modelByKey.containsKey(key)) {
        orderedKeys.add(key);
      }
      modelByKey[key] = Map<String, dynamic>.from(product);
      unitsByKey.putIfAbsent(key, () => []);
    }

    return orderedKeys.map((key) {
      final model = modelByKey[key]!;
      final units = unitsByKey[key] ?? const <Map<String, dynamic>>[];
      final computedReady = units
          .where((u) => (u['status']?.toString().toLowerCase() ?? '') == 'ready')
          .length;
      final rawTotal =
          num.tryParse('${model['assets_count'] ?? ''}')?.toInt();
      final rawReady =
          num.tryParse('${model['ready_units_count'] ?? ''}')?.toInt();

      final totalCount = units.isNotEmpty
          ? (rawTotal != null && rawTotal >= units.length
                ? rawTotal
                : units.length)
          : (rawTotal ?? 0);
      final readyCount = units.isNotEmpty
          ? (rawTotal != null && rawTotal >= units.length && rawReady != null
                ? rawReady
                : computedReady)
          : (rawReady ?? 0);

      return InventoryModelAssetGroup(
        groupKey: key,
        model: model,
        allUnits: units,
        visibleUnits: units,
        readyCount: readyCount,
        totalCount: totalCount,
      );
    // Archived models stay for history; /products hides them, so never resurrect one from its retired units.
    }).where((group) => parseBoolFlag(group.model['is_active'], defaultValue: true)).toList();
  }

  List<InventoryModelAssetGroup> _filterModelAssetGroups(
    List<InventoryModelAssetGroup> groups, {
    required String searchQuery,
    required String? statusFilter,
    required int? categoryFilter,
  }) {
    final q = searchQuery.trim().toLowerCase();

    return groups.map((group) {
      final model = group.model;
      final rawCat = model['category'];
      final catId = rawCat is Map
          ? int.tryParse('${rawCat['id'] ?? ''}')
          : int.tryParse('${model['category_id'] ?? ''}');

      final matchesCategory = categoryFilter == null ||
          catId == categoryFilter ||
          group.allUnits.any((u) {
            final uModel = u['model'];
            final uCat = uModel is Map ? uModel['category'] : null;
            final uCatId = uCat is Map ? int.tryParse('${uCat['id'] ?? ''}') : null;
            return uCatId == categoryFilter;
          });
      if (!matchesCategory) return null;

      final bool modelMatchesQuery = q.isEmpty || _modelMatchesQuery(model, q);

      final List<Map<String, dynamic>> filteredUnits = group.allUnits.where((u) {
        if (statusFilter != null &&
            (u['status']?.toString().toLowerCase() ?? '') !=
                statusFilter.toLowerCase()) {
          return false;
        }
        if (q.isNotEmpty && !modelMatchesQuery && !_unitMatchesQuery(u, q)) {
          return false;
        }
        return true;
      }).toList();

      if (statusFilter != null && filteredUnits.isEmpty) {
        return null;
      }
      if (q.isNotEmpty && !modelMatchesQuery && filteredUnits.isEmpty) {
        return null;
      }

      return InventoryModelAssetGroup(
        groupKey: group.groupKey,
        model: group.model,
        allUnits: group.allUnits,
        visibleUnits: filteredUnits,
        readyCount: group.readyCount,
        totalCount: group.totalCount,
      );
    }).whereType<InventoryModelAssetGroup>().toList();
  }

  bool _modelMatchesQuery(Map<String, dynamic> model, String q) {
    final rawCat = model['category'];
    final catName = rawCat is Map ? (rawCat['name']?.toString() ?? '') : '';
    final fields = [
      model['name']?.toString() ?? '',
      model['brand']?.toString() ?? '',
      catName,
      model['color']?.toString() ?? '',
      model['storage_capacity']?.toString() ?? '',
    ];
    return fields.any((f) => f.toLowerCase().contains(q));
  }

  bool _unitMatchesQuery(Map<String, dynamic> unit, String q) {
    final rawAff = unit['affiliate'] ?? unit['branch'];
    final branchName = rawAff is Map ? (rawAff['name']?.toString() ?? '') : '';
    final fields = [
      unit['asset_code']?.toString() ?? '',
      unit['serial_number']?.toString() ?? '',
      unit['imei_1']?.toString() ?? '',
      unit['notes']?.toString() ?? '',
      unit['status']?.toString() ?? '',
      branchName,
    ];
    return fields.any((f) => f.toLowerCase().contains(q));
  }

  List<Map<String, dynamic>> _resolveCategories(
    AsyncValue<List<Map<String, dynamic>>> categoriesAsync,
    List<InventoryModelAssetGroup> groups,
  ) {
    final fromProvider = categoriesAsync.value;
    if (fromProvider != null && fromProvider.isNotEmpty) {
      return fromProvider;
    }
    final seen = <int>{};
    final derived = <Map<String, dynamic>>[];
    for (final group in groups) {
      final rawCat = group.model['category'];
      if (rawCat is Map) {
        final id = int.tryParse('${rawCat['id'] ?? ''}');
        final name = rawCat['name']?.toString().trim() ?? '';
        if (id != null && name.isNotEmpty && seen.add(id)) {
          derived.add({'id': id, 'name': name});
        }
      }
    }
    return derived;
  }

  Widget _buildGroupsContent({
    required BuildContext context,
    required BusinessState bizState,
    required List<InventoryModelAssetGroup> filteredGroups,
    required bool hasSearch,
    required bool hasFilter,
    required bool hasActiveStatusOrSearch,
  }) {
    if (filteredGroups.isEmpty) {
      if (hasSearch) {
        return InventorySearchEmptyState(
          searchQuery: _searchQuery,
          onRefresh: () async => _refreshAll(),
          onClearSearch: _clearSearch,
        );
      }
      if (hasFilter) {
        return InventoryFilterEmptyState(
          onRefresh: () async => _refreshAll(),
          onResetFilters: _resetAllFilters,
        );
      }
    }

    final bool separateZeroUnitCatalog =
        !bizState.isConsolidated &&
        bizState.activeBranches.length > 1 &&
        !hasActiveStatusOrSearch;
    final List<InventoryModelAssetGroup> branchStockGroups =
        separateZeroUnitCatalog
            ? filteredGroups.where((g) => g.totalCount > 0).toList()
            : filteredGroups;
    final List<InventoryModelAssetGroup> zeroUnitCatalogGroups =
        separateZeroUnitCatalog
            ? filteredGroups.where((g) => g.totalCount == 0).toList()
            : const <InventoryModelAssetGroup>[];

    final isWide = context.isWide;
    final isTablet = context.isTablet;

    Widget buildModelCard(InventoryModelAssetGroup group) {
      final isExpanded = _expandedModelKeys.contains(group.groupKey);
      final cardModelId = int.tryParse(group.model['id']?.toString() ?? '');
      return InventoryModelCard(
        bizState: bizState,
        group: group,
        isTabletLayout: isWide,
        isExpanded: isExpanded,
        forceExpandAll: hasActiveStatusOrSearch,
        onLoadUnits: (modelId) {
          if (modelId != null) _loadUnitsForModel(modelId);
        },
        isLoadingUnits:
            cardModelId != null && _loadingModelUnits.contains(cardModelId),
        onToggleExpand: () => setState(() {
          if (isExpanded) {
            _expandedModelKeys.remove(group.groupKey);
          } else {
            _expandedModelKeys.add(group.groupKey);
          }
        }),
        onEditProduct: (p) => _openEditProductSheet(context, p),
        onDeleteProduct: (p) => _confirmDeleteProduct(context, p),
        onAddUnit: (modelId) =>
            _openAddAssetSheet(context, initialModelId: modelId),
        onEditUnit: (u) => _openEditAssetSheet(context, u),
        onDeleteUnit: (u) => _confirmDeleteFromCard(context, u),
        onApproveUnit: (u) => _approvePendingUnit(context, u),
        onRejectUnit: (u) => _rejectPendingUnit(context, u),
      );
    }

    final bool showEmptyBranchCard =
        separateZeroUnitCatalog && branchStockGroups.isEmpty;
    final bool showCatalogSection = zeroUnitCatalogGroups.isNotEmpty;

    final hasDock = ResponsiveNavigationScope.hasBottomDockOf(context);
    final int stockRowCount = isWide
        ? (branchStockGroups.length + 1) ~/ 2
        : branchStockGroups.length;
    final int zeroRowCount = (showCatalogSection && _isZeroUnitCatalogExpanded)
        ? (isWide
            ? (zeroUnitCatalogGroups.length + 1) ~/ 2
            : zeroUnitCatalogGroups.length)
        : 0;

    // Build lazily per row so 500+ models virtualize cleanly even in 2-col tablet grid.
    Widget buildGridRow(List<InventoryModelAssetGroup> list, int rowIdx) {
      if (!isWide) return buildModelCard(list[rowIdx]);
      final firstIdx = rowIdx * 2;
      final secondIdx = firstIdx + 1;
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: buildModelCard(list[firstIdx])),
              const SizedBox(width: 16),
              Expanded(
                child: secondIdx < list.length
                    ? buildModelCard(list[secondIdx])
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }

    final int emptyBranchOffset = showEmptyBranchCard ? 1 : 0;
    final int catalogHeaderOffset = emptyBranchOffset + stockRowCount;
    final int zeroRowsOffset = catalogHeaderOffset + (showCatalogSection ? 1 : 0);
    final int loaderOffset = zeroRowsOffset + zeroRowCount;
    final int totalRows = loaderOffset + (_isLoadingMoreAssets ? 1 : 0);

    return RefreshIndicator(
      onRefresh: () async => _refreshAll(),
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          isTablet ? 28 : 20,
          4,
          isTablet ? 28 : 20,
          hasDock ? 96 : 28,
        ),
        itemCount: totalRows,
        itemBuilder: (context, index) {
          if (showEmptyBranchCard && index == 0) {
            return _buildEmptyBranchCard(context, bizState);
          }
          if (index < catalogHeaderOffset) {
            return buildGridRow(branchStockGroups, index - emptyBranchOffset);
          }
          if (showCatalogSection && index == catalogHeaderOffset) {
            return _buildZeroUnitCatalogHeader(zeroUnitCatalogGroups.length);
          }
          if (index < loaderOffset) {
            return buildGridRow(zeroUnitCatalogGroups, index - zeroRowsOffset);
          }
          return const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyBranchCard(BuildContext context, BusinessState bizState) {
    final branchLabel = bizState.resolvedBranchName.isNotEmpty
        ? formatReportBranchName(bizState.resolvedBranchName)
        : 'cabang ini';

    return Container(
      key: const Key('inventory_empty_branch_card'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.hairlineBorder, width: 1),
      ),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.canvas,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.hairlineBorder, width: 1),
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              size: 22,
              color: AppColors.inkMuted,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Belum ada unit terdaftar di $branchLabel',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.inkPrimary,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tambahkan unit fisik dari katalog model usaha di bawah atau impor daftar stok untuk cabang ini.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: AppColors.inkSecondary,
            ),
          ),
          if (bizState.canRegisterUnits) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 40,
              child: ElevatedButton(
                key: const Key('inventory_empty_branch_add_unit_btn'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.canvas,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                  ),
                ),
                onPressed: () => _openAddAssetSheet(context),
                child: const Text(
                  '+ Tambah Unit',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildZeroUnitCatalogHeader(int count) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: InkWell(
          key: const Key('inventory_zero_unit_catalog_toggle'),
          onTap: () => setState(
            () => _isZeroUnitCatalogExpanded = !_isZeroUnitCatalogExpanded,
          ),
          borderRadius: BorderRadius.circular(AppRadius.card),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(color: AppColors.hairlineBorder, width: 1),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.layers_outlined,
                  size: 18,
                  color: AppColors.inkMuted,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Katalog Model Usaha (Belum ada unit di cabang ini)',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkPrimary,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.canvas,
                    borderRadius: BorderRadius.circular(AppRadius.badge),
                    border: Border.all(
                      color: AppColors.hairlineBorder,
                      width: 1,
                    ),
                  ),
                  child: Text(
                    '$count model',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSecondary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _isZeroUnitCatalogExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: AppColors.inkMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _approvePendingUnit(
    BuildContext context,
    Map<String, dynamic> unit,
  ) async {
    final unitId = (unit['id'] as num?)?.toInt();
    if (unitId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(assetRepositoryProvider).approveAsset(
        unitId,
        branchId: _resolveUnitBranchId(unit),
      );
      if (!mounted) return;
      _refreshAll();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Unit baru disetujui dan kini berstatus Siap Sewa.'),
          backgroundColor: Color(0xFF0F172A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Gagal menyetujui unit baru.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _rejectPendingUnit(
    BuildContext context,
    Map<String, dynamic> unit,
  ) async {
    final unitId = (unit['id'] as num?)?.toInt();
    if (unitId == null) return;
    final assetCode = unit['asset_code']?.toString() ?? '-';
    var reasonDraft = '';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Tolak Pengajuan Unit',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tolak pengajuan pendaftaran unit "$assetCode"?',
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF475569),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('reject_unit_reason_field'),
              onChanged: (val) => reasonDraft = val,
              maxLines: 2,
              decoration: airyAssetInputDecoration(
                hintText: 'Alasan penolakan (opsional)...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text(
              'Batal',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            key: const Key('confirm_reject_unit_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Tolak Unit'),
          ),
        ],
      ),
    );

    final reason = reasonDraft.trim();
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(assetRepositoryProvider).rejectAsset(
        unitId,
        reason: reason.isNotEmpty ? reason : null,
        branchId: _resolveUnitBranchId(unit),
      );
      _refreshAll();
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Pengajuan unit berhasil ditolak.'),
          backgroundColor: Color(0xFF0F172A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Gagal menolak pengajuan unit.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  void _openFilterModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => const FilterAsetBottomSheet(),
    );
  }

  Future<void> _openBulkImportScreen(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<Map<String, dynamic>>(
        builder: (ctx) => BulkInventoryImportScreen(onSuccess: _refreshAll),
      ),
    );
  }

  Future<void> _openAddProductSheet(BuildContext context) async {
    final createdProduct = await AddProductSheet.show(
      context,
      onSuccess: _refreshAll,
    );

    if (createdProduct != null && context.mounted) {
      _showChainedUnitRegistrationPrompt(context, createdProduct);
    }
  }

  void _showChainedUnitRegistrationPrompt(
    BuildContext context,
    Map<String, dynamic> model,
  ) {
    final modelId = (model['id'] as num?)?.toInt();
    InventoryScreen.showModelCreatedBottomSheet(
      context,
      model: model,
      onRegisterUnit: () {
        _openAddAssetSheet(context, initialModelId: modelId);
      },
    );
  }

  void _openEditProductSheet(
    BuildContext context,
    Map<String, dynamic> product,
  ) {
    AddProductSheet.show(
      context,
      initialProduct: product,
      onSuccess: _refreshAll,
    );
  }

  void _openAddAssetSheet(BuildContext context, {int? initialModelId}) {
    final sheet = AddAssetSheet(
      initialModelId: initialModelId,
      onSuccess: _refreshAll,
    );
    if (context.isWide) {
      _showTabletUnitDialog(context, child: sheet);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => sheet,
    );
  }

  void _openEditAssetSheet(BuildContext context, Map<String, dynamic> asset) {
    final sheet = EditAssetSheet(asset: asset, onSuccess: _refreshAll);
    if (context.isWide) {
      _showTabletUnitDialog(context, child: sheet);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => sheet,
    );
  }

  void _showTabletUnitDialog(BuildContext context, {required Widget child}) {
    final size = MediaQuery.sizeOf(context);
    final dialogWidth = (size.width - 40).clamp(320.0, 540.0);
    final maxHeight = size.height * 0.9;
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.hairlineBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: dialogWidth,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: child,
          ),
        ),
      ),
    );
  }

  void _confirmDeleteProduct(
    BuildContext context,
    Map<String, dynamic> product,
  ) {
    final modelId = int.tryParse(product['id']?.toString() ?? '');
    if (modelId == null) return;
    final modelName = product['name']?.toString() ?? 'Model ini';

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.delete_outline_rounded,
              color: AppColors.warning,
              size: 24,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Pindahkan ke Sampah?',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Pindahkan model "$modelName" ke Sampah?\n\n'
          'Item dapat dipulihkan kapan saja dari menu Sampah. Riwayat transaksi & laporan tetap aman.\n\n'
          'Model tidak dapat dipindahkan selama masih memiliki unit aktif atau booking berjalan.',
          style: const TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text(
              'Batal',
              style: TextStyle(color: AppColors.inkMuted),
            ),
          ),
          ElevatedButton(
            key: const Key('confirm_delete_model_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.warning,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              if (!context.mounted) return;
              final messenger = ScaffoldMessenger.of(context);
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );
              try {
                final repo = container.read(assetRepositoryProvider);
                final res = await repo.deleteProduct(modelId);
                if (!mounted) return;
                RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
                  container,
                );
                _refreshAll();
                final msg =
                    res['message']?.toString() ??
                    'Model dipindahkan ke Sampah.';
                showTrashedUndoSnackBar(
                  messenger: messenger,
                  container: container,
                  message: msg,
                  type: 'models',
                  id: modelId,
                  onRestored: () {
                    if (mounted) _refreshAll();
                  },
                );
              } catch (e) {
                if (!mounted) return;
                final base = ApiClient.extractErrorMessage(
                  e,
                  fallback: 'Gagal memindahkan model ke Sampah.',
                );
                final msg = ApiClient.extractErrorCode(e) == 'MODEL_HAS_UNITS'
                    ? '$base\nUnit mungkin berada di cabang lain. Buka "Semua Cabang" untuk melihat dan memindahkannya terlebih dahulu.'
                    : base;
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: AppColors.danger,
                  ),
                );
              }
            },
            child: const Text('Pindahkan ke Sampah'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteFromCard(
    BuildContext context,
    Map<String, dynamic> asset,
  ) {
    final assetCode = asset['asset_code']?.toString() ?? '-';
    final assetId = asset['id'] as int;
    final unitBranchId = _resolveUnitBranchId(asset);

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.delete_outline_rounded,
              color: AppColors.warning,
              size: 24,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Pindahkan Unit ke Sampah?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'Pindahkan unit "$assetCode" ke Sampah?\n\n'
          'Item dapat dipulihkan kapan saja dari menu Sampah. Riwayat transaksi & laporan tetap aman.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text(
              'Batal',
              style: TextStyle(color: AppColors.inkMuted),
            ),
          ),
          ElevatedButton(
            key: const Key('confirm_delete_unit_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.warning,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              if (!context.mounted) return;
              final messenger = ScaffoldMessenger.of(context);
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );

              try {
                final repo = container.read(assetRepositoryProvider);
                final res = await repo.deleteAsset(
                  assetId,
                  branchId: unitBranchId,
                );
                if (!mounted) return;
                _refreshAll();
                final msg =
                    res['message']?.toString() ??
                    'Unit inventaris dipindahkan ke Sampah.';
                showTrashedUndoSnackBar(
                  messenger: messenger,
                  container: container,
                  message: msg,
                  type: 'assets',
                  id: assetId,
                  branchId: unitBranchId,
                  onRestored: () {
                    if (mounted) _refreshAll();
                  },
                );
              } catch (e) {
                if (!mounted) return;
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      ApiClient.extractErrorMessage(
                        e,
                        fallback: 'Gagal memindahkan unit ke Sampah.',
                      ),
                    ),
                    backgroundColor: AppColors.danger,
                  ),
                );
              }
            },
            child: const Text('Pindahkan ke Sampah'),
          ),
        ],
      ),
    );
  }
}
