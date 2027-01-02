import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../core/widgets/skeleton_loading.dart';
import '../../../../shared/widgets/airy_filter_pill.dart';
import '../../../../shared/widgets/dock_aware_scaffold.dart';
import '../../../../shared/widgets/responsive_layout.dart';
import '../../../auth/providers/business_provider.dart';
import '../../providers/cashier_provider.dart';
import 'cash_drawer_shift_modal.dart';
import 'shift_detail_modal.dart';

/// Top-level Shift Audit History view (`Riwayat Shift` tab).
///
/// Renders full untruncated shift codes, spacious 2×2 tabular metric grids,
/// and clean icon-free secondary actions (`Lihat Rekap` & `Cetak Ulang Struk`).
class ShiftHistoryView extends ConsumerStatefulWidget {
  final bool embedded;

  const ShiftHistoryView({super.key, this.embedded = false});

  @override
  ConsumerState<ShiftHistoryView> createState() => _ShiftHistoryViewState();
}

class _ShiftHistoryViewState extends ConsumerState<ShiftHistoryView> {
  static const int _pageSize = 50;

  final List<Map<String, dynamic>> _extraShifts = [];
  int _currentPage = 1;
  bool? _hasMore;
  bool _isLoadingMore = false;
  String? _lastScopeKey;

  void _resetPagination() {
    _extraShifts.clear();
    _currentPage = 1;
    _hasMore = null;
    _isLoadingMore = false;
  }

  Future<void> _loadMoreShifts(List<Map<String, dynamic>> pageOneShifts) async {
    if (_isLoadingMore || _hasMore == false) return;
    final requestScopeKey = _lastScopeKey;
    setState(() => _isLoadingMore = true);
    try {
      final bizState = ref.read(businessProvider);
      final posBranchFilter = ref.read(posFilterBranchIdProvider);
      final dateRange = ref.read(shiftHistoryDateRangeProvider);
      final repo = ref.read(cashierRepositoryProvider);

      final bool isConsolidated =
          posBranchFilter == -1 ||
          (posBranchFilter == null && bizState.activeBranchId == null);
      final int? effectiveBranchId = isConsolidated
          ? null
          : (posBranchFilter ?? bizState.activeBranchId);

      final nextPage = _currentPage + 1;
      final res = await repo.fetchShiftHistoryPaginated(
        branchId: effectiveBranchId,
        allBranches: isConsolidated,
        startDate: dateRange.startDate,
        endDate: dateRange.endDate,
        page: nextPage,
        perPage: _pageSize,
      );
      if (!mounted || _lastScopeKey != requestScopeKey) return;

      final existingIds = <dynamic>{
        for (final s in pageOneShifts)
          if (s['id'] != null) s['id'],
        for (final s in _extraShifts)
          if (s['id'] != null) s['id'],
      };
      final uniqueNew = res.items.where((item) {
        final id = item['id'];
        return id == null || existingIds.add(id);
      }).toList();

      setState(() {
        _currentPage = nextPage;
        _hasMore = res.hasMore && uniqueNew.isNotEmpty;
        _extraShifts.addAll(uniqueNew);
        _isLoadingMore = false;
      });
    } catch (e) {
      if (!mounted || _lastScopeKey != requestScopeKey) return;
      setState(() => _isLoadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Gagal memuat riwayat shift lainnya: ${ApiClient.extractErrorMessage(e)}',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bizState = ref.watch(businessProvider);
    final posBranchFilter = ref.watch(posFilterBranchIdProvider);
    final dateRange = ref.watch(shiftHistoryDateRangeProvider);
    final scopeKey =
        '${bizState.activeBusinessId}|${bizState.activeBranchId}|$posBranchFilter|${dateRange.startDate}|${dateRange.endDate}';
    if (_lastScopeKey != null && _lastScopeKey != scopeKey) {
      _resetPagination();
    }
    _lastScopeKey = scopeKey;

    final shiftHistoryAsync = ref.watch(shiftHistoryProvider);

    return ColoredBox(
      color: Colors.white,
      child: RefreshIndicator(
        onRefresh: () async {
          setState(_resetPagination);
          ref.invalidate(shiftHistoryProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            context.isTablet ? 28 : 0,
            context.isTablet ? 18 : 12,
            context.isTablet ? 28 : 0,
            widget.embedded
                ? (ResponsiveNavigationScope.hasBottomDockOf(context)
                    ? kDockHeight + 24
                    : 36)
                : 100,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildShiftHistoryDateFilterChips(),
              SizedBox(height: context.isTablet ? 18 : 14),
              shiftHistoryAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: ShiftHistoryTabSkeleton(count: 4),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.dangerLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Gagal memuat riwayat shift:\n$e',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Coba Lagi'),
                          onPressed: () => ref.refresh(shiftHistoryProvider),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (shifts) {
                  if (shifts.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Container(
                        padding: const EdgeInsets.all(32),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: const Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 36,
                                color: Color(0xFF94A3B8),
                              ),
                              SizedBox(height: 10),
                              Text(
                                'Belum ada riwayat shift yang ditutup untuk rentang waktu ini.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  final seenIds = <dynamic>{};
                  final allShifts = <Map<String, dynamic>>[];
                  for (final s in [...shifts, ..._extraShifts]) {
                    final id = s['id'];
                    if (id == null || seenIds.add(id)) {
                      allShifts.add(s);
                    }
                  }
                  final showLoadMore =
                      _hasMore == true ||
                      (_hasMore == null && shifts.length >= _pageSize);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: context.isTablet ? 0 : 16,
                        ),
                        child: ResponsiveWrapGrid(
                          columns: context.isWide ? 2 : 1,
                          spacing: 16,
                          runSpacing: 16,
                          children: [
                            for (final shift in allShifts)
                              _buildShiftHistoryCard(shift),
                          ],
                        ),
                      ),
                      if (showLoadMore)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                          child: OutlinedButton(
                            key: const Key('shift_history_load_more_button'),
                            onPressed: _isLoadingMore
                                ? null
                                : () => _loadMoreShifts(shifts),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(double.infinity, 44),
                              foregroundColor: const Color(0xFF0F172A),
                              side: const BorderSide(color: Color(0xFFE2E8F0)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: _isLoadingMore
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF0F172A),
                                    ),
                                  )
                                : const Text(
                                    'Muat Lebih Banyak',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildShiftHistoryCard(Map<String, dynamic> shift) {
    final shiftNum = shift['shift_number'] ?? 'SHF-${shift['id'] ?? ''}';
    final cashier =
        shift['cashier_name'] ?? shift['cashier']?['name'] ?? 'Kasir';
    final openedAtStr = shift['opened_at'] ?? shift['created_at'];
    final closedAtStr = shift['closed_at'] ?? shift['updated_at'];
    final openedAt = DateFormatter.parseLocal(openedAtStr);
    final closedAt = DateFormatter.parseLocal(closedAtStr);

    final String openedDateTimeStr;
    if (openedAt != null && closedAt != null) {
      openedDateTimeStr =
          '${DateFormatter.formatIndonesianShort(openedAt)}, ${DateFormatter.formatTime(openedAt)} - ${DateFormatter.formatTime(closedAt)}';
    } else if (openedAt != null) {
      openedDateTimeStr =
          '${DateFormatter.formatIndonesianShort(openedAt)}, ${DateFormatter.formatTime(openedAt)}';
    } else {
      openedDateTimeStr = '-';
    }

    final metrics = parseClosingShiftMetrics(shift);
    final openingFloat = metrics.openingFloat;
    final totalRevenue = metrics.totalRevenue;
    final actual = metrics.actual;
    final diff = metrics.diff;

    final isSesuai = diff.abs() < 1;
    final isKurang = diff < -1;

    final String statusLabel;
    final Color statusColor;
    final Color statusBg;
    final Color statusBorder;
    if (isSesuai) {
      statusLabel = 'Sesuai';
      statusColor = const Color(0xFF047857);
      statusBg = const Color(0xFFECFDF5);
      statusBorder = const Color(0xFFA7F3D0);
    } else if (isKurang) {
      statusLabel = 'Kurang: ${CurrencyFormatter.format(diff.abs())}';
      statusColor = const Color(0xFFB91C1C);
      statusBg = const Color(0xFFFEF2F2);
      statusBorder = const Color(0xFFFECACA);
    } else {
      statusLabel = 'Lebih: ${CurrencyFormatter.format(diff)}';
      statusColor = const Color(0xFFC2410C);
      statusBg = const Color(0xFFFFF7ED);
      statusBorder = const Color(0xFFFED7AA);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Full untruncated Shift Code + Status Badge
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  'Shift #$shiftNum',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: statusBorder, width: 1),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Kasir: $cashier • $openedDateTimeStr',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 12),

          // Spacious 2×2 Metric Grid (Row 1: Modal Awal & Penjualan; Row 2: Kas Terhitung & Selisih)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
            ),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildMetricCell(
                        label: 'Modal Awal',
                        value: CurrencyFormatter.format(openingFloat),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildMetricCell(
                        label: 'Total Pendapatan',
                        value: CurrencyFormatter.format(totalRevenue),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildMetricCell(
                        label: 'Kas Terhitung',
                        value: CurrencyFormatter.format(actual),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildMetricCell(
                        label: 'Selisih',
                        value: CurrencyFormatter.format(diff),
                        valueColor: isSesuai
                            ? const Color(0xFF059669)
                            : (isKurang
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFC2410C)),
                        isBold: true,
                      ),
                    ),
                  ],
                ),
                if (metrics.paymentBreakdown.isNotEmpty) ...[
                  const Divider(
                    height: 18,
                    thickness: 1,
                    color: Color(0xFFE2E8F0),
                  ),
                  Column(
                    key: Key('shift_history_payment_breakdown_${shift['id'] ?? shiftNum}'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'RINCIAN PEMBAYARAN',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (var i = 0; i < metrics.paymentBreakdown.length; i++) ...[
                        if (i > 0) const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                metrics.paymentBreakdown[i].transactionCount > 0
                                    ? '${metrics.paymentBreakdown[i].label} (${metrics.paymentBreakdown[i].transactionCount}x)'
                                    : metrics.paymentBreakdown[i].label,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF475569),
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              CurrencyFormatter.format(
                                metrics.paymentBreakdown[i].net,
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F172A),
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Clean Icon-Free Secondary Actions: Lihat Rekap & Cetak Ulang Struk
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0F172A),
                      side: const BorderSide(
                        color: Color(0xFFE2E8F0),
                        width: 1,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => showShiftDetailModal(context, ref, shift),
                    child: const Text(
                      'Lihat Rekap',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0F172A),
                      side: const BorderSide(
                        color: Color(0xFFE2E8F0),
                        width: 1,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () =>
                        reprintShiftClosingReceipt(context, ref, shift),
                    child: const Text(
                      'Cetak Ulang Struk',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCell({
    required String label,
    required String value,
    Color? valueColor,
    bool isBold = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
            fontSize: 13.5,
            color: valueColor ?? const Color(0xFF0F172A),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildShiftHistoryDateFilterChips() {
    final dateState = ref.watch(shiftHistoryDateRangeProvider);
    final activeLabel = dateState.label;

    return SizedBox(
      height: 34,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: context.isTablet ? 0 : 16),
        child: Row(
          children: [
            AiryFilterPill(
              label: '7 Hari Terakhir',
              isSelected: activeLabel == '7 Hari Terakhir',
              onTap: () {
                final now = DateTime.now();
                final start = now
                    .subtract(const Duration(days: 6))
                    .toIso8601String()
                    .substring(0, 10);
                final end = now.toIso8601String().substring(0, 10);
                ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                      label: '7 Hari Terakhir',
                      startDate: start,
                      endDate: end,
                    );
              },
            ),
            const SizedBox(width: 8),
            AiryFilterPill(
              label: 'Hari Ini',
              isSelected: activeLabel == 'Hari Ini',
              onTap: () {
                final nowStr = DateTime.now().toIso8601String().substring(0, 10);
                ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                      label: 'Hari Ini',
                      startDate: nowStr,
                      endDate: nowStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            AiryFilterPill(
              label: 'Kemarin',
              isSelected: activeLabel == 'Kemarin',
              onTap: () {
                final now = DateTime.now();
                final yesterday = DateTime(now.year, now.month, now.day - 1);
                final yStr = yesterday.toIso8601String().substring(0, 10);
                ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                      label: 'Kemarin',
                      startDate: yStr,
                      endDate: yStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            AiryFilterPill(
              label: 'Bulan Ini',
              isSelected: activeLabel == 'Bulan Ini',
              onTap: () {
                final now = DateTime.now();
                final startOfMonth = DateTime(
                  now.year,
                  now.month,
                  1,
                ).toIso8601String().substring(0, 10);
                final todayStr = now.toIso8601String().substring(0, 10);
                ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                      label: 'Bulan Ini',
                      startDate: startOfMonth,
                      endDate: todayStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            _buildCustomShiftHistoryDateFilterChip(activeLabel),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomShiftHistoryDateFilterChip(String activeLabel) {
    final isCustom = activeLabel != '7 Hari Terakhir' &&
        activeLabel != 'Hari Ini' &&
        activeLabel != 'Kemarin' &&
        activeLabel != 'Bulan Ini';
    return AiryFilterPill(
      label: isCustom ? activeLabel : 'Kustom',
      isSelected: isCustom,
      leadingIcon: Icons.date_range_outlined,
      onTap: () async {
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2024),
          lastDate: DateTime.now().add(const Duration(days: 30)),
          builder: (context, child) {
            return Theme(
              data: Theme.of(context).copyWith(
                colorScheme: const ColorScheme.light(
                  primary: Color(0xFF0F172A),
                  onPrimary: Colors.white,
                  surface: Colors.white,
                  onSurface: Color(0xFF0F172A),
                ),
              ),
              child: child!,
            );
          },
        );
        if (!mounted || picked == null) return;
        final startStr = picked.start.toIso8601String().substring(0, 10);
        final endStr = picked.end.toIso8601String().substring(0, 10);
        ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
              label: DateFormatter.formatIndonesianRange(
                picked.start,
                picked.end,
              ),
              startDate: startStr,
              endDate: endStr,
            );
      },
    );
  }
}
