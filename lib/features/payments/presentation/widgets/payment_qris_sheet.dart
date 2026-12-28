import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/authenticated_network_image.dart';
import '../../../auth/providers/business_provider.dart';
import '../../models/payment_context.dart';

class PaymentQrisSheet extends ConsumerStatefulWidget {
  final PaymentContext ctx;
  final double amountDue;
  final bool isDynamic;
  final String? dynamicPayload;
  final String? staticPayload;
  final String? selectedQrisImageUrl;
  final bool isProcessing;
  final Widget nonCashReferenceSection;
  final AsyncValue<Map<String, dynamic>> Function(WidgetRef ref, int? branchId)
  watchShiftForBranch;
  final bool Function(Map<String, dynamic>? shiftData) requiresOpenShift;
  final Widget Function(BuildContext sheetContext, int? branchId)
  buildShiftWarningBanner;
  final VoidCallback onProcessPayment;

  const PaymentQrisSheet({
    super.key,
    required this.ctx,
    required this.amountDue,
    required this.isDynamic,
    required this.dynamicPayload,
    this.staticPayload,
    required this.selectedQrisImageUrl,
    required this.isProcessing,
    required this.nonCashReferenceSection,
    required this.watchShiftForBranch,
    required this.requiresOpenShift,
    required this.buildShiftWarningBanner,
    required this.onProcessPayment,
  });

  @override
  ConsumerState<PaymentQrisSheet> createState() => _PaymentQrisSheetState();
}

class _PaymentQrisSheetState extends ConsumerState<PaymentQrisSheet> {
  int _retryNonce = 0;

  Widget _buildQrUnavailableState({required bool canRetry}) {
    return Container(
      key: const Key('qris_image_unavailable_box'),
      width: 220,
      height: 220,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.broken_image_outlined,
            size: 36,
            color: AppColors.inkMuted,
          ),
          const SizedBox(height: 10),
          Text(
            canRetry
                ? 'Gambar QRIS gagal dimuat.'
                : 'Gambar QRIS belum tersedia.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.inkPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Gunakan standee QRIS fisik atau coba muat ulang.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: AppColors.inkMuted),
          ),
          if (canRetry) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              key: const Key('qris_image_retry_button'),
              onPressed: () => setState(() => _retryNonce++),
              icon: const Icon(Icons.refresh_rounded, size: 15),
              label: const Text('Coba Lagi'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accent,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctx = widget.ctx;
    final amountDue = widget.amountDue;
    final isDynamic = widget.isDynamic;
    final dynamicPayload = widget.dynamicPayload;
    final staticPayload = widget.staticPayload;
    final selectedQrisImageUrl = widget.selectedQrisImageUrl;
    final isProcessing = widget.isProcessing;
    final nonCashReferenceSection = widget.nonCashReferenceSection;
    final watchShiftForBranch = widget.watchShiftForBranch;
    final requiresOpenShift = widget.requiresOpenShift;
    final buildShiftWarningBanner = widget.buildShiftWarningBanner;
    final onProcessPayment = widget.onProcessPayment;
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

              // Title & Subtitle
              Center(
                child: SvgPicture.asset(
                  'assets/logos/QRIS Logo - Black - zonalogo.com.svg',
                  height: 24,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  isDynamic ? 'QRIS DINAMIS' : 'QRIS STATIS',
                  key: const Key('qris_modal_title'),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.black,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  isDynamic
                      ? 'Pindai untuk membayar. Nominal otomatis terisi dan terkunci di aplikasi pelanggan.'
                      : 'Pastikan jumlah yang Anda ketik sesuai\ndengan total pada struk/layar kasir.',
                  key: const Key('qris_modal_subtitle'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF6C6B6B),
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Big Centered QR Code
              Center(
                child: (isDynamic && dynamicPayload != null) ||
                        (!isDynamic &&
                            staticPayload != null &&
                            staticPayload.trim().isNotEmpty)
                    ? Container(
                        key: isDynamic
                            ? const Key('dynamic_qris_qr_container')
                            : const Key('static_qris_qr_container'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: QrImageView(
                          key: isDynamic
                              ? const Key('dynamic_qris_qr_image')
                              : const Key('static_qris_qr_image'),
                          data: isDynamic
                              ? dynamicPayload!
                              : staticPayload!.trim(),
                          version: QrVersions.auto,
                          size: 200,
                          backgroundColor: Colors.white,
                          errorCorrectionLevel: QrErrorCorrectLevel.M,
                        ),
                      )
                    : ((selectedQrisImageUrl != null &&
                            selectedQrisImageUrl.trim().isNotEmpty)
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: AuthenticatedNetworkImage(
                              key: ValueKey(
                                'qris_img_${selectedQrisImageUrl}_${effectiveBranchId}_$_retryNonce',
                              ),
                              url: selectedQrisImageUrl,
                              branchId: effectiveBranchId,
                              width: 220,
                              height: 220,
                              fit: BoxFit.contain,
                              loadingBuilder:
                                  (context, child, loadingProgress) {
                                if (loadingProgress == null) return child;
                                return Container(
                                  width: 220,
                                  height: 220,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Center(
                                    child: CircularProgressIndicator(
                                      value:
                                          loadingProgress.expectedTotalBytes !=
                                              null
                                          ? loadingProgress
                                                    .cumulativeBytesLoaded /
                                                loadingProgress
                                                    .expectedTotalBytes!
                                          : null,
                                      strokeWidth: 2,
                                      color: const Color(0xFF18181B),
                                    ),
                                  ),
                                );
                              },
                              errorBuilder: (_, _, _) =>
                                  _buildQrUnavailableState(canRetry: true),
                            ),
                          )
                        : _buildQrUnavailableState(canRetry: false)),
              ),
              const SizedBox(height: 16),

              // Amount
              Center(
                child: Text(
                  'Rp ${CurrencyFormatter.formatNumber(amountDue)}',
                  key: const Key('qris_modal_amount_text'),
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              if (ctx.isDownPayment) ...[
                const SizedBox(height: 4),
                Center(
                  child: Text(
                    'DP dari Total Sewa ${CurrencyFormatter.format(ctx.effectiveContractTotal)} • Sisa ${CurrencyFormatter.format(ctx.remainingAfterCurrentPayment)}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),

              nonCashReferenceSection,
              const SizedBox(height: 16),

              if (needsShift) ...[
                buildShiftWarningBanner(context, effectiveBranchId),
                const SizedBox(height: 12),
              ],

              // Button: PROSES PEMBAYARAN
              ElevatedButton(
                key: const Key('qris_sheet_process_button'),
                onPressed: isProcessing ? null : onProcessPayment,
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
  }
}
