import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/collateral_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/debounced_search_controller.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../core/widgets/spotlight_guide_overlay.dart';
import '../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../shared/widgets/airy_filter_pill.dart';
import '../../../shared/widgets/status_badge.dart';
import '../../auth/providers/business_provider.dart';
import '../../cashier/presentation/pos_transaction_detail_sheet.dart';
import '../providers/booking_provider.dart';
import '../utils/booking_priority.dart';
import '../utils/duration_adjustment_calculator.dart';
import 'direct_rental_screen.dart';
import 'exchange_history_sheet.dart';
import 'exchange_wizard_screen.dart';
import 'rental_queue_actions.dart';

IconData _getItemCategoryIcon({
  Map<String, dynamic>? model,
  Map<String, dynamic>? asset,
  Map<String, dynamic>? primaryItem,
}) => RentalQueueActions.getItemCategoryIcon(
  model: model,
  asset: asset,
  primaryItem: primaryItem,
);

class BookingsScreen extends ConsumerStatefulWidget {
  final String? initialFilter;

  const BookingsScreen({
    super.key,
    this.initialFilter,
  });

  @override
  ConsumerState<BookingsScreen> createState() => _BookingsScreenState();
}

class _BookingsScreenState extends ConsumerState<BookingsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final DebouncedSearchController _searchDebouncer = DebouncedSearchController();
  final ScrollController _scrollController = ScrollController();

  final GlobalKey _filterTabsSpotlightKey =
      GlobalKey(debugLabel: 'bookings_filter_tabs_spotlight');
  final GlobalKey _rentalCardSpotlightKey =
      GlobalKey(debugLabel: 'bookings_rental_card_spotlight');
  final GlobalKey _bookingsListAreaSpotlightKey =
      GlobalKey(debugLabel: 'bookings_list_area_spotlight');
  final GlobalKey _cardQuickActionsSpotlightKey =
      GlobalKey(debugLabel: 'bookings_card_quick_actions_spotlight');
  final GlobalKey _newBookingActionSpotlightKey =
      GlobalKey(debugLabel: 'bookings_new_booking_action_spotlight');
  final GlobalKey _firstBookingMenuButtonKey =
      GlobalKey(debugLabel: 'bookings_first_booking_menu_button');
  Map<String, dynamic>? _latestGuideTargetBooking;

  Timer? _spotlightSettleTimer;
  bool _spotlightCheckScheduled = false;

  final List<Map<String, dynamic>> _extraBookings = [];
  int _currentBookingPage = 1;
  bool _hasMoreBookings = true;
  bool _isLoadingMoreBookings = false;
  int _paginationGeneration = 0;

  void _resetBookingPagination() {
    _paginationGeneration++;
    _extraBookings.clear();
    _currentBookingPage = 1;
    _hasMoreBookings = true;
    _isLoadingMoreBookings = false;
  }

  void _onBookingsScroll() async {
    if (!_scrollController.hasClients ||
        _isLoadingMoreBookings ||
        !_hasMoreBookings) {
      return;
    }
    final maxExtent = _scrollController.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    if (_scrollController.position.pixels >= maxExtent - 250) {
      final bizState = ref.read(businessProvider);
      if (bizState.activeBusinessId == null) return;
      final repo = ref.read(bookingRepositoryProvider);
      final status = ref.read(bookingFilterStatusProvider);
      final searchQuery = ref.read(bookingSearchQueryProvider);
      final gen = _paginationGeneration;

      setState(() => _isLoadingMoreBookings = true);
      try {
        final nextPage = _currentBookingPage + 1;
        final res = await repo.fetchBookingsPaginated(
          status: status == 'all' ? null : status,
          search: searchQuery.trim().isEmpty ? null : searchQuery.trim(),
          branchId: bizState.activeBranchId,
          allBranches: bizState.isConsolidated,
          page: nextPage,
          perPage: 50,
        );

        if (mounted && gen == _paginationGeneration) {
          setState(() {
            _currentBookingPage = nextPage;
            _hasMoreBookings = res.hasMore;
            _extraBookings.addAll(res.items);
            _isLoadingMoreBookings = false;
          });
        }
      } catch (e) {
        if (mounted && gen == _paginationGeneration) {
          setState(() => _isLoadingMoreBookings = false);
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialFilter != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _resetBookingPagination();
          ref
              .read(bookingFilterStatusProvider.notifier)
              .setFilter(widget.initialFilter);
        }
      });
    }
    final initialQuery = ref.read(bookingSearchQueryProvider);
    if (initialQuery.isNotEmpty) {
      _searchController.text = initialQuery;
    }

    _scrollController.addListener(_onBookingsScroll);
    ScreenTourManager.addVisibilityListener(_handleBookingsVisibilityTick);
  }

  void _handleBookingsVisibilityTick() {
    if (!mounted) return;
    final visible = ScreenTourManager.isContextVisible(
      context,
      screenKey: ScreenTourManager.bookingsKey,
    );
    if (!visible) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
        ScreenTourManager.nextGeneration();
      }
      if (ScreenTourManager.activeScreenKey == ScreenTourManager.bookingsKey ||
          ScreenTourManager.controller.hostContext == context) {
        ScreenTourManager.dismissActiveTour();
      }
    } else {
      if (_latestGuideTargetBooking != null &&
          ref.read(firstBookingMenuGuideProvider) != null) {
        RentalQueueActions.maybeShowFirstBookingMenuGuide(
          context: context,
          ref: ref,
          targetKey: _firstBookingMenuButtonKey,
          targetBooking: _latestGuideTargetBooking!,
          onRefresh: () => ref.invalidate(bookingsListProvider),
        );
      }
      if (!_spotlightCheckScheduled) {
        final bookingsAsync = ref.read(bookingsListProvider);
        _maybeScheduleBookingsSpotlightTour(
          isLoading: bookingsAsync.isLoading && !bookingsAsync.hasValue,
        );
      }
    }
  }

  @override
  void didUpdateWidget(covariant BookingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != null &&
        widget.initialFilter != oldWidget.initialFilter) {
      _resetBookingPagination();
      ref
          .read(bookingFilterStatusProvider.notifier)
          .setFilter(widget.initialFilter);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (!tickerEnabled) {
      SpotlightGuideOverlay.dismissForTarget(_firstBookingMenuButtonKey);
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
      }
      if (ScreenTourManager.activeScreenKey == ScreenTourManager.bookingsKey ||
          ScreenTourManager.controller.hostContext == context) {
        ScreenTourManager.dismissActiveTour();
      }
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleBookingsVisibilityTick();
        if (mounted &&
            _latestGuideTargetBooking != null &&
            ref.read(firstBookingMenuGuideProvider) != null) {
          RentalQueueActions.maybeShowFirstBookingMenuGuide(
            context: context,
            ref: ref,
            targetKey: _firstBookingMenuButtonKey,
            targetBooking: _latestGuideTargetBooking!,
            onRefresh: () => ref.invalidate(bookingsListProvider),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    SpotlightGuideOverlay.dismissForTarget(_firstBookingMenuButtonKey);
    ScreenTourManager.removeVisibilityListener(_handleBookingsVisibilityTick);
    _spotlightSettleTimer?.cancel();
    if (ScreenTourManager.activeScreenKey == ScreenTourManager.bookingsKey ||
        ScreenTourManager.controller.hostContext == context) {
      ScreenTourManager.dismissActiveTour();
    }
    _searchDebouncer.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<SpotlightTourStep> _buildBookingsSpotlightTourSteps() {
    return [
      SpotlightTourStep(
        targetKey: _filterTabsSpotlightKey,
        title: 'Filter Jadwal & Status Sewa',
        description:
            'Saring antrean berdasarkan status sewa aktif, jadwal booking, keterlambatan, atau transaksi yang sudah selesai.',
      ),
      SpotlightTourStep(
        targetKey: _rentalCardSpotlightKey,
        candidateKeys: [_bookingsListAreaSpotlightKey],
        title: 'Pantau Batas Kembali & Denda',
        description:
            'Lihat sisa waktu sewa, indikator jatuh tempo, serta estimasi denda keterlambatan setiap pelanggan secara otomatis.',
      ),
      SpotlightTourStep(
        targetKey: _cardQuickActionsSpotlightKey,
        candidateKeys: [_newBookingActionSpotlightKey],
        title: 'Perpanjang, Tukar Unit, & Pengembalian',
        description:
            'Proses serah terima unit, perpanjangan durasi, tukar unit bermasalah, hingga pengembalian barang langsung dari kartu antrean.',
      ),
    ];
  }

  void _startBookingsSpotlightTour({bool force = false, int? expectedGen}) {
    if (!mounted) return;
    if (force) {
      ScreenTourManager.startTour(
        context,
        screenKey: ScreenTourManager.bookingsKey,
        steps: _buildBookingsSpotlightTourSteps(),
        force: true,
      );
      return;
    }
    ScreenTourManager.maybeStartTour(
      context,
      screenKey: ScreenTourManager.bookingsKey,
      expectedGenerationId: expectedGen,
      steps: _buildBookingsSpotlightTourSteps(),
    ).then((started) async {
      if (!started && mounted) {
        final seen =
            await ScreenTourManager.hasSeenTour(ScreenTourManager.bookingsKey);
        if (!seen) {
          _spotlightCheckScheduled = false;
        }
      }
    });
  }

  void _maybeScheduleBookingsSpotlightTour({required bool isLoading}) {
    if (!ScreenTourManager.isContextVisible(
      context,
      screenKey: ScreenTourManager.bookingsKey,
    )) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
      }
      return;
    }
    if (_spotlightCheckScheduled || isLoading) return;
    if (ref.read(firstBookingMenuGuideProvider) != null ||
        SpotlightGuideOverlay.isActive) {
      return;
    }

    _spotlightCheckScheduled = true;
    final scheduledGen = ScreenTourManager.tourGenerationId;
    _spotlightSettleTimer?.cancel();
    _spotlightSettleTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      if (scheduledGen != ScreenTourManager.tourGenerationId ||
          !ScreenTourManager.isContextVisible(
            context,
            screenKey: ScreenTourManager.bookingsKey,
          )) {
        _spotlightCheckScheduled = false;
        return;
      }
      _startBookingsSpotlightTour(force: false, expectedGen: scheduledGen);
    });
  }

  void _onSearchChanged(String val) {
    _resetBookingPagination();
    _searchDebouncer.run(val, (trimmed, _) {
      if (mounted) {
        ref.read(bookingSearchQueryProvider.notifier).setQuery(trimmed);
      }
    });
    setState(() {});
  }

  void _clearSearch() {
    _resetBookingPagination();
    _searchDebouncer.cancelPending();
    _searchController.clear();
    ref.read(bookingSearchQueryProvider.notifier).clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<(int?, int?, bool)>(
      businessProvider.select(
        (s) => (s.activeBusinessId, s.activeBranchId, s.isConsolidated),
      ),
      (prev, next) {
        if (prev != next) {
          setState(_resetBookingPagination);
        }
      },
    );
    final currentFilter = ref.watch(bookingFilterStatusProvider);
    final bookingsAsync = ref.watch(bookingsListProvider);
    final currentSearch = ref.watch(bookingSearchQueryProvider);
    final guideTrigger = ref.watch(firstBookingMenuGuideProvider);

    _maybeScheduleBookingsSpotlightTour(
      isLoading: bookingsAsync.isLoading && !bookingsAsync.hasValue,
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Antrean Sewa Cabang'),
        actions: [
          ScreenTourManager.buildHelpActionButton(
            key: const Key('bookings_tour_help_button'),
            tooltip: 'Panduan Antrean Sewa',
            onPressed: () => _startBookingsSpotlightTour(force: true),
          ),
          IconButton(
            key: _newBookingActionSpotlightKey,
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Sewa Baru',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DirectRentalScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              setState(_resetBookingPagination);
              ref.invalidate(bookingsListProvider);
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
            child: SizedBox(
              height: 44,
              child: TextField(
                controller: _searchController,
                style: const TextStyle(fontSize: 13, color: AppColors.obsidian),
                textInputAction: TextInputAction.search,
                onSubmitted: (val) {
                  _searchDebouncer.cancelPending();
                  ref
                      .read(bookingSearchQueryProvider.notifier)
                      .setQuery(val.trim());
                },
                decoration: InputDecoration(
                  hintText: 'Cari kode booking, nama, telp, atau unit...',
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
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: _clearSearch,
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(
                      color: Color(0xFFE2E8F0),
                      width: 1,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(
                      color: AppColors.obsidian,
                      width: 1.2,
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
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

          // Filter Capsule Selector
          KeyedSubtree(
            key: _filterTabsSpotlightKey,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  _buildFilterChip(ref, 'Sedang Sewa', 'rented', currentFilter),
                  const SizedBox(width: 8),
                  _buildFilterChip(ref, 'Booking', 'booked', currentFilter),
                  const SizedBox(width: 8),
                  _buildFilterChip(ref, 'Terlambat', 'overdue', currentFilter),
                  const SizedBox(width: 8),
                  _buildFilterChip(ref, 'No-Show', 'no_show', currentFilter),
                  const SizedBox(width: 8),
                  _buildFilterChip(ref, 'Semua', 'all', currentFilter),
                  const SizedBox(width: 8),
                  _buildFilterChip(ref, 'Selesai', 'returned', currentFilter),
                ],
              ),
            ),
          ),

          // Bookings List
          Expanded(
            key: _bookingsListAreaSpotlightKey,
            child: bookingsAsync.when(
              loading: () => const SkeletonPulseWrapper(
                child: RentalQueueListSkeleton(
                  count: 5,
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
              ),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Gagal memuat daftar sewa: $e'),
                ),
              ),
              data: (bookings) {
                if (bookings.isEmpty) {
                  final isSearching = currentSearch.isNotEmpty;
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isSearching
                                ? Icons.search_off_rounded
                                : Icons.inbox_outlined,
                            size: 48,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            isSearching
                                ? 'Tidak ditemukan transaksi sewa yang cocok.'
                                : 'Tidak ada data sewa untuk filter ini.',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          if (isSearching) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Kata kunci: "$currentSearch"',
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: _clearSearch,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text(
                                'Reset Pencarian',
                                style: TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.obsidian,
                                side: const BorderSide(color: AppColors.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }

                final seenIds = <dynamic>{};
                final combinedBookings = <Map<String, dynamic>>[];
                for (final entry in [...bookings, ..._extraBookings]) {
                  final id = entry['id'] ?? entry['booking_id'];
                  if (id == null || seenIds.add(id)) {
                    combinedBookings.add(entry);
                  }
                }
                final now = DateTime.now();
                final sortedBookings = sortBookingsByPriority(
                  combinedBookings,
                  now,
                );
                combinedBookings
                  ..clear()
                  ..addAll(sortedBookings);

                bool hasOverflowMenuButton(Map<String, dynamic> b) {
                  final s = (b['status'] ?? '').toString().toLowerCase();
                  return s == 'booked' ||
                      s == 'reserved' ||
                      s == 'confirmed' ||
                      s == 'waiting_handover' ||
                      s == 'late_pickup';
                }

                final guideTargetIndex = resolveBookingGuideTargetIndex(
                  combinedBookings,
                  preferredBookingId: guideTrigger?.bookingId,
                  canAttach: hasOverflowMenuButton,
                );
                final guideTargetBooking = guideTargetIndex != null
                    ? combinedBookings[guideTargetIndex]
                    : null;
                _latestGuideTargetBooking = guideTargetBooking;
                if (guideTrigger != null && guideTargetBooking != null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    RentalQueueActions.maybeShowFirstBookingMenuGuide(
                      context: context,
                      ref: ref,
                      targetKey: _firstBookingMenuButtonKey,
                      targetBooking: guideTargetBooking,
                      onRefresh: () => ref.invalidate(bookingsListProvider),
                    );
                  });
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    _resetBookingPagination();
                    return ref.refresh(bookingsListProvider.future);
                  },
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.only(
                      left: 16,
                      right: 16,
                      top: 4,
                      bottom: 100,
                    ),
                    itemCount:
                        combinedBookings.length +
                        (_isLoadingMoreBookings ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= combinedBookings.length) {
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
                      final item = combinedBookings[index];
                      final GlobalKey? menuButtonKey =
                          index == guideTargetIndex
                              ? _firstBookingMenuButtonKey
                              : null;
                      final customer = item['customer'] ?? {};
                      final items = (item['items'] as List?) ?? [];
                      final exchanges = (item['exchanges'] as List?) ?? [];

                      // Reliably distinguish primary device and associated add-ons
                      Map<String, dynamic>? primaryItem;
                      final addonItems = <Map<String, dynamic>>[];

                      for (final it in items) {
                        if (it is Map) {
                          final itMap = Map<String, dynamic>.from(it);
                          final itemType = itMap['item_type']
                              ?.toString()
                              .toLowerCase();
                          final asset = itMap['asset'] as Map?;
                          final m = asset?['model'] as Map?;
                          final isAddon =
                              itemType == 'addon' ||
                              m?['is_addon'] == true ||
                              m?['is_addon'] == 1;

                          if (isAddon) {
                            addonItems.add(itMap);
                          } else {
                            final isActive =
                                itMap['status'] == 'active' ||
                                itMap['status'] == null;
                            if (isActive && primaryItem == null) {
                              primaryItem = itMap;
                            } else {
                              primaryItem ??= itMap;
                            }
                          }
                        }
                      }

                      // Fallback: If no primary item identified, use first item
                      if (primaryItem == null &&
                          items.isNotEmpty &&
                          items.first is Map) {
                        final firstRaw = items.first as Map;
                        primaryItem = Map<String, dynamic>.from(firstRaw);
                        final firstId = primaryItem['id'];
                        if (firstId != null) {
                          addonItems.removeWhere((a) => a['id'] == firstId);
                        } else if (addonItems.isNotEmpty) {
                          addonItems.removeAt(0);
                        }
                      }

                      final activeAsset =
                          (item['primary_asset'] as Map?)
                              ?.cast<String, dynamic>() ??
                          (item['active_asset'] as Map?)
                              ?.cast<String, dynamic>() ??
                          (item['asset_unit'] as Map?)
                              ?.cast<String, dynamic>() ??
                          (primaryItem?['asset'] as Map?)
                              ?.cast<String, dynamic>();
                      final model = activeAsset?['model'] ??
                          item['asset_model'] ??
                          primaryItem?['asset_model'];

                      final statusLower =
                          (item['status'] ?? '').toString().toLowerCase();
                      final startAt = DateFormatter.parseLocal(item['start_at']);
                      final endAt = DateFormatter.parseLocal(item['end_at']);
                      final graceAt = DateFormatter.parseLocal(
                        item['grace_extended_until'] ?? item['grace_expires_at'],
                      );
                      final isReturned = statusLower == 'returned' ||
                          statusLower == 'completed';
                      final isNoShow = statusLower == 'no_show' ||
                          statusLower == 'expired' ||
                          statusLower == 'cancelled';
                      final isBookedStatus = statusLower == 'booked' ||
                          statusLower == 'reserved' ||
                          statusLower == 'confirmed' ||
                          statusLower == 'waiting_handover' ||
                          statusLower == 'late_pickup';
                      final isFloatingUnit = item['is_floating_unit'] == true ||
                          (isBookedStatus &&
                              item['asset_unit_id'] == null &&
                              activeAsset == null);
                      final nowLocal = DateTime.now();
                      final fallbackGraceDeadline =
                          startAt?.add(const Duration(minutes: 60));
                      final effectiveDeadline = graceAt ?? fallbackGraceDeadline;
                      final isOverduePickup = isBookedStatus &&
                          (statusLower == 'late_pickup' ||
                              item['is_late_pickup'] == true ||
                              item['is_overdue_pickup'] == true ||
                              (effectiveDeadline != null &&
                                  effectiveDeadline.isBefore(nowLocal)));
                      final latePickupMinutes = (isOverduePickup &&
                              effectiveDeadline != null)
                          ? nowLocal
                              .difference(effectiveDeadline)
                              .inMinutes
                              .clamp(1, 99999)
                          : 0;
                      final latePickupBadgeText = latePickupMinutes >= 60
                          ? 'Terlambat Ambil (+${latePickupMinutes ~/ 60}j ${latePickupMinutes % 60}m)'
                          : (latePickupMinutes > 0
                              ? 'Terlambat Ambil (+${latePickupMinutes}m)'
                              : 'Terlambat Ambil');
                      final isGraceWarningWindow = isBookedStatus &&
                          !isOverduePickup &&
                          effectiveDeadline != null &&
                          effectiveDeadline.difference(nowLocal).inMinutes <= 15;
                      final paymentStatus = (item['payment_status'] ?? 'paid')
                          .toString()
                          .toLowerCase();
                      final isPaid = paymentStatus == 'paid';
                      final hasUnpaidPenalty =
                          isReturned && paymentStatus != 'paid';

                      return Container(
                        key: index == 0 ? _rentalCardSpotlightKey : null,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Header Row: Code, Exchange tag & Relative time tag
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.surfaceMuted,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color: AppColors.borderSubtle,
                                            ),
                                          ),
                                          child: Text(
                                            item['booking_code'] ?? '',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.obsidian,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      if (exchanges.isNotEmpty) ...[
                                        const SizedBox(width: 6),
                                        GestureDetector(
                                          onTap: () =>
                                              ExchangeHistorySheet.show(
                                                context,
                                                item,
                                              ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.infoLight,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: AppColors.info
                                                    .withValues(alpha: 0.3),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  Icons.swap_horiz_rounded,
                                                  size: 12,
                                                  color: AppColors.info,
                                                ),
                                                const SizedBox(width: 3),
                                                Text(
                                                  'Ditukar (${exchanges.length}x)',
                                                  style: const TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors.info,
                                                  ),
                                                ),
                                                const SizedBox(width: 2),
                                                const Icon(
                                                  Icons.info_outline_rounded,
                                                  size: 11,
                                                  color: AppColors.info,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StatusBadge(
                                  label: isReturned
                                      ? (hasUnpaidPenalty
                                            ? 'SELESAI (DENDA BELUM LUNAS)'
                                            : 'SELESAI')
                                      : statusLower == 'expired'
                                      ? 'KEDALUWARSA'
                                      : isNoShow
                                      ? 'NO-SHOW'
                                      : isOverduePickup
                                      ? latePickupBadgeText
                                      : isBookedStatus
                                      ? (graceAt != null
                                            ? 'Batas ambil: ${DateFormatter.formatTime(graceAt)}'
                                            : 'Siap Diambil')
                                      : DateFormatter.formatRelative(endAt),
                                  textColor: hasUnpaidPenalty
                                      ? AppColors.warning
                                      : isReturned
                                      ? AppColors.textSecondary
                                      : isNoShow
                                      ? AppColors.danger
                                      : isOverduePickup
                                      ? (latePickupMinutes >= 60
                                          ? AppColors.danger
                                          : AppColors.warning)
                                      : isBookedStatus
                                      ? (isGraceWarningWindow
                                            ? AppColors.warning
                                            : AppColors.info)
                                      : (endAt != null &&
                                            endAt.isBefore(DateTime.now()))
                                      ? AppColors.danger
                                      : AppColors.info,
                                  backgroundColor: hasUnpaidPenalty
                                      ? AppColors.warningLight
                                      : isReturned
                                      ? AppColors.surfaceMuted
                                      : isNoShow
                                      ? AppColors.dangerLight
                                      : isOverduePickup
                                      ? (latePickupMinutes >= 60
                                          ? AppColors.dangerLight
                                          : AppColors.warningLight)
                                      : isBookedStatus
                                      ? (isGraceWarningWindow
                                            ? AppColors.warningLight
                                            : AppColors.infoLight)
                                      : (endAt != null &&
                                            endAt.isBefore(DateTime.now()))
                                      ? AppColors.dangerLight
                                      : AppColors.infoLight,
                                  borderRadius: 12,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                ),
                              ],
                            ),
                            if (isBookedStatus && startAt != null) ...[
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  const Icon(
                                    Icons.event_available_rounded,
                                    size: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      'Jadwal ambil: ${DateFormatter.formatFull(startAt)}',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.textSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.end,
                                    ),
                                  ),
                                ],
                              ),
                            ] else if (endAt != null) ...[
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  const Icon(
                                    Icons.schedule_rounded,
                                    size: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      'Batas sewa: ${DateFormatter.formatFull(endAt)}',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.textSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.end,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 12),

                            // Main Details
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppColors.background,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: AppColors.borderSubtle,
                                    ),
                                  ),
                                  child: Icon(
                                    _getItemCategoryIcon(
                                      model: model is Map
                                          ? Map<String, dynamic>.from(model)
                                          : null,
                                      asset: activeAsset,
                                      primaryItem: primaryItem,
                                    ),
                                    size: 26,
                                    color: AppColors.obsidian,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        model?['name'] ?? 'Perangkat Sewa',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (isFloatingUnit) ...[
                                        const SizedBox(height: 2),
                                        const Text(
                                          'Floating Unit • Belum Pilih SN',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.textSecondary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ] else if (activeAsset?['asset_code'] != null ||
                                          activeAsset?['serial_number'] !=
                                              null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          '${activeAsset?['asset_code'] ?? ''}${activeAsset?['serial_number'] != null ? ' • SN: ${activeAsset?['serial_number']}' : ''}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontFamily: 'monospace',
                                            color: AppColors.textMuted,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                      const SizedBox(height: 4),
                                      Text(
                                        '${customer['name'] ?? 'Pelanggan'} • ${customer['phone'] ?? ''}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: AppColors.textSecondary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (ref.watch(businessProvider).isCollateralEnabled ||
                                          hasCollateralRecord(item)) ...[
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.lock_clock_outlined,
                                              size: 14,
                                              color: AppColors.textMuted,
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                'Jaminan: ${formatCollateralSummary(item)}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.textSecondary,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            // Associated Add-on Items Section
                            if (addonItems.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceMuted,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppColors.borderSubtle,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.extension_outlined,
                                          size: 14,
                                          color: AppColors.obsidian,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Item Add-on (${addonItems.length}):',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: addonItems.map((addon) {
                                        final aAsset =
                                            addon['asset'] as Map? ?? {};
                                        final aModel =
                                            aAsset['model'] as Map? ?? {};
                                        final aName =
                                            aModel['name']?.toString() ??
                                            'Aksesoris';
                                        final aCode = aAsset['asset_code']
                                            ?.toString();
                                        final aPrice =
                                            addon['unit_price'] != null
                                            ? CurrencyFormatter.parse(
                                                addon['unit_price'],
                                              )
                                            : 0.0;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.surface,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color: AppColors.border,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons
                                                    .check_circle_outline_rounded,
                                                size: 12,
                                                color: AppColors.success,
                                              ),
                                              const SizedBox(width: 4),
                                              Flexible(
                                                child: Text(
                                                  aCode != null
                                                      ? '$aName ($aCode)'
                                                      : aName,
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (aPrice > 0) ...[
                                                const SizedBox(width: 4),
                                                Text(
                                                  '• ${CurrencyFormatter.format(aPrice)}',
                                                  style: const TextStyle(
                                                    fontSize: 10,
                                                    color:
                                                        AppColors.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // Pricing & Subtotal Summary Container
                            Builder(
                              builder: (_) {
                                final totalBill = CurrencyFormatter.parse(
                                  item['total_bill'] ??
                                      item['total_amount'] ??
                                      0,
                                );
                                final remBalance =
                                    calculateBookingRemainingBalance(item);
                                final returnInspection =
                                    item['return_inspection'] as Map? ??
                                    item['returnInspection'] as Map? ??
                                    {};
                                final penaltyDue = CurrencyFormatter.parse(
                                  returnInspection['total_penalty'],
                                );
                                final effectiveTotal = totalBill + penaltyDue;
                                final showRemainingBadge =
                                    !isNoShow && remBalance > 0;
                                return Container(
                                  margin: const EdgeInsets.only(top: 10),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceMuted,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: AppColors.borderSubtle,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              (item['addon_subtotal'] != null &&
                                                      CurrencyFormatter.parse(
                                                            item['addon_subtotal'],
                                                          ) >
                                                          0)
                                                  ? 'Utama: ${CurrencyFormatter.format(item['primary_subtotal'] ?? 0)} • Add-on: ${CurrencyFormatter.format(item['addon_subtotal'])}'
                                                  : 'Total Tagihan',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                                fontWeight: FontWeight.w500,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          if (isBookedStatus &&
                                              paymentStatus == 'partial')
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        AppColors.warningLight,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                  ),
                                                  child: const Text(
                                                    'DP',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: AppColors.warning,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  CurrencyFormatter.format(
                                                    totalBill,
                                                  ),
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w800,
                                                    color: AppColors.obsidian,
                                                    letterSpacing: -0.2,
                                                  ),
                                                ),
                                              ],
                                            )
                                          else
                                            Text(
                                              penaltyDue > 0
                                                  ? 'Total: ${CurrencyFormatter.format(effectiveTotal)} (+ Denda)'
                                                  : 'Total: ${CurrencyFormatter.format(totalBill)}',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.obsidian,
                                                letterSpacing: -0.2,
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (showRemainingBadge) ...[
                                        const SizedBox(height: 8),
                                        Container(
                                          key: Key(
                                            'booking_remaining_balance_${item['id']}',
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFEF2F2),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: const Color(0xFFFECACA),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              const Icon(
                                                Icons
                                                    .account_balance_wallet_outlined,
                                                size: 14,
                                                color: Color(0xFFDC2626),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  'Sisa Tagihan: ${CurrencyFormatter.format(remBalance)}',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFFDC2626),
                                                    fontFeatures: [
                                                      FontFeature
                                                          .tabularFigures(),
                                                    ],
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),

                            const SizedBox(height: 14),
                            const Divider(
                              height: 1,
                              color: AppColors.borderSubtle,
                            ),
                            SizedBox(
                              key: index == 0
                                  ? _cardQuickActionsSpotlightKey
                                  : null,
                              height: 12,
                            ),

                            if (isNoShow) ...[
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size.fromHeight(38),
                                        padding: EdgeInsets.zero,
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          _openTransactionDetailSheet(
                                            context,
                                            item,
                                          ),
                                      child: const Text(
                                        'Rincian No-Show',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ] else if (isBookedStatus) ...[
                              Row(
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size.fromHeight(38),
                                        padding: EdgeInsets.zero,
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          _openTransactionDetailSheet(
                                            context,
                                            item,
                                          ),
                                      child: const Text(
                                        'Rincian',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 6,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.obsidian,
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size.fromHeight(38),
                                        padding: EdgeInsets.zero,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        elevation: 0,
                                      ),
                                      onPressed: () =>
                                          RentalQueueActions.handleHandoverUnit(
                                            context,
                                            ref,
                                            item,
                                          ),
                                      child: const Text(
                                        'Serahkan Unit',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    key: menuButtonKey,
                                    width: 38,
                                    height: 38,
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        padding: EdgeInsets.zero,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: () => RentalQueueActions
                                          .showOverflowActionsSheet(
                                            context,
                                            ref,
                                            item,
                                          ),
                                      child: const Icon(
                                        Icons.more_vert_rounded,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ] else if (isReturned) ...[
                              // Actions for completed / returned rentals
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size.fromHeight(38),
                                        padding: EdgeInsets.zero,
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          _openTransactionDetailSheet(
                                            context,
                                            item,
                                          ),
                                      child: const Text(
                                        'Rincian',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size.fromHeight(38),
                                        padding: EdgeInsets.zero,
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          RentalQueueActions.printBookingReceipt(
                                            context,
                                            ref,
                                            item,
                                          ),
                                      child: const Text(
                                        'Cetak Struk',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (hasUnpaidPenalty) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              Colors.deepOrange.shade800,
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size.fromHeight(
                                            38,
                                          ),
                                          padding: EdgeInsets.zero,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          elevation: 0,
                                        ),
                                        onPressed: () => RentalQueueActions
                                            .openPosPaymentModal(
                                              context,
                                              ref,
                                              item,
                                            ),
                                        child: const Text(
                                          'Bayar Denda',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ] else ...[
                              // Secondary action row for active rentals: Rincian, Tambah Jam, Ganti Unit
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size.fromHeight(34),
                                        padding: EdgeInsets.zero,
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          _openTransactionDetailSheet(
                                            context,
                                            item,
                                          ),
                                      child: const Text(
                                        'Rincian',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size.fromHeight(34),
                                        padding: EdgeInsets.zero,
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          _showExtendDialog(context, ref, item),
                                      child: const Text(
                                        'Tambah Jam',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size.fromHeight(34),
                                        padding: EdgeInsets.zero,
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                      onPressed: () async {
                                        final res = await Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                ExchangeWizardScreen(
                                                  booking: item,
                                                ),
                                          ),
                                        );
                                        if (res != null) {
                                          ref.invalidate(bookingsListProvider);
                                        }
                                      },
                                      child: const Text(
                                        'Ganti Unit',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),

                              // Primary action row: Bayar (if unpaid), Cetak Struk, Kembalikan
                              Row(
                                children: [
                                  if (!isPaid) ...[
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.obsidian,
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size.fromHeight(
                                            38,
                                          ),
                                          padding: EdgeInsets.zero,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          elevation: 0,
                                        ),
                                        onPressed: () => RentalQueueActions
                                            .openPosPaymentModal(
                                              context,
                                              ref,
                                              item,
                                            ),
                                        child: const Text(
                                          'Bayar',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size.fromHeight(38),
                                        padding: EdgeInsets.zero,
                                        foregroundColor: AppColors.obsidian,
                                        side: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: () =>
                                          RentalQueueActions.printBookingReceipt(
                                            context,
                                            ref,
                                            item,
                                          ),
                                      child: const Text(
                                        'Cetak Struk',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: isPaid
                                            ? AppColors.obsidian
                                            : AppColors.surfaceMuted,
                                        foregroundColor: isPaid
                                            ? Colors.white
                                            : AppColors.obsidian,
                                        minimumSize: const Size.fromHeight(38),
                                        padding: EdgeInsets.zero,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          side: isPaid
                                              ? BorderSide.none
                                              : const BorderSide(
                                                  color: AppColors.border,
                                                ),
                                        ),
                                        elevation: 0,
                                      ),
                                      onPressed: () =>
                                          RentalQueueActions.openReturnWizard(
                                            context,
                                            ref,
                                            item,
                                            onRefresh: () =>
                                                ref.invalidate(bookingsListProvider),
                                          ),
                                      child: const Text(
                                        'Kembalikan',
                                        style: TextStyle(
                                          fontSize: 11,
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
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    WidgetRef ref,
    String label,
    String value,
    String? currentFilter,
  ) {
    return AiryFilterPill(
      label: label,
      isSelected: currentFilter == value,
      onTap: () {
        _resetBookingPagination();
        ref.read(bookingFilterStatusProvider.notifier).setFilter(value);
      },
    );
  }

  void _openTransactionDetailSheet(
    BuildContext context,
    Map<String, dynamic> booking,
  ) {
    PosTransactionDetailSheet.show(
      context,
      booking: booking,
      onPaymentRequested: (activeBooking) =>
          RentalQueueActions.openPosPaymentModal(context, ref, activeBooking),
    );
  }

  void _showExtendDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> item,
  ) {
    _showDurationAdjustmentDialog(context, ref, item);
  }

  void _showDurationAdjustmentDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> item,
  ) {
    RentalQueueActions.showDurationAdjustmentDialog(
      context,
      ref,
      item,
      onRefresh: () => ref.invalidate(bookingsListProvider),
    );
  }
}
