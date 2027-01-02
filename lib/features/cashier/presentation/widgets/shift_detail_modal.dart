import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../printer/providers/printer_provider.dart';
import 'cash_drawer_shift_modal.dart';

void showShiftDetailModal(BuildContext context, WidgetRef ref, Map<String, dynamic> shift) {
    final shiftNum = shift['shift_number'] ?? 'SHF-${shift['id'] ?? ''}';
    final cashier =
        shift['cashier_name'] ?? shift['cashier']?['name'] ?? 'Kasir';
    final branch =
        shift['branch_name'] ?? shift['affiliate']?['name'] ?? 'Cabang';
    final openedAtStr = shift['opened_at'] ?? shift['created_at'];
    final closedAtStr = shift['closed_at'] ?? shift['updated_at'];
    final openedAt = DateFormatter.parseLocal(openedAtStr);
    final closedAt = DateFormatter.parseLocal(closedAtStr);

    final metrics = parseClosingShiftMetrics(shift);
    final openingFloat = metrics.openingFloat;
    final totalRevenue = metrics.totalRevenue;
    final cashInflow = metrics.cashInflow;
    final expenses = metrics.cashExpenses;
    final cashOutflow = metrics.cashOutflow;
    final actual = metrics.actual;
    final expected = metrics.expected;
    final diff = metrics.diff;
    final reason = shift['difference_reason']?.toString();
    final notes = shift['closing_notes']?.toString();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'AUDIT REKAP SHIFT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: AppColors.textMuted,
                          ),
                        ),
                        Text(
                          'Shift #$shiftNum',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.obsidian,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    _buildDetailRow('Kasir', cashier),
                    const SizedBox(height: 8),
                    _buildDetailRow('Cabang', branch),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Waktu Buka',
                      openedAt != null
                          ? DateFormatter.formatFull(openedAt)
                          : '-',
                    ),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Waktu Tutup',
                      closedAt != null
                          ? DateFormatter.formatFull(closedAt)
                          : '-',
                    ),
                    const Divider(height: 20),
                    _buildDetailRow(
                      'Total Pendapatan Shift',
                      CurrencyFormatter.format(totalRevenue),
                      isBold: true,
                      valueColor: AppColors.success,
                    ),
                    if (metrics.paymentBreakdown.isNotEmpty) ...[
                      for (final method in metrics.paymentBreakdown) ...[
                        const SizedBox(height: 6),
                        _buildDetailRow(
                          method.transactionCount > 0
                              ? '  ${method.label} (${method.transactionCount}x)'
                              : '  ${method.label}',
                          CurrencyFormatter.format(method.net),
                        ),
                      ],
                    ],
                    const Divider(height: 20),
                    _buildDetailRow(
                      'Modal Awal Kas Laci',
                      CurrencyFormatter.format(openingFloat),
                    ),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Kas Masuk Tunai',
                      CurrencyFormatter.format(cashInflow),
                      valueColor: AppColors.success,
                    ),
                    if (cashOutflow > 0) ...[
                      const SizedBox(height: 8),
                      _buildDetailRow(
                        'Refund / Kas Keluar',
                        '-${CurrencyFormatter.format(cashOutflow)}',
                        valueColor: AppColors.danger,
                      ),
                    ],
                    if (expenses > 0) ...[
                      const SizedBox(height: 8),
                      _buildDetailRow(
                        'Pengeluaran Kas Laci',
                        '-${CurrencyFormatter.format(expenses)}',
                        valueColor: AppColors.danger,
                      ),
                    ],
                    const Divider(height: 20),
                    _buildDetailRow(
                      'Fisik Kas Wajib Ada',
                      CurrencyFormatter.format(expected),
                      isBold: true,
                    ),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Fisik Kas Hasil Hitung',
                      CurrencyFormatter.format(actual),
                      isBold: true,
                    ),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Selisih Kas (Variance)',
                      CurrencyFormatter.format(diff),
                      isBold: true,
                      valueColor: diff == 0
                          ? AppColors.success
                          : (diff < 0 ? AppColors.danger : Colors.deepOrange),
                    ),
                  ],
                ),
              ),
              if (reason != null && reason.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Alasan Selisih Kas:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                          color: AppColors.danger,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        reason,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Catatan Closing:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        notes,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  reprintShiftClosingReceipt(context, ref, shift);
                },
                child: const Text(
                  'Cetak Ulang Struk Closing',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

Widget _buildDetailRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isBold ? AppColors.obsidian : AppColors.textSecondary,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.normal,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: isBold ? 12 : 11,
            color: valueColor ?? AppColors.obsidian,
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    );
  }

void reprintShiftClosingReceipt(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> shift,
) {
    final shiftNum = shift['shift_number'] ?? 'SHF-${shift['id'] ?? ''}';
    final cashierName =
        shift['cashier_name'] ?? shift['cashier']?['name'] ?? 'Kasir Bertugas';
    final bizState = ref.read(businessProvider);
    final shopName = bizState.resolvedStoreName;
    final rawBranch = (shift['branch_name']?.toString() ??
            shift['affiliate']?['name']?.toString() ??
            bizState.resolvedBranchName)
        .trim();
    final branchName = rawBranch.isNotEmpty ? rawBranch : 'Cabang Utama';
    final branchAddress = (shift['affiliate']?['address']?.toString() ??
            bizState.resolvedBranchAddress)
        .trim();
    final branchPhone = (shift['affiliate']?['phone']?.toString() ??
            bizState.resolvedBranchPhone)
        .trim();
    final openedAtStr = shift['opened_at'] ?? shift['created_at'];
    final closedAtStr = shift['closed_at'] ?? shift['updated_at'];
    final openedAt = DateFormatter.parseLocal(openedAtStr);
    final closedAt = DateFormatter.parseLocal(closedAtStr);

    final dateStr = (openedAt != null && closedAt != null)
        ? '${DateFormatter.formatIndonesianShort(openedAt)} (${DateFormatter.formatTime(openedAt)} - ${DateFormatter.formatTime(closedAt)})'
        : (openedAt != null
            ? DateFormatter.formatFull(openedAt)
            : DateTime.now().toString().substring(0, 16));

    final metrics = parseClosingShiftMetrics(shift);
    final actual = metrics.actual;
    final expected = metrics.expected;
    final diff = metrics.diff;

    final authUser = ref.read(authProvider.exists) ? ref.read(authProvider).user : null;
    final printerSettings = ref.read(printerProvider).settings;
    final escposBytes = buildUnifiedClosingShiftSlipBytes(
      shiftData: shift,
      authUser: authUser,
      bizState: bizState,
      printerSettings: printerSettings,
      dateOverride: dateStr,
    );

    showDialog(
      context: context,
      builder: (ctx) => ThermalReceiptPreviewDialog(
        title: 'Preview Cetak Struk Closing',
        shopName: shopName.isNotEmpty ? shopName : null,
        branchName: branchName,
        branchAddress: branchAddress.isNotEmpty ? branchAddress : null,
        branchPhone: branchPhone.isNotEmpty ? branchPhone : null,
        isReprint: true,
        escposBytes: escposBytes,
        content: Column(
          children: [
            const Text(
              'LAPORAN CLOSING SHIFT',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            Text(
              'Shift: #$shiftNum',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            Text('Kasir: $cashierName', style: const TextStyle(fontSize: 11)),
            Text(
              'Waktu: $dateStr',
              style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
            const Divider(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Total Pendapatan:',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CurrencyFormatter.format(metrics.totalRevenue),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            for (final method in metrics.paymentBreakdown) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      method.transactionCount > 0
                          ? '  ${method.label} (${method.transactionCount}x):'
                          : '  ${method.label}:',
                      style: const TextStyle(fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      CurrencyFormatter.format(method.net),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const Divider(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Fisik Dihitung:',
                    style: TextStyle(fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CurrencyFormatter.format(actual),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Ekspektasi Sistem:',
                    style: TextStyle(fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CurrencyFormatter.format(expected),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Selisih Kas:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CurrencyFormatter.format(diff),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
