import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../shared/widgets/dock_aware_scaffold.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../auth/providers/business_provider.dart';
import '../providers/cashier_provider.dart';
import 'widgets/report_shared_widgets.dart';

/// Dedicated Revenue Report Screen (`RevenueReportScreen`) & embeddable `RevenueReportView`.
///
/// Provides owner and multi-branch daily revenue analytics (`Omset` tab):
/// - Date Filter Strip (`Hari Ini`, `Minggu Ini`, `Bulan Ini`, `Kustom`)
/// - Hero Daily Revenue Card (`#0F172A`, Indonesian date format, Tunai & Non-Tunai split)
/// - Sumber Pendapatan (hairline card with neutral icons)
/// - Kontribusi Omset per Cabang (shown when multi-branch & viewing "Semua Cabang")
/// - Rincian Metode Pembayaran (exclusive to Omset)
/// - Transaksi Terbaru (exclusive to Omset)
class RevenueReportScreen extends StatelessWidget {
  const RevenueReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 16,
        title: const Row(
          children: [
            Text(
              'Laporan Pendapatan',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: Color(0xFF0F172A),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ReportBranchScopePill(),
              ),
            ),
          ],
        ),
      ),
      body: const RevenueReportView(),
    );
  }
}

/// Embeddable Daily Revenue (`Omset`) view used in [RevenueReportScreen] and [FinancialHubScreen].
class RevenueReportView extends ConsumerStatefulWidget {
  final bool embedded;

  const RevenueReportView({super.key, this.embedded = false});

  @override
  ConsumerState<RevenueReportView> createState() => _RevenueReportViewState();
}

class _RevenueReportViewState extends ConsumerState<RevenueReportView> {
  @override
  Widget build(BuildContext context) {
    final bizState = ref.watch(businessProvider);
    final closingAsync = ref.watch(closingSummaryProvider);
    final currentShiftAsync = bizState.isCurrentUserOwner
        ? const AsyncValue<Map<String, dynamic>>.data(<String, dynamic>{})
        : ref.watch(currentShiftProvider);
    final posBranchFilter = ref.watch(posFilterBranchIdProvider);
    final dateState = ref.watch(posDateRangeProvider);

    final activeBiz = bizState.businesses
        .where((b) => b['id'] == bizState.activeBusinessId)
        .firstOrNull;
    final rawBranches = (activeBiz?['branches'] as List?) ?? [];
    final List<Map<String, dynamic>> branches = rawBranches
        .whereType<Map>()
        .map((b) => Map<String, dynamic>.from(b))
        .toList();

    final bool isConsolidated = posBranchFilter == -1 ||
        (posBranchFilter == null && bizState.activeBranchId == null);

    return ColoredBox(
      color: Colors.white,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(closingSummaryProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            context.isTablet ? 12 : 0,
            12,
            context.isTablet ? 12 : 0,
            widget.embedded
                ? (ResponsiveNavigationScope.hasBottomDockOf(context)
                    ? kDockHeight + 24
                    : 28)
                : 80,
          ),
          child: ResponsiveContentBox(
            maxWidth: 1120,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. TOP HORIZONTAL DATE FILTER STRIP
                _buildTopFilterBar(dateState),
                const SizedBox(height: 14),

              // 2. MAIN REVENUE CONTENT
              closingAsync.when(
                loading: () => RevenueReportSkeleton(
                  showBranchContribution:
                      branches.length > 1 && isConsolidated,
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
                          'Gagal memuat laporan pendapatan:\n$e',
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
                          onPressed: () => ref.refresh(closingSummaryProvider),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (data) {
                  final recon = data['cash_reconciliation'] is Map
                      ? (data['cash_reconciliation'] as Map)
                      : const {};
                  final reconShift = recon['active_shift'] is Map
                      ? (recon['active_shift'] as Map)
                      : null;
                  final shiftPayload = currentShiftAsync.asData?.value;
                  final dynamic rawShift =
                      shiftPayload?['shift'] ?? shiftPayload?['data']?['shift'];
                  final currentShift = rawShift is Map ? rawShift : reconShift;
                  final hasOpenShift =
                      currentShift != null && currentShift['status'] == 'open';
                  final isBlindClose = !bizState.isCurrentUserOwner &&
                      (data['is_blind_close'] == true ||
                          recon['is_blind_close'] == true ||
                          (hasOpenShift && currentShift['is_blind_close'] == true));

                  return _buildRevenueContent(
                    data: data,
                    branches: branches,
                    isConsolidated: isConsolidated,
                    dateState: dateState,
                    isBlindClose: isBlindClose,
                  );
                },
              ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // 1. TOP DATE FILTER STRIP (Hari Ini, Minggu Ini, Bulan Ini, Kustom)
  // =========================================================================
  Widget _buildTopFilterBar(PosDateRangeState dateState) {
    final activeLabel = dateState.label;

    return SizedBox(
      height: 34,
      child: SingleChildScrollView(
        key: const Key('omset_date_filter_strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            ReportFilterPill(
              label: 'Hari Ini',
              isSelected: activeLabel == 'Hari Ini',
              onTap: () {
                final nowStr = DateTime.now().toIso8601String().substring(0, 10);
                ref.read(posDateRangeProvider.notifier).setDateRange(
                      label: 'Hari Ini',
                      startDate: nowStr,
                      endDate: nowStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            ReportFilterPill(
              label: 'Minggu Ini',
              isSelected: activeLabel == 'Minggu Ini',
              onTap: () {
                final now = DateTime.now();
                final startOfWeek =
                    now.subtract(Duration(days: now.weekday - 1));
                final sStr = startOfWeek.toIso8601String().substring(0, 10);
                final eStr = now.toIso8601String().substring(0, 10);
                ref.read(posDateRangeProvider.notifier).setDateRange(
                      label: 'Minggu Ini',
                      startDate: sStr,
                      endDate: eStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            ReportFilterPill(
              label: 'Bulan Ini',
              isSelected: activeLabel == 'Bulan Ini',
              onTap: () {
                final now = DateTime.now();
                final startOfMonth = DateTime(now.year, now.month, 1)
                    .toIso8601String()
                    .substring(0, 10);
                final todayStr = now.toIso8601String().substring(0, 10);
                ref.read(posDateRangeProvider.notifier).setDateRange(
                      label: 'Bulan Ini',
                      startDate: startOfMonth,
                      endDate: todayStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            _buildCustomDateFilterChip(activeLabel),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomDateFilterChip(String activeLabel) {
    final isCustom = activeLabel != 'Hari Ini' &&
        activeLabel != 'Minggu Ini' &&
        activeLabel != 'Bulan Ini';

    return ReportFilterPill(
      label: isCustom ? activeLabel : 'Kustom',
      isSelected: isCustom,
      leadingIcon: Icons.date_range_outlined,
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(now.year - 2),
          lastDate: now,
          initialDateRange: DateTimeRange(
            start: now.subtract(const Duration(days: 7)),
            end: now,
          ),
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

        if (picked != null) {
          final sStr = picked.start.toIso8601String().substring(0, 10);
          final eStr = picked.end.toIso8601String().substring(0, 10);
          final customLabel =
              DateFormatter.formatIndonesianRange(picked.start, picked.end);
          ref.read(posDateRangeProvider.notifier).setDateRange(
                label: customLabel,
                startDate: sStr,
                endDate: eStr,
              );
        }
      },
    );
  }

  // =========================================================================
  // 2. REVENUE CONTENT BODY
  // =========================================================================
  Widget _buildRevenueContent({
    required Map<String, dynamic> data,
    required List<Map<String, dynamic>> branches,
    required bool isConsolidated,
    required PosDateRangeState dateState,
    required bool isBlindClose,
  }) {
    final totalRev = CurrencyFormatter.parse(data['total_revenue']);
    final totalTx =
        int.tryParse(data['total_transactions']?.toString() ?? '0') ?? 0;
    final Map<String, dynamic> breakdown = data['breakdown_by_method'] is Map
        ? Map<String, dynamic>.from(data['breakdown_by_method'] as Map)
        : {};
    final formattedDate = DateFormatter.formatReportDateLabel(
      rawDate: data['date']?.toString(),
      startDate: dateState.startDate,
      endDate: dateState.endDate,
    );

    final cashTotal = calculateCashBreakdownTotal(breakdown);
    final nonCashTotal = calculateNonCashBreakdownTotal(breakdown);
    final bool hasMultipleBranches = branches.length > 1;

    final hasRecentTx = data['recent_transactions'] is List &&
        (data['recent_transactions'] as List).isNotEmpty;

    final leftWidgets = <Widget>[
      // 1. HERO DAILY REVENUE CARD (#0F172A)
      _buildHeroRevenueCard(
        totalRev: totalRev,
        totalTx: totalTx,
        cashTotal: cashTotal,
        nonCashTotal: nonCashTotal,
        formattedDate: formattedDate,
        isConsolidated: isConsolidated,
        isBlindClose: isBlindClose,
      ),

      // 2. SUMBER PENDAPATAN (Hairline card with neutral icons)
      if (data['breakdown_by_type'] is Map)
        _buildIncomeTypeBreakdown(data['breakdown_by_type'] as Map),

      // 3. KONTRIBUSI OMSET PER CABANG (Only when multi-branch & consolidated)
      if (hasMultipleBranches &&
          isConsolidated &&
          data['breakdown_by_branch'] is List &&
          (data['breakdown_by_branch'] as List).isNotEmpty)
        _buildBranchContributionBreakdown(data['breakdown_by_branch'] as List),

      // 4. RINCIAN METODE PEMBAYARAN (Exclusive to Omset)
      ReportPaymentMethodList(
        breakdown: breakdown,
        isBlindClose: isBlindClose,
      ),
    ];

    if (context.isWide && hasRecentTx) {
      return ResponsiveSplitView(
        breakpoint: AppBreakpoints.wide,
        leftFlex: 100,
        rightFlex: 115,
        gap: 8,
        left: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: leftWidgets,
        ),
        right: ReportRecentTransactionsList(
          transactions: data['recent_transactions'] as List,
          isConsolidated: isConsolidated,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...leftWidgets,
        // 5. TRANSAKSI TERBARU (Exclusive to Omset)
        if (hasRecentTx)
          ReportRecentTransactionsList(
            transactions: data['recent_transactions'] as List,
            isConsolidated: isConsolidated,
          ),
      ],
    );
  }

  // --- Hero Daily Revenue Card ---
  Widget _buildHeroRevenueCard({
    required double totalRev,
    required int totalTx,
    required double cashTotal,
    required double nonCashTotal,
    required String formattedDate,
    required bool isConsolidated,
    required bool isBlindClose,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    'Total Omset • $formattedDate',
                    style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isConsolidated) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warning,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Text(
                      'Konsolidasi',
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              CurrencyFormatter.format(totalRev),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$totalTx transaksi berhasil diselesaikan',
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 14),
            const Divider(color: Colors.white12, height: 1, thickness: 1),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Tunai',
                        style: TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isBlindClose
                            ? 'Disembunyikan'
                            : CurrencyFormatter.format(cashTotal),
                        key: isBlindClose
                            ? const Key('omset_hero_cash_hidden')
                            : null,
                        style: TextStyle(
                          color: isBlindClose
                              ? const Color(0xFF94A3B8)
                              : Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: isBlindClose ? 13 : 14,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Container(width: 1, height: 30, color: Colors.white12),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Non-Tunai',
                        style: TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        CurrencyFormatter.format(nonCashTotal),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          fontFeatures: [FontFeature.tabularFigures()],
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
      ),
    );
  }

  // --- Sumber Pendapatan (Grouped in #FFFFFF Hairline Card) ---
  Widget _buildIncomeTypeBreakdown(Map typeMap) {
    final types = [
      'rental',
      'extension',
      'penalty',
      if (typeMap.containsKey('refund') &&
          ((typeMap['refund'] is Map && (typeMap['refund']['count'] ?? 0) > 0) ||
              CurrencyFormatter.parse(
                    typeMap['refund'] is Map ? typeMap['refund']['total'] : null,
                  ) >
                  0))
        'refund',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ReportSectionHeader(title: 'Sumber Pendapatan'),
        ReportHairlineCard(
          child: Column(
            children: [
              for (int i = 0; i < types.length; i++) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    thickness: 1,
                    indent: 16,
                    endIndent: 16,
                    color: Color(0xFFF1F5F9),
                  ),
                Builder(
                  builder: (_) {
                    final key = types[i];
                    final info =
                        typeMap[key] is Map ? (typeMap[key] as Map) : {};
                    final String cleanLabel;
                    final IconData icon;
                    if (key == 'penalty') {
                      cleanLabel = 'Denda Keterlambatan';
                      icon = Icons.schedule_outlined;
                    } else if (key == 'extension') {
                      cleanLabel = 'Perpanjangan Sewa';
                      icon = Icons.update_rounded;
                    } else if (key == 'refund') {
                      cleanLabel = 'Pengembalian Deposit (Refund)';
                      icon = Icons.currency_exchange_rounded;
                    } else {
                      cleanLabel = 'Sewa Kontrak Pokok';
                      icon = Icons.receipt_long_outlined;
                    }

                    final total = CurrencyFormatter.parse(info['total']);
                    final count = info['count'] ?? 0;

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Icon(
                              icon,
                              size: 18,
                              color: const Color(0xFF475569),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cleanLabel,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                    color: Color(0xFF0F172A),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$count Transaksi',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            CurrencyFormatter.format(total),
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              color: Color(0xFF0F172A),
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // --- Branch Contribution Breakdown (Grouped in #FFFFFF Hairline Card) ---
  Widget _buildBranchContributionBreakdown(List branchDataList) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Kontribusi Omset per Cabang',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    color: Color(0xFF64748B),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${branchDataList.length} Cabang Terdata',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
        ReportHairlineCard(
          child: Column(
            children: [
              for (int i = 0; i < branchDataList.length; i++) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    thickness: 1,
                    indent: 16,
                    endIndent: 16,
                    color: Color(0xFFF1F5F9),
                  ),
                Builder(
                  builder: (_) {
                    final bItem = branchDataList[i];
                    final b = bItem is Map ? bItem : {};
                    final bName = formatReportBranchName(
                      (b['branch_name'] ?? 'Cabang').toString(),
                    );
                    final isCent = b['is_central'] == true;
                    final bRev = CurrencyFormatter.parse(b['total_revenue']);
                    final bCash = CurrencyFormatter.parse(b['cash_revenue']);
                    final bNonCash =
                        CurrencyFormatter.parse(b['non_cash_revenue']);
                    final bTxCount = b['transaction_count'] ?? 0;

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: const Color(0xFFE2E8F0),
                                        ),
                                      ),
                                      child: Text(
                                        isCent ? 'Pusat' : 'Cabang',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        bName,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5,
                                          color: Color(0xFF0F172A),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                CurrencyFormatter.format(bRev),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: Color(0xFF0F172A),
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '$bTxCount Transaksi',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Tunai: ${CurrencyFormatter.format(bCash)} • Non-Tunai: ${CurrencyFormatter.format(bNonCash)}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
