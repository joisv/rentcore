import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';

Widget buildPosDetailKvRow(String label, String value) {
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 13.5,
          color: Color(0xFF64748B),
        ),
      ),
      const SizedBox(width: 12),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
            color: Color(0xFF0F172A),
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}

Widget buildPosStatusChip(String paymentStatus, String bookingStatus) {
  final isPaid = paymentStatus == 'paid';
  final isPartial = paymentStatus == 'partial';
  final bg = isPaid
      ? const Color(0xFFECFDF5)
      : (isPartial ? const Color(0xFFFFFBEB) : const Color(0xFFFEF2F2));
  final fg = isPaid
      ? const Color(0xFF047857)
      : (isPartial ? const Color(0xFFB45309) : const Color(0xFFDC2626));

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      isPaid ? 'Lunas' : (isPartial ? 'Sebagian' : 'Belum Lunas'),
      style: TextStyle(
        color: fg,
        fontWeight: FontWeight.w600,
        fontSize: 11.5,
      ),
    ),
  );
}

Widget buildPosTimelineRow(String label, dynamic value) {
  final parsed = DateFormatter.parseLocal(value);
  final strVal = parsed != null
      ? DateFormatter.formatFull(parsed)
      : (value?.toString() ?? '-');
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Expanded(
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13.5,
            color: Color(0xFF64748B),
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: 8),
      Text(
        strVal,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
          color: Color(0xFF0F172A),
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

Widget buildPosPriceRow(
  String label,
  double amount, {
  bool isBold = false,
  bool isDiscount = false,
  Color? color,
  double fontSize = 13.5,
}) {
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
            color: color ??
                (isBold ? const Color(0xFF0F172A) : const Color(0xFF475569)),
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: 8),
      Text(
        (isDiscount ? '- ' : '') + CurrencyFormatter.format(amount.abs()),
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
          color: isDiscount
              ? const Color(0xFFDC2626)
              : (color ?? const Color(0xFF0F172A)),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class PosDetailPaymentHistorySection extends StatelessWidget {
  final List payments;
  final Map<String, dynamic> booking;
  final void Function(Map payment, dynamic bookingId, int? branchId)
      onVoidPressed;
  final bool asCard;

  const PosDetailPaymentHistorySection({
    super.key,
    required this.payments,
    required this.booking,
    required this.onVoidPressed,
    this.asCard = false,
  });

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) return const SizedBox.shrink();
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!asCard)
          const Divider(
            height: 28,
            thickness: 1,
            color: Color(0xFFF1F5F9),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Riwayat Pembayaran',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: Color(0xFF94A3B8),
              ),
            ),
            if (asCard)
              Text(
                '${payments.length} transaksi',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.inkSecondary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ...payments.map((p) {
          final pAmt = CurrencyFormatter.parse(p['amount']);
          final rawMethod =
              (p['payment_method'] is Map
                  ? p['payment_method']['name']
                  : p['payment_method']) ??
              'Tunai';
          final pMethod = rawMethod.toString().toLowerCase().contains('qris')
              ? 'QRIS'
              : rawMethod;
          final rawDate = p['transacted_at'] ?? p['created_at'] ?? '';
          final pDate = DateFormatter.formatFull(rawDate);
          final pCashier =
              (p['processor'] is Map
                  ? p['processor']['name']
                  : (p['processed_by'] is Map
                      ? p['processed_by']['name']
                      : p['processed_by'])) ??
              'Kasir';
          final pType = p['type']?.toString().toLowerCase();
          final pTypeLabel =
              p['type_label'] ??
              (pType == 'penalty'
                  ? 'Denda Keterlambatan'
                  : (pType == 'extension' ? 'Perpanjangan' : 'Sewa Kontrak'));
          final pStatus = p['status']?.toString().toLowerCase();
          final isVoided = pStatus == 'void' || pStatus == 'voided';

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(asCard ? 10 : 12),
              border: Border.all(
                color: asCard
                    ? AppColors.borderSubtle
                    : AppColors.hairlineBorder,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$pMethod • $pTypeLabel',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: Color(0xFF0F172A),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$pDate • Oleh: $pCashier',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          CurrencyFormatter.format(pAmt),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            color: (asCard && !isVoided)
                                ? AppColors.success
                                : const Color(0xFF0F172A),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (asCard && !isVoided) ...[
                          const SizedBox(height: 2),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.successLight,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Berhasil',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.success,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (!isVoided) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        icon: const Icon(
                          Icons.cancel_outlined,
                          size: 18,
                          color: Color(0xFFDC2626),
                        ),
                        tooltip: 'Batalkan Pembayaran (Void)',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () => onVoidPressed(
                          p,
                          booking['id'] ?? booking['booking_id'],
                          (p['affiliate_id'] as num?)?.toInt() ??
                              (p['branch_id'] as num?)?.toInt() ??
                              (booking['affiliate_id'] as num?)?.toInt() ??
                              (booking['branch_id'] as num?)?.toInt(),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );

    if (!asCard) return content;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: content,
    );
  }
}
