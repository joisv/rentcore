import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../core/widgets/skeleton_loading.dart';
import '../../../../shared/widgets/dock_aware_scaffold.dart';
import '../../providers/cashier_provider.dart';
import 'report_shared_widgets.dart';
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
  @override
  Widget build(BuildContext context) {
    final shiftHistoryAsync = ref.watch(shiftHistoryProvider);

    return ColoredBox(
      color: Colors.white,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(shiftHistoryProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            0,
            12,
            0,
            widget.embedded ? kDockHeight + 24 : 100,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildShiftHistoryDateFilterChips(),
              const SizedBox(height: 14),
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

                  // shortcut: renders all cards eagerly; list is capped by per_page=50 in fetchShiftHistory, switch to slivers if that cap is raised.
                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: shifts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      return _buildShiftHistoryCard(shifts[index]);
                    },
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

    final openingFloat = CurrencyFormatter.parse(shift['opening_cash_float']);
    final totalSales = CurrencyFormatter.parse(
      shift['total_sales'] ?? shift['cash_inflow'] ?? shift['total_revenue'],
    );
    final actual = CurrencyFormatter.parse(shift['actual_cash_counted']);
    final expected = CurrencyFormatter.parse(
      shift['expected_cash_total'] ??
          shift['expected_cash_at_close'] ??
          shift['expected_cash'],
    );
    final diff = CurrencyFormatter.parse(
      shift['cash_difference'] ?? shift['variance'] ?? (actual - expected),
    );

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
                        label: 'Penjualan',
                        value: CurrencyFormatter.format(totalSales),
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
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            ReportFilterPill(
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
            ReportFilterPill(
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
            ReportFilterPill(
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
            ReportFilterPill(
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
    return ReportFilterPill(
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
        if (picked != null) {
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
        }
      },
    );
  }
}
