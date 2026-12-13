import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../bookings/presentation/rental_queue_actions.dart';
import '../../providers/cashier_provider.dart';
import '../financial_activity_ledger_screen.dart';
import '../pos_transaction_detail_sheet.dart';

/// Sums cash ("tunai" / "cash") method totals from a `breakdown_by_method` map.
double calculateCashBreakdownTotal(Map<String, dynamic> breakdown) {
  double total = 0.0;
  breakdown.forEach((k, v) {
    final kStr = k.toString().toLowerCase();
    if (kStr.contains('tunai') || kStr == 'cash') {
      if (v is Map) {
        total += CurrencyFormatter.parse(v['total'] ?? v['total_amount']);
      }
    }
  });
  return total;
}

/// Sums non-cash method totals from a `breakdown_by_method` map.
double calculateNonCashBreakdownTotal(Map<String, dynamic> breakdown) {
  double total = 0.0;
  breakdown.forEach((k, v) {
    final kStr = k.toString().toLowerCase();
    if (!kStr.contains('tunai') && kStr != 'cash') {
      if (v is Map) {
        total += CurrencyFormatter.parse(v['total'] ?? v['total_amount']);
      }
    }
  });
  return total;
}

/// Formats branch display names cleanly with title case while preserving
/// already-capitalized brand words (e.g. "siliragung" -> "Siliragung",
/// "RentCore Pusat" -> "RentCore Pusat").
String formatReportBranchName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed
      .split(RegExp(r'\s+'))
      .map((word) {
        if (word.isEmpty) return word;
        final first = word[0];
        if (first == first.toLowerCase() && first != first.toUpperCase()) {
          return '${first.toUpperCase()}${word.substring(1)}';
        }
        return word;
      })
      .join(' ');
}

/// Compact tappable branch scope pill placed on the right side of the Reports AppBar.
///
/// Follows the Airy Minimalist design system (`#F8FAFC` surface, `1px` `#E2E8F0` border,
/// `borderRadius: 20`) and opens the branch scope selector when the user has multi-branch access.
class ReportBranchScopePill extends ConsumerWidget {
  final bool allowConsolidated;
  final Key? pillKey;

  const ReportBranchScopePill({
    super.key,
    this.allowConsolidated = true,
    this.pillKey,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bizState = ref.watch(businessProvider);
    final authState = ref.watch(authProvider);
    final posBranchFilter = ref.watch(posFilterBranchIdProvider);

    final activeBiz = bizState.businesses
        .where((b) => b['id'] == bizState.activeBusinessId)
        .firstOrNull;
    final role =
        (activeBiz?['membership']?['role'] ??
                activeBiz?['role'] ??
                authState.user?['role'] ??
                'staff')
            .toString()
            .toLowerCase();
    final isOwnerOrAdmin =
        role == 'owner' || role == 'admin' || role == 'super_admin';

    final rawBranches = (activeBiz?['branches'] as List?) ?? [];
    final List<Map<String, dynamic>> branches = rawBranches
        .whereType<Map>()
        .map((b) => Map<String, dynamic>.from(b))
        .toList();

    final isCentralUser =
        isOwnerOrAdmin ||
        branches.any(
          (b) => b['id'] == bizState.activeBranchId && b['is_central'] == true,
        );

    final bool isConsolidated = allowConsolidated &&
        (posBranchFilter == -1 ||
            (posBranchFilter == null && bizState.activeBranchId == null));

    final int? effectiveId = isConsolidated
        ? null
        : (allowConsolidated
              ? (posBranchFilter ?? bizState.activeBranchId)
              : resolveEffectiveCashierBranchId(bizState, posBranchFilter));

    final String branchLabel;
    if (isConsolidated) {
      branchLabel = 'Semua Cabang';
    } else {
      final match = branches
          .where((b) => parseEntityIntId(b['id']) == effectiveId)
          .firstOrNull;
      final rawName =
          (match?['name'] ??
                  (bizState.resolvedBranchName.isNotEmpty
                      ? bizState.resolvedBranchName
                      : 'Cabang Terpilih'))
              .toString();
      branchLabel = formatReportBranchName(rawName);
    }

    final switchable = isCentralUser && branches.length > 1;

    final pill = Container(
      key: pillKey ?? const Key('report_branch_scope_pill'),
      constraints: const BoxConstraints(maxWidth: 196),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFE2E8F0),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              branchLabel,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (switchable) ...[
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: Color(0xFF64748B),
            ),
          ],
        ],
      ),
    );

    if (!switchable) {
      return pill;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _showBranchFilterModal(
          context: context,
          ref: ref,
          branches: branches,
          isCurrentlyConsolidated: isConsolidated,
          currentEffectiveBranchId: effectiveId,
        ),
        borderRadius: BorderRadius.circular(20),
        child: pill,
      ),
    );
  }

  void _showBranchFilterModal({
    required BuildContext context,
    required WidgetRef ref,
    required List<Map<String, dynamic>> branches,
    required bool isCurrentlyConsolidated,
    required int? currentEffectiveBranchId,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Material(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    allowConsolidated
                        ? 'Pilih Cakupan Cabang'
                        : 'Pilih Cabang Kasir',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (allowConsolidated) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: const Icon(
                          Icons.hub_outlined,
                          color: Color(0xFF0F172A),
                          size: 20,
                        ),
                      ),
                      title: const Text(
                        'Semua Cabang (Konsolidasi)',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      subtitle: const Text(
                        'Gabungkan total pendapatan dari seluruh cabang',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                      trailing: isCurrentlyConsolidated
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: Color(0xFF0F172A),
                            )
                          : null,
                      onTap: () {
                        ref
                            .read(posFilterBranchIdProvider.notifier)
                            .setBranchId(-1);
                        ref.invalidate(closingSummaryProvider);
                        ref.invalidate(currentShiftProvider);
                        ref.invalidate(shiftHistoryProvider);
                        Navigator.pop(ctx);
                      },
                    ),
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  ],
                  ...branches.map((b) {
                    final bId = parseEntityIntId(b['id']);
                    final bName = formatReportBranchName(
                      (b['name'] ?? 'Cabang').toString(),
                    );
                    final isCent = b['is_central'] == true;
                    final bool isSelected =
                        !isCurrentlyConsolidated &&
                        bId != null &&
                        currentEffectiveBranchId == bId;

                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: const Icon(
                          Icons.storefront_outlined,
                          color: Color(0xFF0F172A),
                          size: 20,
                        ),
                      ),
                      title: Text(
                        bName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      subtitle: Text(
                        isCent ? 'Cabang Utama (Pusat)' : 'Sub-Cabang',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      trailing: isSelected
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: Color(0xFF0F172A),
                            )
                          : null,
                      onTap: () {
                        ref
                            .read(posFilterBranchIdProvider.notifier)
                            .setBranchId(bId);
                        ref.invalidate(closingSummaryProvider);
                        ref.invalidate(currentShiftProvider);
                        ref.invalidate(shiftHistoryProvider);
                        Navigator.pop(ctx);
                      },
                    );
                  }),
                ],
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}

/// Clean `#FFFFFF` hairline-bordered card container matching Airy Minimalist tokens.
class ReportHairlineCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry? padding;

  const ReportHairlineCard({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: child,
    );
  }
}

/// Sleek 34dp pill chip for date filters across Omset & Riwayat Shift.
class ReportFilterPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? leadingIcon;

  const ReportFilterPill({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.leadingIcon,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? AppColors.accentSoft : AppColors.canvas,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color:
                  isSelected ? AppColors.accentBorder : AppColors.hairlineBorder,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leadingIcon != null) ...[
                Icon(
                  leadingIcon,
                  size: 14,
                  color: isSelected ? AppColors.accent : AppColors.inkMuted,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color:
                      isSelected ? AppColors.accent : AppColors.inkSecondary,
                ),
                maxLines: 1,
                softWrap: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Understated section header matching the Airy Minimalist design tokens.
class ReportSectionHeader extends StatelessWidget {
  final String title;
  final EdgeInsetsGeometry padding;

  const ReportSectionHeader({
    super.key,
    required this.title,
    this.padding = const EdgeInsets.fromLTRB(16, 18, 16, 8),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
          color: Color(0xFF64748B),
        ),
      ),
    );
  }
}

/// Hairline card payment method breakdown list rendered exclusively in the Omset tab.
class ReportPaymentMethodList extends StatelessWidget {
  final Map<String, dynamic> breakdown;
  final bool isBlindClose;

  const ReportPaymentMethodList({
    super.key,
    required this.breakdown,
    this.isBlindClose = false,
  });

  IconData _resolveMethodIcon(String kStr) {
    if (kStr.contains('tunai') || kStr == 'cash') {
      return Icons.payments_outlined;
    }
    if (kStr.contains('qris')) {
      return Icons.qr_code_scanner_rounded;
    }
    if (kStr.contains('transfer') || kStr.contains('bank')) {
      return Icons.account_balance_outlined;
    }
    if (kStr.contains('edc') || kStr.contains('card') || kStr.contains('kartu')) {
      return Icons.credit_card_outlined;
    }
    return Icons.account_balance_wallet_outlined;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ReportSectionHeader(title: 'Rincian Metode Pembayaran'),
        ReportHairlineCard(
          child: breakdown.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                  child: Text(
                    'Belum ada transaksi pembayaran di periode ini.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                )
              : Column(
                  children: [
                    for (int i = 0; i < breakdown.entries.length; i++) ...[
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
                          final entry = breakdown.entries.elementAt(i);
                          final val = entry.value is Map
                              ? (entry.value as Map)
                              : {};
                          final total = CurrencyFormatter.parse(
                            val['total'] ?? val['total_amount'],
                          );
                          final count = val['count'] ?? 0;
                          final kStr = entry.key.toString().toLowerCase();
                          final hiddenCash = isBlindClose &&
                              (val['is_blind_close'] == true ||
                                  (val['total'] == null &&
                                      val['total_amount'] == null) ||
                                  kStr.contains('tunai') ||
                                  kStr == 'cash');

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
                                    _resolveMethodIcon(kStr),
                                    size: 18,
                                    color: const Color(0xFF475569),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        entry.key,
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
                                  hiddenCash
                                      ? 'Disembunyikan'
                                      : CurrencyFormatter.format(total),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: hiddenCash ? 12 : 14,
                                    color: hiddenCash
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF0F172A),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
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
}

/// Hairline card Recent Transactions audit section rendered exclusively in the Omset tab.
class ReportRecentTransactionsList extends ConsumerWidget {
  final List transactions;
  final bool isConsolidated;

  const ReportRecentTransactionsList({
    super.key,
    required this.transactions,
    required this.isConsolidated,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                  'Transaksi Terbaru',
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
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const FinancialActivityLedgerScreen(),
                    ),
                  );
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Buku Kas Lengkap',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accent,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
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
        ReportHairlineCard(
          child: Column(
            children: [
              for (int i = 0; i < transactions.length; i++) ...[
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
                    final tx =
                        transactions[i] is Map ? transactions[i] as Map : {};
                    final txCode =
                        tx['receipt_number'] ?? tx['transaction_code'] ?? 'TX';
                    final custName =
                        (tx['customer_name'] ?? 'Pelanggan').toString();
                    final brName = formatReportBranchName(
                      (tx['branch_name'] ?? 'Cabang').toString(),
                    );
                    final isCent = tx['is_central'] == true;
                    final txAmt = CurrencyFormatter.parse(tx['amount']);
                    final pMethod = (tx['payment_method'] ?? 'Tunai').toString();
                    final rawItemsSummary =
                        tx['items_summary']?.toString().trim() ?? '';
                    final txType = tx['type']?.toString().toLowerCase();
                    final isPenalty = txType == 'penalty';

                    final String categoryLabel;
                    if (isPenalty) {
                      categoryLabel = 'Denda';
                    } else if (txType == 'extension') {
                      categoryLabel = 'Perpanjangan';
                    } else {
                      categoryLabel = 'Sewa';
                    }

                    // Avoid duplicating "Denda" in both badge and subtitle
                    final String primarySubtitle;
                    final String? secondarySubtitle;
                    if (isPenalty) {
                      primarySubtitle = isConsolidated
                          ? '$custName • $pMethod • ${isCent ? 'Pusat' : brName}'
                          : '$custName • $pMethod';
                      secondarySubtitle = rawItemsSummary.isNotEmpty
                          ? rawItemsSummary
                          : null;
                    } else if (rawItemsSummary.isNotEmpty) {
                      primarySubtitle = '$custName • $rawItemsSummary';
                      secondarySubtitle = isConsolidated
                          ? '$pMethod • $categoryLabel • ${isCent ? 'Pusat' : brName}'
                          : '$pMethod • $categoryLabel';
                    } else {
                      primarySubtitle = isConsolidated
                          ? '$custName • $pMethod • ${isCent ? 'Pusat' : brName}'
                          : '$custName • $pMethod';
                      secondarySubtitle = categoryLabel;
                    }

                    return InkWell(
                      onTap: () {
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => PosTransactionDetailSheet(
                            booking: Map<String, dynamic>.from(tx),
                            onPaymentRequested: (activeBooking) {
                              RentalQueueActions.openPosPaymentModal(
                                context,
                                ref,
                                activeBooking,
                              );
                            },
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          txCode.toString(),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                            color: Color(0xFF0F172A),
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (isPenalty) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFF7ED),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: const Color(0xFFFED7AA),
                                            ),
                                          ),
                                          child: const Text(
                                            'Denda',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFFC2410C),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    primarySubtitle,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: Color(0xFF475569),
                                      fontWeight: FontWeight.w500,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (secondarySubtitle != null &&
                                      secondarySubtitle.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      secondarySubtitle,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF64748B),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  CurrencyFormatter.format(txAmt),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                    color: Color(0xFF0F172A),
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: Color(0xFF94A3B8),
                                ),
                              ],
                            ),
                          ],
                        ),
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
