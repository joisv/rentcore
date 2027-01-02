import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../shared/widgets/responsive_layout.dart';
import 'direct_rental_helpers.dart';

class DirectRentalReceiptMetaRow extends StatelessWidget {
  final String label;
  final String value;

  const DirectRentalReceiptMetaRow({
    super.key,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13.5,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DirectRentalReceiptTotalRow extends StatelessWidget {
  final String label;
  final String value;
  final Color labelColor;
  final Color valueColor;
  final FontWeight labelWeight;
  final FontWeight valueWeight;
  final double labelSize;
  final double valueSize;

  const DirectRentalReceiptTotalRow({
    super.key,
    required this.label,
    required this.value,
    this.labelColor = const Color(0xFF64748B),
    this.valueColor = const Color(0xFF0F172A),
    this.labelWeight = FontWeight.w400,
    this.valueWeight = FontWeight.w600,
    this.labelSize = 13.5,
    this.valueSize = 13.5,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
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
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class DirectRentalCompactScheduleBlock extends StatelessWidget {
  final bool isUnitSelected;
  final int? selectedDuration;
  final bool isScheduledBooking;
  final DateTime? scheduledStartAt;
  final double basePrice;
  final String returnDeadlineLabel;
  final String? scheduleValidationError;
  final VoidCallback onPickScheduledDateTime;
  final VoidCallback onResetToImmediateRental;

  const DirectRentalCompactScheduleBlock({
    super.key,
    required this.isUnitSelected,
    required this.selectedDuration,
    required this.isScheduledBooking,
    required this.scheduledStartAt,
    required this.basePrice,
    required this.returnDeadlineLabel,
    required this.scheduleValidationError,
    required this.onPickScheduledDateTime,
    required this.onResetToImmediateRental,
  });

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF0F172A);
    const muted = Color(0xFF64748B);
    final showReturnRow = isUnitSelected && selectedDuration != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'WAKTU MULAI',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: AppColors.inkMuted,
          ),
        ),
        const SizedBox(height: 6),
        Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: const Key('inline_start_time_row'),
            onTap: onPickScheduledDateTime,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
              ),
              child: (!isScheduledBooking || scheduledStartAt == null)
                  ? Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 18,
                          color: ink,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Mulai Sekarang',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: ink,
                            ),
                          ),
                        ),
                        InkWell(
                          key: const Key('inline_schedule_action'),
                          onTap: onPickScheduledDateTime,
                          borderRadius: BorderRadius.circular(6),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            child: Text(
                              'Jadwalkan ›',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        const Icon(
                          Icons.event_rounded,
                          size: 18,
                          color: ink,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                DateFormatter.formatFull(scheduledStartAt),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              ),
                              const Text(
                                'Booking Terjadwal',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          key: const Key('inline_reset_now_action'),
                          onTap: onResetToImmediateRental,
                          borderRadius: BorderRadius.circular(6),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            child: Text(
                              'Sekarang',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: muted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        if (showReturnRow) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  returnDeadlineLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                CurrencyFormatter.format(basePrice),
                key: const Key('booking_duration_live_subtotal'),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ],
          ),
        ],
        if (scheduleValidationError != null) ...[
          const SizedBox(height: 6),
          Text(
            scheduleValidationError!,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.danger,
            ),
          ),
        ],
      ],
    );
  }
}

class DirectRentalScheduledPaymentSelector extends StatelessWidget {
  final double totalPayable;
  final ScheduledPaymentOption selectedOption;
  final TextEditingController dpAmountController;
  final ValueChanged<ScheduledPaymentOption> onOptionSelected;
  final VoidCallback onDpChanged;

  const DirectRentalScheduledPaymentSelector({
    super.key,
    required this.totalPayable,
    required this.selectedOption,
    required this.dpAmountController,
    required this.onOptionSelected,
    required this.onDpChanged,
  });

  @override
  Widget build(BuildContext context) {
    final dpParsed = CurrencyFormatter.parse(dpAmountController.text);
    final remainingAfterDp = (totalPayable - dpParsed).clamp(0.0, totalPayable);

    Widget buildRadioRow({
      required Key key,
      required ScheduledPaymentOption option,
      required String title,
    }) {
      final isSelected = selectedOption == option;
      return InkWell(
        key: key,
        onTap: () => onOptionSelected(option),
        child: SizedBox(
          height: 46,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(
                  isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                  size: 18,
                  color: isSelected ? AppColors.accent : AppColors.textMuted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: const Color(0xFF111111),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'PEMBAYARAN',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
            color: Color(0xFF6B7280),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                buildRadioRow(
                  key: const Key('payment_option_full'),
                  option: ScheduledPaymentOption.full,
                  title: 'Bayar Lunas',
                ),
                const Divider(height: 1, thickness: 1, color: Color(0xFFF3F4F6)),
                buildRadioRow(
                  key: const Key('payment_option_dp'),
                  option: ScheduledPaymentOption.dp,
                  title: 'Bayar DP',
                ),
                if (selectedOption == ScheduledPaymentOption.dp) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          key: const Key('dp_amount_field'),
                          controller: dpAmountController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          onChanged: (_) => onDpChanged(),
                          decoration: InputDecoration(
                            labelText: 'Nominal DP (Rp)',
                            hintText: 'Contoh: 150000',
                            isDense: true,
                            prefixText: 'Rp ',
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                color: Color(0xFF111111),
                                width: 1.2,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Sisa saat ambil: ${CurrencyFormatter.format(remainingAfterDp)}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Divider(height: 1, thickness: 1, color: Color(0xFFF3F4F6)),
                buildRadioRow(
                  key: const Key('toggle_scheduled_pay_later'),
                  option: ScheduledPaymentOption.payLater,
                  title: 'Bayar Saat Ambil',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class DirectRentalStep3SummarySection extends StatelessWidget {
  final String deviceModelName;
  final String durationLabel;
  final bool isFloating;
  final String unitCode;
  final double basePrice;
  final List<Map<String, dynamic>> selectedAddons;
  final double Function(Map<String, dynamic> addon) computeAddonPrice;
  final double addonSubtotal;
  final double discountAmount;
  final double totalPayable;
  final bool isScheduledBooking;
  final DateTime? scheduledStartAt;
  final DateTime graceDeadline;
  final String returnTimeWithWib;
  final String returnTimeWithoutWib;
  final String customerName;
  final String customerPhone;
  final bool showCollateralSummary;
  final String collateralSummary;
  final ScheduledPaymentOption scheduledPaymentOption;
  final TextEditingController dpAmountController;
  final ValueChanged<ScheduledPaymentOption> onPaymentOptionSelected;
  final VoidCallback onDpChanged;
  final Widget? voucherSection;

  const DirectRentalStep3SummarySection({
    super.key,
    required this.deviceModelName,
    required this.durationLabel,
    required this.isFloating,
    required this.unitCode,
    required this.basePrice,
    required this.selectedAddons,
    required this.computeAddonPrice,
    required this.addonSubtotal,
    required this.discountAmount,
    required this.totalPayable,
    required this.isScheduledBooking,
    required this.scheduledStartAt,
    required this.graceDeadline,
    required this.returnTimeWithWib,
    required this.returnTimeWithoutWib,
    required this.customerName,
    required this.customerPhone,
    required this.showCollateralSummary,
    required this.collateralSummary,
    required this.scheduledPaymentOption,
    required this.dpAmountController,
    required this.onPaymentOptionSelected,
    required this.onDpChanged,
    this.voucherSection,
  });

  @override
  Widget build(BuildContext context) {
    final isWide = context.isWide;
    return Padding(
      padding: EdgeInsets.only(top: isWide ? 0 : 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isWide ? 'Ringkasan' : 'RINGKASAN',
            style: isWide
                ? const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: AppColors.inkPrimary,
                  )
                : const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: AppColors.inkMuted,
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      deviceModelName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      () {
                        final parts = <String>[
                          if (durationLabel.trim().isNotEmpty)
                            durationLabel.trim(),
                          if (isFloating)
                            'Floating Unit'
                          else if (unitCode.trim().isNotEmpty &&
                              unitCode.trim() != '-')
                            unitCode.trim(),
                        ];
                        return parts.isEmpty
                            ? 'Belum ada unit dipilih'
                            : parts.join(' • ');
                      }(),
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                CurrencyFormatter.format(basePrice),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (selectedAddons.isNotEmpty)
            for (final addon in selectedAddons) ...[
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final addonModel = addon['model'] as Map? ?? {};
                  final addonName = addonModel['name']?.toString() ?? 'Aksesoris';
                  final rawCode = addon['asset_code']?.toString().trim();
                  final addonCode =
                      (rawCode != null && rawCode.isNotEmpty) ? rawCode : null;
                  final qty = (addon['qty'] as num?)?.toInt() ??
                      (addon['quantity'] as num?)?.toInt() ??
                      1;
                  final price = computeAddonPrice(addon);
                  final subtitle =
                      'Add-on${addonCode != null ? ' • $addonCode' : ''}${qty > 1 ? ' • ${qty}x' : ''}';
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              addonName,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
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
                      const SizedBox(width: 12),
                      Text(
                        CurrencyFormatter.format(price),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          const SizedBox(height: 20),
          if (isScheduledBooking && scheduledStartAt != null) ...[
            DirectRentalReceiptMetaRow(
              label: 'Jadwal Ambil',
              value:
                  '${DateFormatter.formatFull(scheduledStartAt)} (Batas ${DateFormatter.formatTime(graceDeadline)})',
            ),
            DirectRentalReceiptMetaRow(
              label: 'Kembali',
              value: returnTimeWithWib,
            ),
          ] else ...[
            DirectRentalReceiptMetaRow(
              label: 'Waktu Sewa',
              value: 'Mulai Sekarang • Kembali $returnTimeWithoutWib',
            ),
          ],
          DirectRentalReceiptMetaRow(
            label: 'Penyewa',
            value: '$customerName${customerPhone.isNotEmpty ? ' • $customerPhone' : ''}',
          ),
          if (showCollateralSummary && collateralSummary.isNotEmpty)
            DirectRentalReceiptMetaRow(label: 'Jaminan', value: collateralSummary),
          const SizedBox(height: 20),
          DirectRentalReceiptTotalRow(
            label: 'Subtotal Unit',
            value: CurrencyFormatter.format(basePrice),
          ),
          if (selectedAddons.isNotEmpty)
            DirectRentalReceiptTotalRow(
              label: 'Subtotal Add-on (${selectedAddons.length}x)',
              value: CurrencyFormatter.format(addonSubtotal),
            ),
          if (discountAmount > 0)
            DirectRentalReceiptTotalRow(
              label: 'Diskon Voucher',
              value: '- ${CurrencyFormatter.format(discountAmount)}',
              labelColor: const Color(0xFF059669),
              valueColor: const Color(0xFF059669),
              valueWeight: FontWeight.w600,
            ),
          if (voucherSection != null) ...[
            const SizedBox(height: 14),
            const Text(
              'Kode Voucher (Opsional)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            voucherSection!,
          ],
          const SizedBox(height: 12),
          if (isWide)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.hairlineBorder),
              ),
              child: DirectRentalReceiptTotalRow(
                label: 'Total Tagihan',
                value: CurrencyFormatter.format(totalPayable),
                labelColor: AppColors.inkPrimary,
                valueColor: AppColors.inkPrimary,
                labelWeight: FontWeight.w600,
                valueWeight: FontWeight.w700,
                labelSize: 13.5,
                valueSize: 18,
              ),
            )
          else
            DirectRentalReceiptTotalRow(
              label: 'Total Tagihan',
              value: CurrencyFormatter.format(totalPayable),
              labelColor: const Color(0xFF0F172A),
              valueColor: const Color(0xFF0F172A),
              labelWeight: FontWeight.w700,
              valueWeight: FontWeight.w700,
              labelSize: 15,
              valueSize: 18,
            ),
          if (isScheduledBooking) ...[
            const SizedBox(height: 20),
            DirectRentalScheduledPaymentSelector(
              totalPayable: totalPayable,
              selectedOption: scheduledPaymentOption,
              dpAmountController: dpAmountController,
              onOptionSelected: onPaymentOptionSelected,
              onDpChanged: onDpChanged,
            ),
          ],
        ],
      ),
    );
  }
}
