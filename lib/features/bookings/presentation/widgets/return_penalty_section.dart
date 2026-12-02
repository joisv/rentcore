import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';

class ReturnPenaltySection extends StatelessWidget {
  final DateTime? endAt;
  final DateTime now;
  final int lateMinutes;
  final String formattedOverdueDuration;
  final double hourlyLateRate;
  final String rateSourceLabel;
  final String breakdownFormulaText;
  final int gracePeriodMinutes;
  final String graceMode;
  final bool wasCapped;
  final double? dailyRateCap;
  final double calculatedPenalty;
  final double penaltyAmount;
  final double waivedAmount;
  final bool canWaiveLateFee;
  final bool enableWaiver;
  final bool payPenaltyNow;
  final TextEditingController waiverAmountController;
  final TextEditingController waiverReasonController;
  final VoidCallback onToggleWaiver;
  final VoidCallback onWaiverChanged;
  final VoidCallback onFullWaive;
  final ValueChanged<String> onSelectWaiverPreset;
  final ValueChanged<bool> onPayPenaltyNowChanged;

  const ReturnPenaltySection({
    super.key,
    required this.endAt,
    required this.now,
    required this.lateMinutes,
    required this.formattedOverdueDuration,
    required this.hourlyLateRate,
    required this.rateSourceLabel,
    required this.breakdownFormulaText,
    required this.gracePeriodMinutes,
    required this.graceMode,
    required this.wasCapped,
    required this.dailyRateCap,
    required this.calculatedPenalty,
    required this.penaltyAmount,
    required this.waivedAmount,
    required this.canWaiveLateFee,
    required this.enableWaiver,
    required this.payPenaltyNow,
    required this.waiverAmountController,
    required this.waiverReasonController,
    required this.onToggleWaiver,
    required this.onWaiverChanged,
    required this.onFullWaive,
    required this.onSelectWaiverPreset,
    required this.onPayPenaltyNowChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Penyelesaian Denda',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.format(penaltyAmount),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFDC2626),
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                key: const Key('late_fee_breakdown_card'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFFE2E8F0),
                    width: 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Jadwal Kembali',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            endAt != null
                                ? DateFormatter.formatFull(endAt!)
                                : '-',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Waktu Aktual',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            DateFormatter.formatFull(now),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Durasi Terlambat',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '$formattedOverdueDuration ($lateMinutes menit)',
                            key: const Key('late_fee_overdue_duration_value'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFDC2626),
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      key: const Key('late_fee_rate_source_row'),
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Tarif Berlaku & Sumber',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '${CurrencyFormatter.format(hourlyLateRate)}/jam • $rateSourceLabel',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                    const Divider(
                      height: 16,
                      thickness: 1,
                      color: Color(0xFFE2E8F0),
                    ),
                    const Text(
                      'Perhitungan',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      breakdownFormulaText,
                      key: const Key('late_fee_breakdown_formula'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Toleransi',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$gracePeriodMinutes menit (${graceMode == 'forfeit' ? 'Hangus jika lewat' : 'Potong durasi'})',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                          textAlign: TextAlign.end,
                        ),
                      ],
                    ),
                    if (wasCapped && dailyRateCap != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Batas Maksimal Harian',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Dibatasi ${CurrencyFormatter.format(dailyRateCap!)}/hari',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFB45309),
                            ),
                            textAlign: TextAlign.end,
                          ),
                        ],
                      ),
                    ],
                    const Divider(
                      height: 16,
                      thickness: 1,
                      color: Color(0xFFE2E8F0),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Denda Keterlambatan',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          CurrencyFormatter.format(calculatedPenalty),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          textAlign: TextAlign.end,
                        ),
                      ],
                    ),
                    if (canWaiveLateFee &&
                        enableWaiver &&
                        waivedAmount > 0) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Keringanan / Diskon',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF047857),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '- ${CurrencyFormatter.format(waivedAmount)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF047857),
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      key: const Key('late_fee_total_row'),
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Total Denda Keterlambatan',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(penaltyAmount),
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFDC2626),
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (canWaiveLateFee) ...[
                InkWell(
                  key: const Key('waiver_toggle'),
                  onTap: onToggleWaiver,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          enableWaiver
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 20,
                          color: enableWaiver
                              ? const Color(0xFF0F172A)
                              : const Color(0xFF64748B),
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Sesuaikan / Bebaskan Denda',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (enableWaiver) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('waiver_amount_input'),
                          controller: waiverAmountController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (_) => onWaiverChanged(),
                          style: const TextStyle(
                            fontSize: 14,
                            color: Color(0xFF0F172A),
                          ),
                          decoration: InputDecoration(
                            labelText: 'Nominal Keringanan',
                            prefixText: 'Rp ',
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFF0F172A),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        key: const Key('waiver_full_chip'),
                        backgroundColor: const Color(0xFFF8FAFC),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        label: const Text(
                          'Bebaskan 100%',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        onPressed: onFullWaive,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [
                        (
                          key: 'waiver_reason_chip_macet',
                          label: 'Macet / Hujan',
                        ),
                        (key: 'waiver_reason_chip_unit', label: 'Kendala Unit'),
                        (
                          key: 'waiver_reason_chip_toko',
                          label: 'Kebijakan Toko',
                        ),
                      ])
                        ChoiceChip(
                          key: Key(preset.key),
                          label: Text(
                            preset.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: waiverReasonController.text.trim() ==
                                      preset.label
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          selected:
                              waiverReasonController.text.trim() == preset.label,
                          selectedColor: const Color(0xFF0F172A),
                          backgroundColor: const Color(0xFFF8FAFC),
                          showCheckmark: false,
                          side: BorderSide(
                            color: waiverReasonController.text.trim() ==
                                    preset.label
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFE2E8F0),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          onSelected: (_) => onSelectWaiverPreset(preset.label),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('waiver_reason_input'),
                    controller: waiverReasonController,
                    maxLines: 2,
                    onChanged: (_) => onWaiverChanged(),
                    style: const TextStyle(
                      fontSize: 14,
                      color: Color(0xFF0F172A),
                    ),
                    decoration: InputDecoration(
                      labelText: 'Alasan Keringanan / Pembebasan (Wajib) *',
                      hintText:
                          'Pilih alasan cepat di atas atau tulis catatan khusus',
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: Color(0xFFE2E8F0),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: Color(0xFF0F172A),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ] else ...[
                Container(
                  key: const Key('waiver_owner_only_notice'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFFE2E8F0),
                      width: 1,
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: Color(0xFF64748B),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Penyesuaian atau pembebasan denda hanya diizinkan untuk Owner.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (penaltyAmount > 0) ...[
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => onPayPenaltyNowChanged(true),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: payPenaltyNow
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: payPenaltyNow
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          payPenaltyNow
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: payPenaltyNow
                              ? Colors.white
                              : const Color(0xFF64748B),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Bayar Sekarang',
                            style: TextStyle(
                              color: payPenaltyNow
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => onPayPenaltyNowChanged(false),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: !payPenaltyNow
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: !payPenaltyNow
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          !payPenaltyNow
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: !payPenaltyNow
                              ? Colors.white
                              : const Color(0xFF64748B),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Bayar Nanti (Catat ke Tagihan)',
                            style: TextStyle(
                              color: !payPenaltyNow
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
