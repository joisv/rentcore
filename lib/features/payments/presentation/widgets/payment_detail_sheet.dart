import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../auth/providers/business_provider.dart';
import '../../models/payment_context.dart';

class PaymentDetailSheet extends ConsumerWidget {
  final PaymentContext ctx;
  final double amountDue;
  final AsyncValue<Map<String, dynamic>> Function(WidgetRef ref, int? branchId)
  watchShiftForBranch;
  final bool Function(Map<String, dynamic>? shiftData) requiresOpenShift;
  final Widget Function(BuildContext sheetContext, int? branchId)
  buildShiftWarningBanner;
  final VoidCallback onConfirmPayment;

  const PaymentDetailSheet({
    super.key,
    required this.ctx,
    required this.amountDue,
    required this.watchShiftForBranch,
    required this.requiresOpenShift,
    required this.buildShiftWarningBanner,
    required this.onConfirmPayment,
  });

  Widget _buildDetailBreakdownRow(
    String label,
    String value, {
    Color labelColor = const Color(0xFF6B7280),
    Color valueColor = const Color(0xFF111111),
    FontWeight labelWeight = FontWeight.w500,
    FontWeight valueWeight = FontWeight.w600,
    double labelSize = 12,
    double valueSize = 12,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: labelSize,
                fontWeight: labelWeight,
                color: labelColor,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: valueSize,
              fontWeight: valueWeight,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final formattedDate =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final subtotal = (ctx.primarySubtotal != null || ctx.addonSubtotal != null)
        ? ((ctx.primarySubtotal ?? 0) + (ctx.addonSubtotal ?? 0))
        : ctx.totalAmountDue;

    final bizState = ref.watch(businessProvider);
    final effectiveBranchId = ctx.branchId ?? bizState.activeBranchId;
    final currentShiftData = watchShiftForBranch(ref, effectiveBranchId).value;
    final needsShift = requiresOpenShift(currentShiftData);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Drag Handle
              Center(
                child: Container(
                  width: 44,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Title: Detail Sewa / Detail Denda
              Center(
                child: Text(
                  (ctx.bookingCode != null &&
                          ctx.bookingCode!.trim().isNotEmpty)
                      ? '${ctx.detailLinkText} ${ctx.bookingCode}'
                      : ctx.detailLinkText,
                  style: AppTextStyles.pageHeader,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, thickness: 1, color: Color(0xFF71717A)),
              const SizedBox(height: 14),

              // Header Info: Customer (Left) & Branch/Date (Right)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ctx.customerName.trim().isNotEmpty
                              ? ctx.customerName
                              : '-',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: Colors.black,
                          ),
                        ),
                        if (ctx.customerPhone != null &&
                            ctx.customerPhone!.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            ctx.customerPhone!,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF71717A),
                            ),
                          ),
                        ],
                        if (ctx.customerAddress != null &&
                            ctx.customerAddress!.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            ctx.customerAddress!,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF71717A),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        (ctx.branchName != null &&
                                ctx.branchName!.trim().isNotEmpty)
                            ? 'Cabang ${ctx.branchName}'
                            : '-',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Colors.black,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formattedDate,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Itemized List
              if (ctx.items.isNotEmpty) ...[
                ...ctx.items.map((item) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (item.isAddon) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: const Color(0xFFA1A1AA),
                                    ),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'add-on',
                                    style: TextStyle(
                                      fontSize: 8,
                                      color: Color(0xFF71717A),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${CurrencyFormatter.formatNumber(item.price)} × ${item.durationText ?? "24 Jam"}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          (ctx.deviceName != null &&
                                  ctx.deviceName!.trim().isNotEmpty)
                              ? ctx.deviceName!
                              : '-',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${CurrencyFormatter.formatNumber(ctx.totalAmountDue)} × 24 Jam',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Durasi Sewa
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Durasi Sewa',
                      style: TextStyle(fontSize: 12, color: Colors.black),
                    ),
                    Text(
                      '${ctx.additionalHours ?? 24} Jam',
                      style: const TextStyle(fontSize: 12, color: Colors.black),
                    ),
                  ],
                ),
              ),

              // Diskon
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Diskon',
                      style: TextStyle(fontSize: 12, color: Colors.black),
                    ),
                    Text(
                      (ctx.discountAmount != null && ctx.discountAmount! > 0)
                          ? '- Rp ${CurrencyFormatter.formatNumber(ctx.discountAmount!)}'
                          : '-',
                      style: const TextStyle(fontSize: 12, color: Colors.black),
                    ),
                  ],
                ),
              ),

              // Subtotal
              _buildDetailBreakdownRow(
                'Subtotal',
                'Rp ${CurrencyFormatter.formatNumber(subtotal)}',
                labelColor: Colors.black,
                valueColor: Colors.black,
                labelWeight: FontWeight.w400,
                valueWeight: FontWeight.w400,
              ),

              const SizedBox(height: 6),
              const Divider(height: 1, thickness: 1, color: Color(0xFFE5E7EB)),
              const SizedBox(height: 12),

              // Payment & DP Breakdown
              Column(
                key: const Key('detail_sheet_payment_breakdown'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (ctx.isDownPayment) ...[
                    _buildDetailBreakdownRow(
                      'Total Sewa',
                      'Rp ${CurrencyFormatter.formatNumber(ctx.effectiveContractTotal)}',
                    ),
                    _buildDetailBreakdownRow(
                      'Nominal DP Dibayar Sekarang',
                      'Rp ${CurrencyFormatter.formatNumber(amountDue)}',
                      labelColor: const Color(0xFF111111),
                      valueColor: const Color(0xFF22C55E),
                      labelWeight: FontWeight.w700,
                      valueWeight: FontWeight.w700,
                      labelSize: 13,
                      valueSize: 14,
                    ),
                    if (ctx.remainingAfterCurrentPayment > 0)
                      _buildDetailBreakdownRow(
                        'Sisa Tagihan (Saat Ambil Unit)',
                        'Rp ${CurrencyFormatter.formatNumber(ctx.remainingAfterCurrentPayment)}',
                        labelColor: const Color(0xFF111111),
                        valueColor: const Color(0xFF111111),
                        labelWeight: FontWeight.w700,
                        valueWeight: FontWeight.w700,
                      ),
                  ] else if (ctx.transactionType ==
                          PaymentTransactionType.settlement &&
                      ctx.previouslyPaidAmount > 0) ...[
                    _buildDetailBreakdownRow(
                      'Total Sewa',
                      'Rp ${CurrencyFormatter.formatNumber(ctx.effectiveContractTotal)}',
                    ),
                    _buildDetailBreakdownRow(
                      'Sudah Dibayar',
                      '- Rp ${CurrencyFormatter.formatNumber(ctx.previouslyPaidAmount)}',
                      valueColor: const Color(0xFF6B7280),
                      valueWeight: FontWeight.w500,
                    ),
                    _buildDetailBreakdownRow(
                      'Sisa Tagihan (Saat Ambil Unit)',
                      'Rp ${CurrencyFormatter.formatNumber(amountDue)}',
                      labelColor: const Color(0xFF111111),
                      valueColor: const Color(0xFF111111),
                      labelWeight: FontWeight.w700,
                      valueWeight: FontWeight.w700,
                      labelSize: 13,
                      valueSize: 14,
                    ),
                  ] else ...[
                    if (ctx.transactionType != PaymentTransactionType.penalty)
                      _buildDetailBreakdownRow(
                        'Total Sewa',
                        'Rp ${CurrencyFormatter.formatNumber(ctx.effectiveContractTotal)}',
                      ),
                    _buildDetailBreakdownRow(
                      'Total',
                      'Rp ${CurrencyFormatter.formatNumber(amountDue)}',
                      labelColor: const Color(0xFF111111),
                      valueColor: const Color(0xFF22C55E),
                      labelWeight: FontWeight.w700,
                      valueWeight: FontWeight.w700,
                      labelSize: 13,
                      valueSize: 14,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),

              if (needsShift) ...[
                buildShiftWarningBanner(context, effectiveBranchId),
                const SizedBox(height: 12),
              ],

              // Button: KONFIRMASI PEMBAYARAN
              ElevatedButton(
                key: const Key('detail_sheet_confirm_button'),
                onPressed: needsShift ? null : onConfirmPayment,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF18181B),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(
                    0xFF18181B,
                  ).withValues(alpha: 0.4),
                  disabledForegroundColor: Colors.white.withValues(alpha: 0.7),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  'KONFIRMASI PEMBAYARAN',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
