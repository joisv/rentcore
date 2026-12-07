import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/cash_suggestion_helper.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../auth/providers/business_provider.dart';
import '../../models/payment_context.dart';

class PaymentCashSheet extends ConsumerWidget {
  final PaymentContext ctx;
  final double amountDue;
  final TextEditingController cashReceivedController;
  final bool isProcessing;
  final String Function(double amount) formatEditableAmount;
  final AsyncValue<Map<String, dynamic>> Function(WidgetRef ref, int? branchId)
  watchShiftForBranch;
  final bool Function(Map<String, dynamic>? shiftData) requiresOpenShift;
  final Widget Function(BuildContext sheetContext, int? branchId)
  buildShiftWarningBanner;
  final VoidCallback onCashInputChanged;
  final VoidCallback onProcessPayment;

  const PaymentCashSheet({
    super.key,
    required this.ctx,
    required this.amountDue,
    required this.cashReceivedController,
    required this.isProcessing,
    required this.formatEditableAmount,
    required this.watchShiftForBranch,
    required this.requiresOpenShift,
    required this.buildShiftWarningBanner,
    required this.onCashInputChanged,
    required this.onProcessPayment,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bizState = ref.watch(businessProvider);
    final effectiveBranchId = ctx.branchId ?? bizState.activeBranchId;
    final currentShiftData = watchShiftForBranch(ref, effectiveBranchId).value;
    final needsShift = requiresOpenShift(currentShiftData);

    return StatefulBuilder(
      builder: (context, setSheetState) {
        final effectiveAmountDue = amountDue.roundToDouble();
        final cashReceived = CurrencyFormatter.parse(
          cashReceivedController.text,
        );
        final cashShortage = CashPaymentSuggestionHelper.calculateShortage(
          amountDue: effectiveAmountDue,
          cashReceived: cashReceived,
        );
        final cashChange = CashPaymentSuggestionHelper.calculateChange(
          amountDue: effectiveAmountDue,
          cashReceived: cashReceived,
        );

        final suggestions = CashPaymentSuggestionHelper.getSuggestedAmounts(
          effectiveAmountDue,
        );
        final displaySuggestions = suggestions.isNotEmpty
            ? suggestions
            : [effectiveAmountDue.toInt(), (effectiveAmountDue * 2).toInt()];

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
                  // Drag Handle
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

                  // Title: PEMBAYARAN TUNAI
                  const Center(
                    child: Text(
                      'PEMBAYARAN TUNAI',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: Colors.black,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Box 1: Tagihan Sewa
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF71717A)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          ctx.isDownPayment
                              ? 'Nominal DP Dibayar Sekarang'
                              : 'Tagihan Sewa',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF676767),
                          ),
                        ),
                        Text(
                          'Rp  ${CurrencyFormatter.formatNumber(amountDue)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                            color: Color(0xFF676767),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Box 2: Jumlah Uang Diterima Input
                  TextFormField(
                    controller: cashReceivedController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Colors.black,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Jumlah uang diterima',
                      labelStyle: const TextStyle(
                        color: Color(0xFF676767),
                        fontSize: 11,
                        fontWeight: FontWeight.w400,
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(
                          color: Color(0xFF71717A),
                          width: 1,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(
                          color: Color(0xFF71717A),
                          width: 1,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(
                          color: Colors.black,
                          width: 1.5,
                        ),
                      ),
                      prefixIcon: const SizedBox(
                        width: 38,
                        child: Center(
                          child: Text(
                            'Rp',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: Color(0xFF676767),
                            ),
                          ),
                        ),
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(
                          Icons.check_circle_outline_rounded,
                          color: Colors.black,
                        ),
                        tooltip: 'Uang Pas',
                        onPressed: () {
                          cashReceivedController.text = formatEditableAmount(
                            amountDue,
                          );
                          setSheetState(() {});
                          onCashInputChanged();
                        },
                      ),
                    ),
                    onChanged: (_) {
                      setSheetState(() {});
                      onCashInputChanged();
                    },
                  ),
                  const SizedBox(height: 12),

                  // Quick Chips: Rp 50.000 / Rp 100.000
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: displaySuggestions.take(3).map((amt) {
                      final isSelected = cashReceived.toInt() == amt;
                      return InkWell(
                        onTap: () {
                          cashReceivedController.text = amt.toString();
                          setSheetState(() {});
                          onCashInputChanged();
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected ? Colors.black : Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: Colors.black,
                              width: 1.0,
                            ),
                          ),
                          child: Text(
                            'Rp ${CurrencyFormatter.formatNumber(amt)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              fontSize: 12,
                              color: isSelected ? Colors.white : Colors.black,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),

                  // Box 3: Kembalian Pelanggan
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: cashShortage > 0
                          ? const Color(0xFFFEE2E2)
                          : const Color(0xFF86EFAC).withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: cashShortage > 0
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF22C55E),
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          cashShortage > 0
                              ? 'Kekurangan Uang:'
                              : 'Kembalian Pelanggan',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: 12,
                            color: cashShortage > 0
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF16A34A),
                          ),
                        ),
                        Text(
                          'Rp ${CurrencyFormatter.formatNumber(cashShortage > 0 ? cashShortage : cashChange)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                            color: cashShortage > 0
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF16A34A),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  if (needsShift) ...[
                    buildShiftWarningBanner(context, effectiveBranchId),
                    const SizedBox(height: 12),
                  ],

                  // Button: PROSES PEMBAYARAN
                  ElevatedButton(
                    key: const Key('cash_sheet_process_button'),
                    onPressed: isProcessing || cashShortage > 0 || needsShift
                        ? null
                        : onProcessPayment,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF18181B),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(
                        0xFF18181B,
                      ).withValues(alpha: 0.4),
                      disabledForegroundColor: Colors.white.withValues(
                        alpha: 0.7,
                      ),
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: isProcessing
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Text(
                            'PROSES PEMBAYARAN',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              letterSpacing: 0.5,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
