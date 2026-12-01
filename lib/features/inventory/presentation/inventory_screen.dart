import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/debounced_search_controller.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../shared/widgets/business_selector_sheet.dart';
import '../../auth/providers/business_provider.dart';
import '../../cashier/presentation/widgets/report_shared_widgets.dart'
    show formatReportBranchName;
import '../../home/providers/dashboard_provider.dart';
import '../providers/asset_provider.dart';
import 'add_product_sheet.dart';
import 'bulk_inventory_import_screen.dart';
import 'widgets/add_asset_sheet.dart';
import 'widgets/edit_asset_sheet.dart';
import 'widgets/filter_aset_bottom_sheet.dart';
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

  void _resetAssetPagination() {
    _extraAssets.clear();
    _currentAssetPage = 1;
    _hasMoreAssets = true;
    _isLoadingMoreAssets = false;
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
      final repo = ref.read(assetRepositoryProvider);
      final status = ref.read(selectedAssetStatusFilterProvider);
      final categoryId = ref.read(selectedAssetCategoryFilterProvider);
      final search = _searchQuery.trim();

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

        if (mounted) {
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
        if (mounted) setState(() => _isLoadingMoreAssets = false);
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

  List<SpotlightStep> _buildInventorySpotlightSteps() {
    return [
      SpotlightStep(
        targetKey: _emptyStepsStripSpotlightKey,
        candidateKeys: [_populatedModelConceptSpotlightKey],
        title: 'Bedakan Model & Unit Fisik',
        description:
            'Model menyimpan nama barang & paket tarif sewa, sedangkan Unit adalah stok fisik nyata lengkap dengan kode stiker atau plat nomor.',
      ),
      SpotlightStep(
        targetKey: _emptyImportSpotlightKey,
        candidateKeys: [_populatedImportSpotlightKey],
        title: 'Impor Sekaligus dari WA & Excel',
        description:
            'Punya daftar stok di catatan WhatsApp atau file Excel? Tempel teks atau unggah spreadsheet untuk memasukkan puluhan unit dalam 30 detik.',
      ),
      SpotlightStep(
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
        steps: _buildInventorySpotlightSteps(),
        force: true,
      );
      return;
    }
    ScreenTourManager.maybeStartTour(
      context,
      screenKey: ScreenTourManager.inventoryKey,
      expectedGenerationId: expectedGen,
      steps: _buildInventorySpotlightSteps(),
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

    ref.listen<AsyncValue<List<Map<String, dynamic>>>>(
      inventoryListProvider,
      (previous, next) {
        if (next.hasValue && _extraAssets.isNotEmpty) {
          _resetAssetPagination();
        }
      },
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
              titleSpacing: 16,
              toolbarHeight: 62,
              title: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Daftar Aset',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 20,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    flex: 2,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ScreenTourManager.buildHelpActionButton(
                            key: const Key('inventory_tour_help_button'),
                            tooltip: 'Panduan Daftar Aset',
                            onPressed: () =>
                                _startInventorySpotlightTour(force: true),
                          ),
                          if (bizState.canRegisterUnits && !isEmptyState) ...[
                            const SizedBox(width: 4),
                            SizedBox(
                              key: _populatedImportSpotlightKey,
                              height: 36,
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
                                    horizontal: 10,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: () => _openBulkImportScreen(context),
                                icon: const Icon(
                                  Icons.upload_file_outlined,
                                  size: 16,
                                  color: Color(0xFF0F172A),
                                ),
                                label: const Text(
                                  'Impor',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              key: _populatedAddModelSpotlightKey,
                              height: 36,
                              child: ElevatedButton(
                                key: const Key('inventory_add_model_button'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0F172A),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: () => _openAddProductSheet(context),
                                child: const Text(
                                  '+ Model Baru',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          : null,
      body: !hasBusiness
          ? _buildNoBusinessView(context)
          : Column(
              children: [
                if (bizState.isConsolidated) _buildBranchBar(context, bizState),
                if (!bizState.canRegisterUnits) _buildOwnerOnlyPolicyBanner(),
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

  Widget _buildOwnerOnlyPolicyBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Container(
        key: const Key('inventory_owner_only_notice'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: const Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 16,
              color: Color(0xFF64748B),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Pendaftaran unit baru hanya dapat dilakukan oleh Owner sesuai kebijakan bisnis.',
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF64748B),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBranchBar(BuildContext context, BusinessState bizState) {
    final isConsolidated = bizState.isConsolidated;
    final branchName = isConsolidated
        ? 'Semua Cabang (Konsolidasi)'
        : (bizState.resolvedBranchName.isNotEmpty
            ? formatReportBranchName(bizState.resolvedBranchName)
            : 'Pilih Cabang');
    final isCentral = !isConsolidated && bizState.isCentralBranch;

    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Icon(
              isConsolidated
                  ? Icons.hub_outlined
                  : (isCentral
                        ? Icons.store_outlined
                        : Icons.storefront_outlined),
              size: 16,
              color: const Color(0xFF0F172A),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: 'Cabang: ',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                  children: [
                    TextSpan(
                      text: branchName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    if (isCentral)
                      const TextSpan(
                        text: ' (Pusat)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.info,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            InkWell(
              onTap: () => BusinessSelectorSheet.show(context),
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Ganti',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                    SizedBox(width: 2),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: AppColors.accent,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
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
        (assetsAsync.isLoading && !assetsAsync.hasValue) &&
        (productsAsync.isLoading && !productsAsync.hasValue);
    if (isInitialLoading) {
      return const PhysicalUnitsTabSkeleton(count: 5);
    }

    final products = productsAsync.value ?? const <Map<String, dynamic>>[];
    final rawAssets = assetsAsync.value ?? const <Map<String, dynamic>>[];

    if (assetsAsync.hasError &&
        products.isEmpty &&
        rawAssets.isEmpty &&
        !assetsAsync.isLoading) {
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
      return _buildInventoryOnboardingEmptyState(
        context: context,
        hasModels: false,
        canRegisterUnits: bizState.canRegisterUnits,
        onCreateModel: () => _openAddProductSheet(context),
        onRefresh: () async => _refreshAll(),
      );
    }

    final filteredGroups = _filterModelAssetGroups(
      allGroups,
      searchQuery: _searchQuery,
      statusFilter: statusFilter,
      categoryFilter: categoryFilter,
    );

    final categories = _resolveCategories(categoriesAsync, allGroups);

    return Column(
      children: [
        KeyedSubtree(
          key: _populatedModelConceptSpotlightKey,
          child: _buildSearchAndFilterBar(
            hasActiveFilter: statusFilter != null || categoryFilter != null,
            categoriesAsync: categoriesAsync,
            categoryFilter: categoryFilter,
            statusFilter: statusFilter,
          ),
        ),
        if (categories.isNotEmpty)
          _buildCategoryQuickFilterStrip(categories, categoryFilter),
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

  List<_ModelAssetGroup> _buildModelAssetGroups(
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

      return _ModelAssetGroup(
        groupKey: key,
        model: model,
        allUnits: units,
        visibleUnits: units,
        readyCount: readyCount,
        totalCount: totalCount,
      );
    }).toList();
  }

  List<_ModelAssetGroup> _filterModelAssetGroups(
    List<_ModelAssetGroup> groups, {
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

      return _ModelAssetGroup(
        groupKey: group.groupKey,
        model: group.model,
        allUnits: group.allUnits,
        visibleUnits: filteredUnits,
        readyCount: group.readyCount,
        totalCount: group.totalCount,
      );
    }).whereType<_ModelAssetGroup>().toList();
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
    List<_ModelAssetGroup> groups,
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

  Widget _buildSearchAndFilterBar({
    required bool hasActiveFilter,
    required AsyncValue<List<Map<String, dynamic>>> categoriesAsync,
    required int? categoryFilter,
    required String? statusFilter,
  }) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 44,
              child: TextField(
                key: const Key('inventory_unified_search_field'),
                controller: _searchController,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  hintText: 'Cari model, kode unit, atau serial number...',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF94A3B8),
                    fontWeight: FontWeight.w400,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: Color(0xFF94A3B8),
                  ),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            size: 18,
                            color: Color(0xFF64748B),
                          ),
                          onPressed: _clearSearch,
                        )
                      : null,
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFFE2E8F0),
                      width: 1,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFF0F172A),
                      width: 1.4,
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFFE2E8F0),
                      width: 1,
                    ),
                  ),
                ),
                onChanged: _onSearchChanged,
              ),
            ),
          ),
          const SizedBox(width: 10),
          _buildFilterButton(
            hasActiveFilter: hasActiveFilter,
            onTap: () => _openFilterModal(context),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterButton({
    required bool hasActiveFilter,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('inventory_filter_button'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: hasActiveFilter
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFE2E8F0),
              width: 1,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                Icons.tune_rounded,
                size: 20,
                color: hasActiveFilter
                    ? const Color(0xFF0F172A)
                    : const Color(0xFF475569),
              ),
              if (hasActiveFilter)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    key: const Key('inventory_filter_active_dot'),
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFF10B981),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryQuickFilterStrip(
    List<Map<String, dynamic>> categories,
    int? activeCategoryId,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            _buildQuickCategoryPill(
              label: 'Semua',
              selected: activeCategoryId == null,
              onTap: () => ref
                  .read(selectedAssetCategoryFilterProvider.notifier)
                  .setFilter(null),
            ),
            ...categories.map((cat) {
              final catId = int.tryParse('${cat['id'] ?? ''}');
              final catName = cat['name']?.toString() ?? '';
              if (catId == null || catName.isEmpty) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _buildQuickCategoryPill(
                  label: catName,
                  selected: activeCategoryId == catId,
                  onTap: () => ref
                      .read(selectedAssetCategoryFilterProvider.notifier)
                      .setFilter(activeCategoryId == catId ? null : catId),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickCategoryPill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : AppColors.canvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? AppColors.accentBorder
                  : AppColors.hairlineBorder,
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? AppColors.accent : AppColors.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGroupsContent({
    required BuildContext context,
    required BusinessState bizState,
    required List<_ModelAssetGroup> filteredGroups,
    required bool hasSearch,
    required bool hasFilter,
    required bool hasActiveStatusOrSearch,
  }) {
    if (filteredGroups.isEmpty) {
      if (hasSearch) {
        return _buildSearchEmptyState();
      }
      if (hasFilter) {
        return _buildFilterEmptyState();
      }
    }

    return RefreshIndicator(
      onRefresh: () async => _refreshAll(),
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
        itemCount: filteredGroups.length + (_isLoadingMoreAssets ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= filteredGroups.length) {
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
          }
          return _buildUnifiedModelCard(
            context,
            bizState,
            filteredGroups[index],
            forceExpandAll: hasActiveStatusOrSearch,
          );
        },
      ),
    );
  }

  Widget _buildSearchEmptyState() {
    return RefreshIndicator(
      onRefresh: () async => _refreshAll(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(
                Icons.search_off_rounded,
                size: 26,
                color: Color(0xFF64748B),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Tidak Ada Aset Ditemukan',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 17,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tidak ada model atau unit fisik yang cocok dengan pencarian "$_searchQuery".',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF64748B),
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: SizedBox(
              height: 44,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.clear_rounded, size: 16),
                label: const Text(
                  'Reset Pencarian',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                onPressed: _clearSearch,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterEmptyState() {
    return RefreshIndicator(
      onRefresh: () async => _refreshAll(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(
                Icons.filter_alt_off_outlined,
                size: 26,
                color: Color(0xFF64748B),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Tidak Ada Aset Sesuai Filter',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 17,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tidak ditemukan model atau unit inventaris dengan status atau kategori yang dipilih.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF64748B),
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: SizedBox(
              height: 44,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.clear_rounded, size: 16),
                label: const Text(
                  'Reset Semua Filter',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                onPressed: _resetAllFilters,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // UNIFIED MODEL + PHYSICAL UNITS CARD
  // ==========================================
  Widget _buildUnifiedModelCard(
    BuildContext context,
    BusinessState bizState,
    _ModelAssetGroup group, {
    required bool forceExpandAll,
  }) {
    final product = group.model;
    final name = product['name']?.toString() ?? '-';
    final imageUrl = extractModelImageUrl(product);
    final rawTiers = product['pricing_tiers'] ?? product['pricingTiers'];
    final tiers = rawTiers is List
        ? rawTiers
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : <Map<String, dynamic>>[];

    final dailyRateText = extractModelPrimaryRate(product, tiersOverride: tiers);
    final metadataText = _buildModelMetadata(product);
    final modelId = int.tryParse(product['id']?.toString() ?? '');

    final visibleUnits = group.visibleUnits;
    final bool isExpanded =
        forceExpandAll || _expandedModelKeys.contains(group.groupKey);
    final bool hasCollapseToggle = !forceExpandAll && visibleUnits.length > 4;
    final displayedUnits = (!isExpanded && hasCollapseToggle)
        ? visibleUnits.take(4).toList()
        : visibleUnits;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Model Header + Action Row
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    buildModelThumbnailWidget(name, imageUrl, size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15.5,
                                    color: Color(0xFF0F172A),
                                    letterSpacing: -0.2,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (dailyRateText != null) ...[
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    dailyRateText,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: Color(0xFF0F172A),
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.end,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (metadataText.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              metadataText,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w400,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          const SizedBox(height: 8),
                          _buildStockPill(group.readyCount, group.totalCount),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 34,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0F172A),
                            side: const BorderSide(
                              color: Color(0xFFE2E8F0),
                              width: 1,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: () =>
                              _openEditProductSheet(context, product),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Edit Tarif',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (bizState.canRegisterUnits) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 34,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F172A),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            onPressed: () => _openAddAssetSheet(
                              context,
                              initialModelId: modelId,
                            ),
                            child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '+ Tambah Unit',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          // Hairline Divider + Bottom Physical Units Section
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          if (displayedUnits.isEmpty)
            Container(
              color: const Color(0xFFF8FAFC),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Belum ada unit fisik terdaftar',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                  if (bizState.canRegisterUnits)
                    InkWell(
                      onTap: () =>
                          _openAddAssetSheet(context, initialModelId: modelId),
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Text(
                          '+ Tambah Unit',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            )
          else ...[
            for (var i = 0; i < displayedUnits.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: Color(0xFFF1F5F9),
                ),
              _buildPhysicalUnitRow(context, bizState, displayedUnits[i]),
            ],
            if (hasCollapseToggle) ...[
              const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
              InkWell(
                key: Key('inventory_expand_units_${group.groupKey}'),
                onTap: () => setState(() {
                  if (isExpanded) {
                    _expandedModelKeys.remove(group.groupKey);
                  } else {
                    _expandedModelKeys.add(group.groupKey);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  child: Text(
                    isExpanded
                        ? 'Tampilkan lebih sedikit'
                        : 'Lihat semua (${visibleUnits.length} unit)',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildPhysicalUnitRow(
    BuildContext context,
    BusinessState bizState,
    Map<String, dynamic> unit,
  ) {
    final assetCode = unit['asset_code']?.toString() ?? '-';
    final rawSn = unit['serial_number']?.toString().trim() ?? '';
    final grade = unit['condition_grade']?.toString().trim() ?? '';
    final battery = unit['battery_health'] != null
        ? int.tryParse(unit['battery_health'].toString())
        : null;
    final status = unit['status']?.toString() ?? 'ready';
    final rawAff = unit['affiliate'] ?? unit['branch'];
    final rawBranch =
        rawAff is Map ? (rawAff['name']?.toString().trim() ?? '') : '';
    final bizBranches =
        (bizState.currentBusiness?['branches'] as List<dynamic>?) ?? const [];
    final showBranch = bizState.isConsolidated || bizBranches.length > 1;
    final formattedBranch = (showBranch && rawBranch.isNotEmpty)
        ? formatReportBranchName(rawBranch)
        : '';

    final specParts = <String>[
      if (rawSn.isNotEmpty) 'SN: $rawSn',
      if (grade.isNotEmpty) 'Grade $grade',
      if (battery != null && battery > 0) 'BH $battery%',
      if (formattedBranch.isNotEmpty) formattedBranch,
    ];

    final isPendingApproval = status.toLowerCase() == 'pending_approval';
    final showOwnerApprovalActions =
        isPendingApproval && bizState.isCurrentUserOwner;

    return InkWell(
      onTap: () => _openEditAssetSheet(context, unit),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        assetCode,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (specParts.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          specParts.join(' • '),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _buildStatusPill(status),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Edit Unit',
                  child: InkWell(
                    key: Key('edit_unit_btn_${unit['id']}'),
                    onTap: () => _openEditAssetSheet(context, unit),
                    borderRadius: BorderRadius.circular(8),
                    child: const SizedBox(
                      width: 32,
                      height: 32,
                      child: Icon(
                        Icons.edit_outlined,
                        size: 17,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: 'Hapus Unit',
                  child: InkWell(
                    key: Key('delete_unit_btn_${unit['id']}'),
                    onTap: () => _confirmDeleteFromCard(context, unit),
                    borderRadius: BorderRadius.circular(8),
                    child: const SizedBox(
                      width: 32,
                      height: 32,
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: 17,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (showOwnerApprovalActions) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    height: 32,
                    child: ElevatedButton(
                      key: Key('approve_unit_btn_${unit['id']}'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => _approvePendingUnit(context, unit),
                      child: const Text(
                        'Setujui',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 32,
                    child: OutlinedButton(
                      key: Key('reject_unit_btn_${unit['id']}'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(
                          color: Color(0xFFE2E8F0),
                          width: 1,
                        ),
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => _rejectPendingUnit(context, unit),
                      child: const Text(
                        'Tolak',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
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
      await ref.read(assetRepositoryProvider).approveAsset(unitId);
      _refreshAll();
      if (!mounted) return;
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

  String _toTitleCase(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.split(RegExp(r'\s+')).map((word) {
      if (word.isEmpty) return word;
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    }).join(' ');
  }

  String _buildModelMetadata(Map<String, dynamic> model) {
    final rawCat = model['category'];
    final category = rawCat is Map ? Map<String, dynamic>.from(rawCat) : null;
    final catName = category?['name']?.toString().trim() ?? '';
    final brand = model['brand']?.toString().trim() ?? '';
    final color = _toTitleCase(model['color']?.toString() ?? '');
    final formattedSpec = _formatSpecification(
      model['storage_capacity']?.toString() ?? '',
    );

    final colorSpecParts = <String>[
      if (color.isNotEmpty) color,
      if (formattedSpec.isNotEmpty) formattedSpec,
    ];
    final colorSpec = colorSpecParts.join(' / ');

    final segments = <String>[];
    final seen = <String>{};
    void addUnique(String value) {
      final cleaned = value.trim();
      if (cleaned.isEmpty) return;
      if (seen.add(cleaned.toLowerCase())) {
        segments.add(cleaned);
      }
    }

    addUnique(brand);
    if (catName.isNotEmpty) {
      addUnique(catName);
    } else if (brand.isEmpty) {
      addUnique('Gadget');
    }
    addUnique(colorSpec);

    return segments.join(' • ');
  }

  String _formatSpecification(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';

    if (RegExp(r'mah\s*gb$', caseSensitive: false).hasMatch(s)) {
      s = s.replaceAll(RegExp(r'gb$', caseSensitive: false), '').trim();
    }

    final mahMatch = RegExp(
      r'^(\d+)\s*mah$',
      caseSensitive: false,
    ).firstMatch(s);
    if (mahMatch != null) {
      final numVal = int.tryParse(mahMatch.group(1)!) ?? 0;
      final formattedNum = numVal >= 1000
          ? numVal.toString().replaceAllMapped(
              RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
              (m) => '${m[1]}.',
            )
          : numVal.toString();
      return '$formattedNum mAh';
    }

    final tbMatch = RegExp(r'^(\d+)\s*tb$', caseSensitive: false).firstMatch(s);
    if (tbMatch != null) {
      return '${tbMatch.group(1)} TB';
    }

    final gbMatch = RegExp(r'^(\d+)\s*gb$', caseSensitive: false).firstMatch(s);
    if (gbMatch != null) {
      return '${gbMatch.group(1)} GB';
    }

    final numOnly = int.tryParse(s);
    if (numOnly != null) {
      if (numOnly >= 1000) {
        final formattedNum = numOnly.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        );
        return '$formattedNum mAh';
      } else {
        return '$numOnly GB';
      }
    }

    return _toTitleCase(s);
  }

  Widget _buildStockPill(int readyCount, int totalCount) {
    final hasReady = readyCount > 0;
    final bgColor = hasReady ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9);
    final textColor =
        hasReady ? const Color(0xFF047857) : const Color(0xFF64748B);
    final text = '$readyCount Siap Sewa • $totalCount Total';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: textColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _buildStatusPill(String status) {
    final (String label, Color bg, Color text, Color? borderColor) =
        switch (status.toLowerCase()) {
      'ready' || 'siap sewa' => (
        'Siap Sewa',
        const Color(0xFFECFDF5),
        const Color(0xFF047857),
        null,
      ),
      'pending_approval' || 'menunggu persetujuan' => (
        'Menunggu Persetujuan',
        const Color(0xFFFFFBEB),
        const Color(0xFFB45309),
        const Color(0xFFFDE68A),
      ),
      'rejected' || 'ditolak' => (
        'Ditolak',
        const Color(0xFFFEF2F2),
        const Color(0xFFDC2626),
        const Color(0xFFFECACA),
      ),
      'rented' || 'sedang sewa' => (
        'Sedang Sewa',
        const Color(0xFFEFF6FF),
        const Color(0xFF1D4ED8),
        null,
      ),
      'maintenance' || 'perawatan' => (
        'Perawatan',
        const Color(0xFFFFFBEB),
        const Color(0xFFB45309),
        null,
      ),
      'in_transit' || 'dalam mutasi' => (
        'Dalam Mutasi',
        const Color(0xFFFAF5FF),
        const Color(0xFF7E22CE),
        null,
      ),
      _ => (
        status,
        const Color(0xFFF1F5F9),
        const Color(0xFF475569),
        null,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: borderColor != null
            ? Border.all(color: borderColor, width: 1)
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: text,
        ),
      ),
    );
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

  Widget _buildNoBusinessView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.storefront_outlined,
              size: 48,
              color: Color(0xFF64748B),
            ),
            const SizedBox(height: 16),
            const Text(
              'Belum Ada Bisnis Rental',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 18,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Silakan pilih atau daftarkan bisnis rental Anda untuk mengelola inventaris.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => BusinessSelectorSheet.show(context),
              child: const Text('Pilih Bisnis Rental'),
            ),
          ],
        ),
      ),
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
    final createdProduct = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
      ),
      builder: (ctx) => AddProductSheet(onSuccess: _refreshAll),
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

  Widget _buildInventoryOnboardingEmptyState({
    required BuildContext context,
    bool hasModels = false,
    bool canRegisterUnits = true,
    required VoidCallback onCreateModel,
    VoidCallback? onRegisterUnit,
    required Future<void> Function() onRefresh,
  }) {
    final bool canRegisterUnit = hasModels && onRegisterUnit != null;
    final String primaryLabel = canRegisterUnit
        ? '+ Tambah Unit Fisik'
        : '+ Buat Jenis / Model Barang';
    final VoidCallback primaryAction =
        canRegisterUnit ? onRegisterUnit : onCreateModel;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. Icon Badge (52x52, borderRadius: 16, #F8FAFC fill, 1px #E2E8F0 border)
                        Center(
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                                width: 1,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.inventory_2_outlined,
                              size: 24,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 2. Title & Subtitle
                        const Text(
                          'Belum Ada Barang Sewa',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 20,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Buat jenis barang & tarif sewa terlebih dahulu, atau pindahkan daftar stok dari WhatsApp / Excel.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 18),

                        // 3. Compact Inline 2-Step Strip
                        KeyedSubtree(
                          key: _emptyStepsStripSpotlightKey,
                          child: Container(
                            key: const Key('inventory_empty_steps_strip'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                                width: 1,
                              ),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    '1. Model & Tarif',
                                    key: Key('inventory_empty_step_1_title'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF475569),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10),
                                  child: Text(
                                    '→',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    '2. Unit Fisik',
                                    key: Key('inventory_empty_step_2_title'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF475569),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),

                        // 4. Strict 1-Primary + 1-Secondary Action Pair
                        if (canRegisterUnits) ...[
                          SizedBox(
                            key: _emptyAddModelSpotlightKey,
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton(
                              key: const Key('inventory_empty_primary_cta'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 0,
                              ),
                              onPressed: primaryAction,
                              child: Text(
                                primaryLabel,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            key: _emptyImportSpotlightKey,
                            width: double.infinity,
                            height: 48,
                            child: OutlinedButton.icon(
                              key: const Key(
                                'inventory_empty_whatsapp_import_cta',
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: const Color(0xFFFFFFFF),
                                foregroundColor: const Color(0xFF0F172A),
                                elevation: 0,
                                side: const BorderSide(
                                  color: Color(0xFFE2E8F0),
                                  width: 1,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () => _openBulkImportScreen(context),
                              icon: const Icon(
                                Icons.upload_file_outlined,
                                size: 18,
                                color: Color(0xFF0F172A),
                              ),
                              label: const Text(
                                'Impor dari WhatsApp / Excel',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Salin daftar dari catatan WA atau file Excel untuk input massal dalam 30 detik.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                              height: 1.4,
                            ),
                          ),
                        ] else
                          Container(
                            key: const Key('inventory_owner_only_notice'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                                width: 1,
                              ),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.lock_outline_rounded,
                                  size: 16,
                                  color: Color(0xFF64748B),
                                ),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Pendaftaran model dan unit baru hanya dapat dilakukan oleh Owner.',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: Color(0xFF64748B),
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openEditProductSheet(
    BuildContext context,
    Map<String, dynamic> product,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
      ),
      builder: (ctx) =>
          AddProductSheet(initialProduct: product, onSuccess: _refreshAll),
    );
  }

  void _openAddAssetSheet(BuildContext context, {int? initialModelId}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => AddAssetSheet(
        initialModelId: initialModelId,
        onSuccess: _refreshAll,
      ),
    );
  }

  void _openEditAssetSheet(BuildContext context, Map<String, dynamic> asset) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => EditAssetSheet(asset: asset, onSuccess: _refreshAll),
    );
  }

  void _confirmDeleteFromCard(
    BuildContext context,
    Map<String, dynamic> asset,
  ) {
    final assetCode = asset['asset_code']?.toString() ?? '-';
    final assetId = asset['id'] as int;

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: AppColors.danger,
              size: 24,
            ),
            SizedBox(width: 8),
            Text(
              'Hapus Unit Inventaris',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          'Apakah Anda yakin ingin menghapus unit "$assetCode"?\n\n'
          'Unit yang belum pernah disewa akan dihapus permanen. Unit dengan riwayat sewa akan otomatis diarsipkan (status Retired) demi menjaga integritas data akuntansi.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              final messenger = ScaffoldMessenger.of(context);

              try {
                final repo = ref.read(assetRepositoryProvider);
                final res = await repo.deleteAsset(assetId);
                _refreshAll();
                final msg =
                    res['message']?.toString() ??
                    'Unit inventaris berhasil diproses.';
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: AppColors.obsidian,
                  ),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Gagal menghapus unit: $e'),
                    backgroundColor: AppColors.danger,
                  ),
                );
              }
            },
            child: const Text('Ya, Hapus'),
          ),
        ],
      ),
    );
  }
}


class _ModelAssetGroup {
  final String groupKey;
  final Map<String, dynamic> model;
  final List<Map<String, dynamic>> allUnits;
  final List<Map<String, dynamic>> visibleUnits;
  final int readyCount;
  final int totalCount;

  const _ModelAssetGroup({
    required this.groupKey,
    required this.model,
    required this.allUnits,
    required this.visibleUnits,
    required this.readyCount,
    required this.totalCount,
  });
}
