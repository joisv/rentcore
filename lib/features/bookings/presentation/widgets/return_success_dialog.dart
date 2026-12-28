import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/thermal_printer_service.dart';
import '../../../../core/utils/collateral_helper.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../printer/providers/printer_provider.dart';

void showReturnSuccessDialog({
  required BuildContext context,
  required WidgetRef ref,
  required Map<String, dynamic> booking,
  required String conditionGrade,
  required double penaltyAmount,
  required bool penaltyPaid,
  double calculatedPenalty = 0.0,
  double waivedAmount = 0.0,
  String waiveReason = '',
}) {
  final showCollateral =
      ref.read(businessProvider).isCollateralEnabled ||
      hasCollateralRecord(booking);
  final collateralReminder = showCollateral
      ? (isNoCollateralRecord(booking)
          ? 'Sewa tanpa jaminan fisik / deposit.'
          : parseCollateralDepositAmount(booking) != null
              ? 'Kembalikan deposit tunai: ${CurrencyFormatter.format(parseCollateralDepositAmount(booking)!)}'
              : 'Kembalikan jaminan: ${formatCollateralSummary(booking)}')
      : '';
  final collateralSlot =
      showCollateral ? formatCollateralSummary(booking) : '';
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                key: const Key('return_success_squircle_badge'),
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFA7F3D0),
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.check_rounded,
                  size: 26,
                  color: Color(0xFF059669),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Unit Berhasil Kembali',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              penaltyPaid
                  ? 'Pemeriksaan pengembalian selesai dan unit siap disewakan kembali. Denda keterlambatan berhasil dibayar & tercatat di revenue.'
                  : (penaltyAmount > 0
                      ? 'Pemeriksaan pengembalian selesai dan unit siap disewakan kembali. Denda keterlambatan dicatat ke kasir (belum lunas).'
                      : 'Pemeriksaan pengembalian selesai dan unit siap disewakan kembali.'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                height: 1.4,
              ),
            ),
            if (showCollateral) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFE2E8F0),
                    width: 1,
                  ),
                ),
                child: Text(
                  collateralReminder,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF0F172A),
                        side: const BorderSide(
                          color: Color(0xFFE2E8F0),
                          width: 1,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.print_outlined, size: 17),
                      label: const Text(
                        'Cetak Bukti',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                      onPressed: () {
                        final printerSettings =
                            ref.read(printerProvider).settings;
                        final bizState = ref.read(businessProvider);
                        final shopName = bizState.resolvedStoreName.isNotEmpty
                            ? bizState.resolvedStoreName
                            : 'SewaKasir';
                        final branchName =
                            bizState.resolvedBranchName.isNotEmpty
                                ? bizState.resolvedBranchName
                                : 'Cabang Utama';
                        final branchAddress = bizState.resolvedBranchAddress;
                        final branchPhone = bizState.resolvedBranchPhone;
                        final bookingCode =
                            booking['booking_code']?.toString() ?? '-';
                        final itemsList =
                            (booking['items'] as List?) ?? const [];
                        final firstItem =
                            itemsList.isNotEmpty && itemsList.first is Map
                                ? itemsList.first as Map
                                : null;
                        final assetMap =
                            (firstItem?['asset'] as Map?) ??
                            (booking['asset'] as Map?);
                        final modelMap = assetMap?['model'] as Map?;
                        final unitName = (modelMap?['name'] ??
                                assetMap?['name'] ??
                                booking['asset']?['name'] ??
                                'Unit Sewa')
                            .toString();
                        final assetCode = assetMap?['asset_code']?.toString();

                        final authUserName = ref
                            .read(authProvider)
                            .user?['name']
                            ?.toString()
                            .trim();
                        final cashierName =
                            (authUserName != null && authUserName.isNotEmpty)
                                ? authUserName
                                : 'Kasir';

                        final receiptDoc = ReceiptDocumentData(
                          storeName: shopName,
                          storeAddress: branchAddress,
                          storePhone: branchPhone,
                          branchName: branchName,
                          title: 'BUKTI PENGEMBALIAN UNIT',
                          transactionCode: bookingCode,
                          bookingCode: bookingCode,
                          printedAt: DateFormatter.formatFull(DateTime.now()),
                          cashierName: cashierName,
                          customerName:
                              booking['customer']?['name']?.toString() ??
                                  'Pelanggan',
                          customerPhone:
                              booking['customer']?['phone']?.toString() ?? '',
                          rentalPeriodLabel: 'Kondisi: Grade $conditionGrade',
                          items: [
                            ReceiptDocumentItem(
                              name: unitName,
                              variantOrCode: assetCode,
                              quantity: 1,
                              unitPrice: 0,
                              totalPrice: 0,
                            ),
                          ],
                          subtotal: 0,
                          penaltyAmount: penaltyAmount,
                          calculatedLateFee: calculatedPenalty,
                          waivedLateFee: waivedAmount,
                          lateFeeWaiverReason: waiveReason.trim().isNotEmpty
                              ? waiveReason.trim()
                              : null,
                          collateralSummary:
                              showCollateral && collateralSlot.isNotEmpty
                                  ? 'Dikembalikan ($collateralSlot)'
                                  : null,
                          totalAmount: penaltyAmount,
                          paidAmount: penaltyPaid ? penaltyAmount : 0,
                          remainingBalance: penaltyPaid ? 0 : penaltyAmount,
                          paymentMethodLabel: penaltyPaid
                              ? 'Lunas Denda'
                              : (penaltyAmount > 0
                                  ? 'Denda Belum Lunas'
                                  : 'Tepat Waktu / Bebas Denda'),
                          paperWidthMm: printerSettings.paperWidth ==
                                  ReceiptPaperWidth.mm80
                              ? 80
                              : 58,
                          footerNote: printerSettings.customFooterMessage,
                          showCollateralInfo: showCollateral,
                          showPenaltyDetails: true,
                          qrData: bookingCode,
                        ).applySettings(printerSettings, business: bizState);

                        showDialog(
                          context: context,
                          builder: (dCtx) =>
                              ThermalReceiptPreviewDialog.fromDocument(
                            title: 'Bukti Pengembalian',
                            document: receiptDoc,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.pop(context);
                      },
                      child: const Text(
                        'Selesai',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
