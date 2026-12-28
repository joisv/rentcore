import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/collateral_helper.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../core/widgets/skeleton_loading.dart';
import '../../../../core/widgets/spotlight_guide_overlay.dart';
import '../../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../../shared/widgets/airy_filter_pill.dart';
import '../../../../shared/widgets/responsive_layout.dart';
import '../../../../shared/widgets/status_badge.dart';
import '../../../../shared/widgets/unit_thumbnail.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../bookings/presentation/bookings_screen.dart';
import '../../../bookings/presentation/rental_queue_actions.dart';
import '../../../bookings/providers/booking_provider.dart';
import '../../../bookings/utils/booking_priority.dart';
import '../../../bookings/utils/duration_adjustment_calculator.dart';
import '../../providers/dashboard_provider.dart';

class HomeActiveQueueSection extends ConsumerStatefulWidget {
  static const List<String> _queueFilters = [
    'Semua',
    'Terlambat',
    'Hari Ini',
    'Booking',
    'Selesai',
  ];

  final GlobalKey sectionKey;
  final TextEditingController searchController;
  final String searchQuery;
  final String selectedQueueFilter;
  final int queueLimit;
  final DateTimeRange? selectedDateRange;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onPickDateRange;
  final VoidCallback onResetDateRange;
  final ValueChanged<String> onSelectFilter;
  final VoidCallback onResetFilters;
  final VoidCallback onShowLimitSheet;
  final GlobalKey? menuButtonKey;

  const HomeActiveQueueSection({
    super.key,
    required this.sectionKey,
    required this.searchController,
    required this.searchQuery,
    required this.selectedQueueFilter,
    required this.queueLimit,
    required this.selectedDateRange,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onPickDateRange,
    required this.onResetDateRange,
    required this.onSelectFilter,
    required this.onResetFilters,
    required this.onShowLimitSheet,
    this.menuButtonKey,
  });

  @override
  ConsumerState<HomeActiveQueueSection> createState() =>
      _HomeActiveQueueSectionState();
}

class _HomeActiveQueueSectionState
    extends ConsumerState<HomeActiveQueueSection> {
  final GlobalKey _internalMenuButtonKey = GlobalKey(
    debugLabel: 'home_queue_booking_menu_button',
  );
  Map<String, dynamic>? _latestGuideTargetBooking;

  GlobalKey get _effectiveMenuButtonKey =>
      widget.menuButtonKey ?? _internalMenuButtonKey;

  @override
  void initState() {
    super.initState();
    ScreenTourManager.addVisibilityListener(_handleGuideVisibilityTick);
  }

  void _handleGuideVisibilityTick() {
    if (!mounted) return;
    if (!TickerMode.valuesOf(context).enabled) {
      SpotlightGuideOverlay.dismissForTarget(_effectiveMenuButtonKey);
      return;
    }
    if (_latestGuideTargetBooking != null &&
        ref.read(firstBookingMenuGuideProvider) != null) {
      _scheduleFirstBookingMenuGuide(_latestGuideTargetBooking!);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) {
      SpotlightGuideOverlay.dismissForTarget(_effectiveMenuButtonKey);
    } else if (_latestGuideTargetBooking != null &&
        ref.read(firstBookingMenuGuideProvider) != null) {
      _scheduleFirstBookingMenuGuide(_latestGuideTargetBooking!);
    }
  }

  @override
  void dispose() {
    ScreenTourManager.removeVisibilityListener(_handleGuideVisibilityTick);
    SpotlightGuideOverlay.dismissForTarget(_effectiveMenuButtonKey);
    super.dispose();
  }

  void _scheduleFirstBookingMenuGuide(Map<String, dynamic> targetBooking) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      RentalQueueActions.maybeShowFirstBookingMenuGuide(
        context: context,
        ref: ref,
        targetKey: _effectiveMenuButtonKey,
        targetBooking: targetBooking,
      );
    });
  }

  int _parseInt(dynamic value, [int fallback = 0]) {
    if (value == null) return fallback;
    if (value is num) return value.toInt();
    if (value is String) {
      return int.tryParse(value) ?? double.tryParse(value)?.toInt() ?? fallback;
    }
    return fallback;
  }

  Widget _buildQueueSearchField() {
    return SizedBox(
      height: 42,
      child: TextField(
        key: const Key('home_queue_search_field'),
        controller: widget.searchController,
        style: const TextStyle(fontSize: 13.5, color: Color(0xFF0F172A)),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Cari kode booking, penyewa, atau unit...',
          hintStyle: const TextStyle(
            fontSize: 13.5,
            color: AppColors.inkMuted,
            fontWeight: FontWeight.w400,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 18,
            color: Color(0xFF64748B),
          ),
          suffixIcon: widget.searchController.text.isNotEmpty
              ? IconButton(
                  key: const Key('home_queue_search_clear_button'),
                  tooltip: 'Hapus Pencarian',
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: Color(0xFF64748B),
                  ),
                  onPressed: widget.onClearSearch,
                )
              : null,
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF0F172A), width: 1.2),
          ),
        ),
        onChanged: widget.onSearchChanged,
      ),
    );
  }

  Widget _buildQueueSearchAndDateRow() {
    final hasDateRange = widget.selectedDateRange != null;
    final dateLabel = hasDateRange
        ? '${DateFormatter.formatDayMonth(widget.selectedDateRange!.start)} - ${DateFormatter.formatDayMonth(widget.selectedDateRange!.end)}'
        : 'Semua Tanggal';

    return Row(
      children: [
        Expanded(child: _buildQueueSearchField()),
        const SizedBox(width: 8),
        Tooltip(
          message: dateLabel,
          child: GestureDetector(
            key: const Key('home_queue_date_filter_chip'),
            onTap: widget.onPickDateRange,
            child: Container(
              height: 42,
              width: hasDateRange ? null : 42,
              padding: hasDateRange
                  ? const EdgeInsets.symmetric(horizontal: 12)
                  : EdgeInsets.zero,
              decoration: BoxDecoration(
                color: hasDateRange
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hasDateRange
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 17,
                    color: hasDateRange
                        ? const Color(0xFFFFFFFF)
                        : const Color(0xFF475569),
                  ),
                  if (hasDateRange) ...[
                    const SizedBox(width: 6),
                    Text(
                      dateLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFFFFFFF),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (hasDateRange) ...[
          const SizedBox(width: 6),
          GestureDetector(
            key: const Key('home_queue_date_reset_button'),
            onTap: widget.onResetDateRange,
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.close_rounded, size: 14, color: Color(0xFF0F172A)),
                  SizedBox(width: 4),
                  Text(
                    'Reset Tanggal',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildQueueFilterBar() {
    return SizedBox(
      height: 34,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (
              var i = 0;
              i < HomeActiveQueueSection._queueFilters.length;
              i++
            ) ...[
              if (i > 0) const SizedBox(width: 8),
              Builder(
                builder: (context) {
                  final filter = HomeActiveQueueSection._queueFilters[i];
                  final isSelected = widget.selectedQueueFilter == filter;
                  return AiryFilterPill(
                    label: filter,
                    isSelected: isSelected,
                    onTap: () {
                      if (widget.selectedQueueFilter != filter) {
                        widget.onSelectFilter(filter);
                      }
                    },
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool _matchesDateRange(Map<String, dynamic> b, DateTimeRange range) {
    final startDay = DateTime(
      range.start.year,
      range.start.month,
      range.start.day,
    );
    final endDay = DateTime(
      range.end.year,
      range.end.month,
      range.end.day,
      23,
      59,
      59,
      999,
    );
    final startAt = DateFormatter.parseLocal(b['start_at']);
    final endAt = DateFormatter.parseLocal(b['end_at']);
    final createdAt = DateFormatter.parseLocal(b['created_at']);

    if (startAt != null && endAt != null) {
      return !startAt.isAfter(endDay) && !endAt.isBefore(startDay);
    }
    final anchor = startAt ?? endAt ?? createdAt;
    if (anchor == null) return false;
    return !anchor.isBefore(startDay) && !anchor.isAfter(endDay);
  }

  List<({String name, int quantity})> _extractAddonSummaries(
    Map<String, dynamic> booking,
  ) {
    final explicitAddons = booking['addons'];
    if (explicitAddons is List && explicitAddons.isNotEmpty) {
      final result = <({String name, int quantity})>[];
      for (final raw in explicitAddons) {
        if (raw is Map) {
          final name =
              (raw['name'] ?? raw['model_name'] ?? raw['title'] ?? 'Add-on')
                  .toString()
                  .trim();
          final qty = (raw['quantity'] as num?)?.toInt() ?? 1;
          if (name.isNotEmpty) {
            result.add((name: name, quantity: qty < 1 ? 1 : qty));
          }
        }
      }
      if (result.isNotEmpty) return result;
    }

    final rawList =
        (booking['addon_items'] is List &&
            (booking['addon_items'] as List).isNotEmpty)
        ? (booking['addon_items'] as List)
        : ((booking['items'] as List?) ?? const []);

    final counts = <String, int>{};
    for (final raw in rawList) {
      if (raw is! Map) continue;
      final itemType = raw['item_type']?.toString().toLowerCase();
      final asset = raw['asset'] as Map?;
      final model = (asset?['model'] as Map?) ?? (raw['asset_model'] as Map?);
      final isAddon =
          booking['addon_items'] is List &&
              (booking['addon_items'] as List).isNotEmpty
          ? true
          : (itemType == 'addon' ||
                model?['is_addon'] == true ||
                model?['is_addon'] == 1);
      if (!isAddon) continue;

      final name =
          (raw['name'] ??
                  model?['name'] ??
                  raw['asset_name'] ??
                  asset?['asset_code'] ??
                  'Add-on')
              .toString()
              .trim();
      if (name.isEmpty) continue;
      final qty = (raw['quantity'] as num?)?.toInt() ?? 1;
      counts[name] = (counts[name] ?? 0) + (qty < 1 ? 1 : qty);
    }

    return counts.entries.map((e) => (name: e.key, quantity: e.value)).toList();
  }

  Widget _buildQueueCard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking,
    int priority, {
    GlobalKey? menuButtonKey,
  }) {
    final bookingId = _parseInt(booking['id']);
    final rawBookingCode = booking['booking_code']?.toString().trim();
    final bookingCode = (rawBookingCode != null && rawBookingCode.isNotEmpty)
        ? rawBookingCode
        : 'RC-$bookingId';
    final customer = booking['customer'] is Map
        ? (booking['customer'] as Map)
        : null;
    final customerName =
        customer?['name']?.toString() ??
        booking['customer_name']?.toString() ??
        'Pelanggan';
    final customerPhone =
        (customer?['phone'] ?? booking['customer_phone'])?.toString().trim() ??
        '';
    final customerInfoText = customerPhone.isNotEmpty
        ? '$customerName • $customerPhone'
        : customerName;

    final items = (booking['items'] as List?) ?? [];
    Map<String, dynamic>? primaryItem;
    for (final it in items) {
      if (it is Map) {
        final itMap = Map<String, dynamic>.from(it);
        final itemType = itMap['item_type']?.toString().toLowerCase();
        final assetMap = itMap['asset'] as Map?;
        final modelMap = assetMap?['model'] as Map?;
        final isAddon =
            itemType == 'addon' ||
            modelMap?['is_addon'] == true ||
            modelMap?['is_addon'] == 1;
        if (!isAddon) {
          primaryItem = itMap;
          break;
        }
      }
    }
    primaryItem ??= items.isNotEmpty && items.first is Map
        ? Map<String, dynamic>.from(items.first as Map)
        : null;

    final activeAsset =
        (booking['primary_asset'] as Map?)?.cast<String, dynamic>() ??
        (booking['active_asset'] as Map?)?.cast<String, dynamic>() ??
        (booking['asset_unit'] as Map?)?.cast<String, dynamic>() ??
        (primaryItem?['asset'] as Map?)?.cast<String, dynamic>();
    final rawModel =
        activeAsset?['model'] ??
        booking['asset_model'] ??
        primaryItem?['asset_model'];
    final model = rawModel is Map ? Map<String, dynamic>.from(rawModel) : null;
    final unitName =
        model?['name']?.toString() ??
        primaryItem?['asset_name']?.toString() ??
        booking['unit_name']?.toString() ??
        'Perangkat Sewa';

    final isFloatingUnit =
        booking['is_floating_unit'] == true ||
        ((booking['status'] == 'booked' || booking['status'] == 'reserved') &&
            booking['asset_unit_id'] == null &&
            activeAsset == null);

    final assetCode =
        (activeAsset?['asset_code'] ??
                primaryItem?['asset_code'] ??
                booking['asset_code'])
            ?.toString()
            .trim();
    final inlineUnitTag = isFloatingUnit
        ? 'Floating Unit'
        : (assetCode ?? '');

    final bizState = ref.watch(businessProvider);
    final showCollateral =
        bizState.isCollateralEnabled || hasCollateralRecord(booking);
    final rawBranchName =
        (booking['branch'] is Map
            ? (booking['branch'] as Map)['name']
            : null) ??
        booking['branch_name'] ??
        (booking['affiliate'] is Map
            ? (booking['affiliate'] as Map)['name']
            : null);
    final branchName = rawBranchName?.toString().trim() ?? '';
    final showBranchPill = bizState.isConsolidated && branchName.isNotEmpty;
    final collateralSlot = showCollateral
        ? formatCollateralSummary(booking)
        : '';

    final endAt = DateFormatter.parseLocal(booking['end_at']);
    final startAt = DateFormatter.parseLocal(booking['start_at']);
    final graceAt = DateFormatter.parseLocal(
      booking['grace_extended_until'] ?? booking['grace_expires_at'],
    );
    final addonSummaries = _extractAddonSummaries(booking);
    final nowLocal = DateTime.now();

    final statusLower = (booking['status'] ?? '').toString().toLowerCase();
    final isBookedStatus =
        statusLower == 'booked' ||
        statusLower == 'reserved' ||
        statusLower == 'confirmed' ||
        statusLower == 'waiting_handover' ||
        statusLower == 'late_pickup';
    final isNoShow = statusLower == 'no_show' || statusLower == 'expired';
    final isCancelled = statusLower == 'cancelled' || statusLower == 'canceled';
    final effectiveDeadline =
        graceAt ?? startAt?.add(const Duration(minutes: 60));
    final isOverduePickup =
        isBookedStatus &&
        (statusLower == 'late_pickup' ||
            booking['is_late_pickup'] == true ||
            booking['is_overdue_pickup'] == true ||
            (effectiveDeadline != null &&
                effectiveDeadline.isBefore(nowLocal)));
    final latePickupMinutes = (isOverduePickup && effectiveDeadline != null)
        ? nowLocal.difference(effectiveDeadline).inMinutes.clamp(1, 99999)
        : 0;

    final totalBill = CurrencyFormatter.parse(
      booking['total_bill'] ??
          booking['total_amount'] ??
          booking['grand_total'],
    );
    final returnInspection =
        booking['return_inspection'] as Map? ??
        booking['returnInspection'] as Map? ??
        {};
    final penaltyDue = CurrencyFormatter.parse(
      returnInspection['total_penalty'],
    );
    final effectiveTotal = totalBill + penaltyDue;
    final totalBillLabel =
        penaltyDue > 0 ? 'Total Tagihan (+ Denda)' : 'Total Tagihan';
    final totalBillText = CurrencyFormatter.format(effectiveTotal);

    final paymentStatus = (booking['payment_status'] ?? 'paid')
        .toString()
        .toLowerCase();
    final isPaid = paymentStatus == 'paid';

    final isOverdue = priority == 1;
    final isReturned = statusLower == 'returned' || statusLower == 'completed';
    final hasUnpaidPenalty = isReturned && !isPaid;

    final String pillText;
    final Color pillBg;
    final Color pillFg;
    if (isReturned) {
      pillText = hasUnpaidPenalty ? 'SELESAI (DENDA BELUM LUNAS)' : 'SELESAI';
      pillBg = hasUnpaidPenalty
          ? const Color(0xFFFFFBEB)
          : const Color(0xFFF1F5F9);
      pillFg = hasUnpaidPenalty
          ? const Color(0xFFB45309)
          : const Color(0xFF475569);
    } else if (isCancelled) {
      pillText = 'DIBATALKAN';
      pillBg = const Color(0xFFF1F5F9);
      pillFg = const Color(0xFF64748B);
    } else if (statusLower == 'expired') {
      pillText = 'KEDALUWARSA';
      pillBg = const Color(0xFFFEF2F2);
      pillFg = const Color(0xFFB91C1C);
    } else if (isNoShow) {
      pillText = 'NO-SHOW';
      pillBg = const Color(0xFFFEF2F2);
      pillFg = const Color(0xFFB91C1C);
    } else if (isOverduePickup) {
      pillText = latePickupMinutes >= 60
          ? 'Terlambat Ambil (+${latePickupMinutes ~/ 60}j ${latePickupMinutes % 60}m)'
          : (latePickupMinutes > 0
                ? 'Terlambat Ambil (+${latePickupMinutes}m)'
                : 'Terlambat Ambil');
      pillBg = const Color(0xFFFEF2F2);
      pillFg = const Color(0xFFB91C1C);
    } else if (isBookedStatus) {
      pillText = 'Booking';
      pillBg = const Color(0xFFFFFBEB);
      pillFg = const Color(0xFFB45309);
    } else if (isOverdue) {
      pillText = endAt != null
          ? DateFormatter.formatRelative(endAt)
          : 'Terlambat';
      pillBg = const Color(0xFFFEF2F2);
      pillFg = const Color(0xFFB91C1C);
    } else if (priority == 2) {
      pillText = 'Jatuh Tempo';
      pillBg = const Color(0xFFFFFBEB);
      pillFg = const Color(0xFFB45309);
    } else {
      pillText = endAt != null ? DateFormatter.formatRelative(endAt) : 'Aktif';
      pillBg = const Color(0xFFECFDF5);
      pillFg = const Color(0xFF047857);
    }

    final categoryIcon = RentalQueueActions.getItemCategoryIcon(
      model: model,
      asset: activeAsset,
      primaryItem: primaryItem,
    );
    final thumbnailFallbackIcon =
        isFloatingUnit &&
            (categoryIcon == Icons.flight_takeoff_rounded ||
                categoryIcon == Icons.devices_other_rounded ||
                categoryIcon == Icons.inventory_2_outlined)
        ? Icons.inventory_2_outlined
        : categoryIcon;

    final isTablet = context.isTablet;
    return Container(
      margin: isTablet ? EdgeInsets.zero : const EdgeInsets.only(bottom: 12),
      padding: isTablet
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
          : const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(isTablet ? 14 : 16),
        border: Border.all(
          color: isOverdue ? const Color(0xFFFCA5A5) : const Color(0xFFE2E8F0),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          // 1. Top Header Row: Tabular Monospace Booking Code, Optional Branch Pill & Soft Status Badge
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        bookingCode,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          fontFamily: 'monospace',
                          fontFeatures: [FontFeature.tabularFigures()],
                          color: Color(0xFF475569),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (showBranchPill) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Container(
                          key: Key('home_queue_branch_pill_$bookingId'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.storefront_outlined,
                                size: 11,
                                color: Color(0xFF475569),
                              ),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  branchName,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF334155),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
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
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: StatusBadge(
                      label: pillText,
                      textColor: pillFg,
                      backgroundColor: pillBg,
                      borderRadius: 8,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          // 2. Single-Line Schedule Row
          if (isBookedStatus && startAt != null) ...[
            const SizedBox(height: 5),
            Text(
              'Ambil: ${DateFormatter.formatFull(startAt)}${graceAt != null ? ' • Batas ${DateFormatter.formatTime(graceAt)}' : ''}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ] else if (endAt != null) ...[
            const SizedBox(height: 5),
            Text(
              'Kembali: ${DateFormatter.formatFull(endAt)}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 12),

          // 3. Asset & Customer Info Block
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: UnitThumbnail(
                  imageUrl: extractUnitImageUrl(
                    model: model,
                    asset: activeAsset,
                    primaryItem: primaryItem,
                    booking: booking,
                  ),
                  fallbackIcon: thumbnailFallbackIcon,
                  size: 52,
                  iconSize: 24,
                  iconColor: AppColors.inkMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            unitName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (inlineUnitTag.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              inlineUnitTag,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppColors.inkMuted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      (showCollateral && collateralSlot.isNotEmpty)
                          ? '$customerName • $collateralSlot'
                          : customerInfoText,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
            ],
          ),

          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          const Divider(height: 24, thickness: 1, color: Color(0xFFF1F5F9)),

          // 4. Flat Total Row + Prominent Sisa Tagihan Pill (when unpaid balance > 0)
          Builder(
            builder: (_) {
              final remainingBalance = calculateBookingRemainingBalance(
                booking,
              );
              final showRemainingBadge =
                  !isNoShow && !isCancelled && remainingBalance > 0;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        totalBillLabel,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.inkMuted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isBookedStatus &&
                                    paymentStatus == 'partial') ...[
                                  Container(
                                    margin: const EdgeInsets.only(right: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFFBEB),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'DP',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFB45309),
                                      ),
                                    ),
                                  ),
                                ],
                                Text(
                                  totalBillText,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                    letterSpacing: -0.2,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (showRemainingBadge) ...[
                    const SizedBox(height: 8),
                    Container(
                      key: Key('home_queue_remaining_balance_$bookingId'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 14,
                            color: Color(0xFFB91C1C),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Sisa Tagihan: ${CurrencyFormatter.format(remainingBalance)}${addonSummaries.isNotEmpty ? ' • ${addonSummaries.length} add-on' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFB91C1C),
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (!showRemainingBadge && addonSummaries.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '+ Add-on: ${addonSummaries.map((a) => '${a.name}${a.quantity > 1 ? ' (${a.quantity}x)' : ''}').join(', ')}',
                      key: const Key('queue_card_addons_summary'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.inkMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              );
            },
          ),

          const SizedBox(height: 12),

          // Unified 3-element Action Row: [ Rincian ] [ Primary Action ] [ ⋮ ]
          Builder(
            builder: (context) {
              final statusStr = (booking['status'] ?? '')
                  .toString()
                  .toLowerCase();
              final isNoShowLike =
                  statusStr == 'no_show' || statusStr == 'expired';
              final isCompleted =
                  isReturned ||
                  statusStr == 'completed' ||
                  statusStr == 'cancelled' ||
                  statusStr == 'canceled' ||
                  isNoShowLike;
              final isAwaitingHandover =
                  statusStr == 'pending' ||
                  statusStr == 'confirmed' ||
                  statusStr == 'waiting_handover' ||
                  statusStr == 'late_pickup' ||
                  statusStr == 'booked' ||
                  statusStr == 'reserved';

              final String primaryLabel;
              final VoidCallback onPrimaryTap;
              final Color primaryColor;

              if (isNoShowLike || isCancelled) {
                primaryLabel = isCancelled
                    ? 'Rincian Batal'
                    : 'Rincian No-Show';
                primaryColor = const Color(0xFF0F172A);
                onPrimaryTap = () => RentalQueueActions.openTransactionDetail(
                  context,
                  ref,
                  booking,
                );
              } else if (isCompleted) {
                primaryLabel = 'Cetak Struk';
                primaryColor = const Color(0xFF0F172A);
                onPrimaryTap = () => RentalQueueActions.printBookingReceipt(
                  context,
                  ref,
                  booking,
                );
              } else if (isAwaitingHandover) {
                primaryLabel = 'Serahkan Unit';
                primaryColor = const Color(0xFF0F172A);
                onPrimaryTap = () => RentalQueueActions.handleHandoverUnit(
                  context,
                  ref,
                  booking,
                );
              } else {
                primaryLabel = 'Kembalikan';
                primaryColor = isOverdue
                    ? AppColors.danger
                    : const Color(0xFF0F172A);
                onPrimaryTap = () =>
                    RentalQueueActions.openReturnWizard(context, ref, booking);
              }

              final actionHeight = isTablet ? 36.0 : 40.0;
              final actionGap = isTablet ? 6.0 : 8.0;
              final actionFontSize = isTablet ? 12.0 : 12.5;
              return Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: SizedBox(
                      height: actionHeight,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFFFFF),
                          foregroundColor: const Color(0xFF0F172A),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () =>
                            RentalQueueActions.openTransactionDetail(
                              context,
                              ref,
                              booking,
                            ),
                        child: Text(
                          'Rincian',
                          style: TextStyle(
                            fontSize: actionFontSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: actionGap),
                  Expanded(
                    flex: 6,
                    child: SizedBox(
                      height: actionHeight,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryColor,
                          foregroundColor: const Color(0xFFFFFFFF),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          elevation: 0,
                        ),
                        onPressed: onPrimaryTap,
                        child: Text(
                          primaryLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: actionFontSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: actionGap),
                  SizedBox(
                    key: menuButtonKey,
                    width: actionHeight,
                    height: actionHeight,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFFFFF),
                        foregroundColor: const Color(0xFF475569),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () =>
                          RentalQueueActions.showOverflowActionsSheet(
                            context,
                            ref,
                            booking,
                          ),
                      child: const Icon(Icons.more_vert_rounded, size: 18),
                    ),
                  ),
                ],
              );
            },
          ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final queueAsync = ref.watch(dashboardQueueBookingsProvider);
    final guideTrigger = ref.watch(firstBookingMenuGuideProvider);
    final limitLabel = widget.queueLimit == -1
        ? 'Semua'
        : '${widget.queueLimit}';

    return Column(
      key: widget.sectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Section Header: Antrean Sewa Cabang + Limit Selector
        Row(
          children: [
            Expanded(
              child: Text(
                'Antrean Sewa Cabang',
                style: TextStyle(
                  fontSize: context.isTablet ? 17 : 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                  letterSpacing: -0.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              key: const Key('home_queue_limit_selector'),
              onTap: widget.onShowLimitSheet,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Tampil: $limitLabel',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF64748B),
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
              ),
            ),
          ],
        ),
        if (widget.selectedQueueFilter != 'Semua') ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              onTap: () => widget.onSelectFilter('Semua'),
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  'Tampilkan Semua',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (context.isWide)
          Row(
            children: [
              Expanded(child: _buildQueueFilterBar()),
              const SizedBox(width: 16),
              SizedBox(width: 360, child: _buildQueueSearchAndDateRow()),
            ],
          )
        else ...[
          _buildQueueSearchAndDateRow(),
          const SizedBox(height: 10),
          _buildQueueFilterBar(),
        ],
        const SizedBox(height: 14),

        queueAsync.when(
          loading: () => const SkeletonPulseWrapper(
            child: RentalQueueListSkeleton(
              count: 3,
              shrinkWrap: true,
              physics: NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
            ),
          ),
          error: (e, _) => Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tidak dapat memuat antrean: ${ApiClient.extractErrorMessage(e)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () => ref.refresh(dashboardQueueBookingsProvider),
                  child: const Text(
                    'Muat Ulang',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          data: (bookings) {
            final now = DateTime.now();
            var filteredBookings = List<Map<String, dynamic>>.from(bookings);

            if (widget.selectedQueueFilter != 'Semua') {
              filteredBookings = filteredBookings.where((b) {
                final priority = getBookingPriority(b, now);
                final status = (b['status'] ?? '').toString().toLowerCase();
                switch (widget.selectedQueueFilter) {
                  case 'Terlambat':
                    return priority == 1;
                  case 'Hari Ini':
                    return priority == 2;
                  case 'Booking':
                    return priority == 3;
                  case 'Selesai':
                    return status == 'returned' || status == 'completed';
                  default:
                    return true;
                }
              }).toList();
            }

            if (widget.selectedDateRange != null) {
              filteredBookings = filteredBookings
                  .where((b) => _matchesDateRange(b, widget.selectedDateRange!))
                  .toList();
            }

            if (widget.searchQuery.isNotEmpty) {
              final q = widget.searchQuery.toLowerCase();
              filteredBookings = filteredBookings.where((b) {
                final code = (b['booking_code'] ?? '').toString().toLowerCase();
                final name =
                    (b['customer']?['name'] ?? b['customer_name'] ?? '')
                        .toString()
                        .toLowerCase();
                final phone =
                    (b['customer']?['phone'] ?? b['customer_phone'] ?? '')
                        .toString()
                        .toLowerCase();
                final items = (b['items'] as List?) ?? [];
                final itemNames = items
                    .map((it) {
                      if (it is Map) {
                        final asset = it['asset'] as Map?;
                        final model = asset?['model'] as Map?;
                        return [
                          model?['name'] ?? it['asset_name'] ?? '',
                          asset?['asset_code'] ?? '',
                          asset?['serial_number'] ?? '',
                        ].join(' ').toLowerCase();
                      }
                      return '';
                    })
                    .join(' ');
                final unitName = (b['unit_name'] ?? '')
                    .toString()
                    .toLowerCase();
                return code.contains(q) ||
                    name.contains(q) ||
                    phone.contains(q) ||
                    itemNames.contains(q) ||
                    unitName.contains(q);
              }).toList();
            }

            if (filteredBookings.isEmpty) {
              _latestGuideTargetBooking = null;
              final hasSearch = widget.searchQuery.isNotEmpty;
              final hasStatusFilter = widget.selectedQueueFilter != 'Semua';
              final hasDateFilter = widget.selectedDateRange != null;
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 24,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Icon(
                      hasSearch
                          ? Icons.search_off_rounded
                          : Icons.inbox_outlined,
                      size: 32,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      hasSearch
                          ? 'Tidak ditemukan transaksi sewa dengan kata kunci "${widget.searchQuery}".'
                          : hasDateFilter
                          ? 'Tidak ada transaksi sewa pada rentang tanggal yang dipilih.'
                          : hasStatusFilter
                          ? 'Tidak ada transaksi sewa pada kategori "${widget.selectedQueueFilter}".'
                          : 'Belum ada antrean sewa aktif di cabang ini.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (hasSearch || hasStatusFilter || hasDateFilter) ...[
                      const SizedBox(height: 10),
                      TextButton.icon(
                        onPressed: widget.onResetFilters,
                        icon: const Icon(Icons.refresh_rounded, size: 14),
                        label: Text(
                          hasSearch ? 'Reset Pencarian' : 'Reset Filter',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }

            // Action-Priority Sorting Hierarchy
            filteredBookings.sort(
              (a, b) => bookingPriorityComparator(a, b, now),
            );

            final totalFilteredCount = filteredBookings.length;
            final visibleBookings =
                (widget.queueLimit > 0 &&
                    totalFilteredCount > widget.queueLimit)
                ? filteredBookings.take(widget.queueLimit).toList()
                : filteredBookings;

            final guideTargetIndex = resolveBookingGuideTargetIndex(
              visibleBookings,
              preferredBookingId: guideTrigger?.bookingId,
            );
            final targetBooking = guideTargetIndex != null
                ? visibleBookings[guideTargetIndex]
                : null;
            _latestGuideTargetBooking = targetBooking;
            if (guideTrigger != null && targetBooking != null) {
              _scheduleFirstBookingMenuGuide(targetBooking);
            }

            final queueColumns = context.isWide
                ? 3
                : (context.isTablet ? 2 : 1);

            final isTablet = context.isTablet;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ResponsiveWrapGrid(
                  columns: queueColumns,
                  spacing: 12,
                  runSpacing: isTablet ? 12 : 0,
                  equalHeightRows: isTablet,
                  children: [
                    for (var i = 0; i < visibleBookings.length; i++)
                      _buildQueueCard(
                        context,
                        ref,
                        visibleBookings[i],
                        getBookingPriority(visibleBookings[i], now),
                        menuButtonKey: i == guideTargetIndex
                            ? _effectiveMenuButtonKey
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Menampilkan ${visibleBookings.length} dari $totalFilteredCount antrean',
                  key: const Key('home_queue_summary_text'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (bookings.length >= 50) ...[
                  const SizedBox(height: 6),
                  TextButton(
                    key: const Key('home_queue_open_full_history_button'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const BookingsScreen(),
                        ),
                      );
                    },
                    child: const Text(
                      'Menampilkan 50 transaksi terbaru • Cari lengkap di Riwayat Sewa',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}
