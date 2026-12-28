import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/collateral_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/string_formatter.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../auth/providers/business_provider.dart';
import '../../bookings/domain/return_late_fee_calculator.dart';
import '../../bookings/presentation/exchange_history_sheet.dart';
import '../../bookings/presentation/exchange_wizard_screen.dart';
import '../../bookings/presentation/rental_queue_actions.dart';
import '../../bookings/utils/duration_adjustment_calculator.dart';
import '../providers/cashier_provider.dart';
import 'widgets/pos_detail_payment_history_section.dart';
import 'widgets/pos_detail_sticky_footer.dart';
import 'widgets/pos_void_transaction_dialog.dart';

class PosTransactionDetailSheet extends ConsumerWidget {
  final Map<String, dynamic> booking;
  final ValueChanged<Map<String, dynamic>>? onPaymentRequested;
  final bool isFullPage;

  const PosTransactionDetailSheet({
    super.key,
    required this.booking,
    this.onPaymentRequested,
    this.isFullPage = false,
  });

  /// Opens Rincian Transaksi as a standalone page on tablet and a modal bottom
  /// sheet on mobile.
  static Future<void> show(
    BuildContext context, {
    required Map<String, dynamic> booking,
    ValueChanged<Map<String, dynamic>>? onPaymentRequested,
  }) {
    if (context.isTablet) {
      return Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => PosTransactionDetailSheet(
            booking: booking,
            onPaymentRequested: onPaymentRequested,
            isFullPage: true,
          ),
        ),
      );
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PosTransactionDetailSheet(
        booking: booking,
        onPaymentRequested: onPaymentRequested,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookingId = booking['booking_id'] ?? booking['id'];
    final bookingBranchId = RentalQueueActions.resolveBookingBranchId(booking);
    final activeBranchId = ref.watch(
      businessProvider.select((s) => s.activeBranchId),
    );
    final useBranchScopedProvider =
        bookingBranchId != null && bookingBranchId != activeBranchId;
    final detailAsync = useBranchScopedProvider
        ? ref.watch(
            bookingDetailByBranchProvider((
              bookingId: bookingId,
              branchId: bookingBranchId,
            )),
          )
        : ref.watch(bookingDetailProvider(bookingId));

    final detailBody = detailAsync.when(
      loading: () => booking.isEmpty
          ? const DetailViewSkeleton()
          : _buildContent(context, ref, booking, isLoadingDeep: true),
      error: (err, _) => _buildErrorState(
        err,
        onRetry: () {
          if (useBranchScopedProvider) {
            ref.invalidate(
              bookingDetailByBranchProvider((
                bookingId: bookingId,
                branchId: bookingBranchId,
              )),
            );
          } else {
            ref.invalidate(bookingDetailProvider(bookingId));
          }
        },
      ),
      data: (deepData) => _buildContent(
        context,
        ref,
        deepData.isNotEmpty ? deepData : booking,
      ),
    );

    if (isFullPage) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: const RentCoreAppBar(
          title: 'Rincian Transaksi',
          backgroundColor: AppColors.canvas,
          showBottomBorder: true,
        ),
        body: detailBody,
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFFFFFF),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
        maxWidth: context.isTablet ? 1024 : double.infinity,
      ),
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Rincian Transaksi',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.3,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                InkWell(
                  onTap: () => Navigator.pop(context),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF1F5F9),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: Color(0xFF475569),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Body
          Expanded(child: detailBody),
        ],
      ),
    );
  }

  Widget _buildErrorState(Object err, {required VoidCallback onRetry}) {
    final message = ApiClient.extractErrorMessage(
      err,
      fallback: 'Gagal memuat rincian transaksi.',
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(
                color: Color(0xFFFEF2F2),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 30,
                color: Color(0xFFDC2626),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Gagal Memuat Rincian',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              key: const Key('pos_detail_error_message'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('pos_detail_retry_button'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Coba Lagi'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> b, {
    bool isLoadingDeep = false,
  }) {
    final customer = b['customer'] as Map? ?? {};
    final affiliate = b['affiliate'] as Map? ?? {};
    final creator = b['creator'] as Map? ?? {};
    final items = (b['items'] as List?) ?? [];
    final payments = (b['payments'] as List?) ?? [];
    final extensions = (b['extensions'] as List?) ?? [];
    final exchanges = (b['exchanges'] as List?) ?? [];
    final returnInspection =
        b['return_inspection'] as Map? ?? b['returnInspection'] as Map? ?? {};

    final bookingCode = b['booking_code'] ?? '-';
    final status = (b['status'] ?? 'rented').toString().toLowerCase();
    final paymentStatus = (b['payment_status'] ?? 'paid')
        .toString()
        .toLowerCase();
    final isPaid = paymentStatus == 'paid';

    final totalBill = CurrencyFormatter.parse(b['total_bill']);
    final subtotal = CurrencyFormatter.parse(b['subtotal_amount']);
    final discount = CurrencyFormatter.parse(b['discount_amount']);

    double totalPaid = calculateNetRentalPaid(b);
    final penaltyPaid = calculatePenaltyPaid(b);
    if (totalPaid == 0 && isPaid) {
      totalPaid = totalBill;
    }
    final remainingRentalDue = (totalBill - totalPaid).clamp(
      0.0,
      double.infinity,
    );
    final totalPenaltyDue = resolveTotalPenaltyDue(b);
    final remainingPenaltyDue = (totalPenaltyDue - penaltyPaid).clamp(
      0.0,
      double.infinity,
    );
    final remainingDue = remainingRentalDue + remainingPenaltyDue;

    final lateFeeBreakdown =
        (returnInspection['late_fee_breakdown'] as Map?)
            ?.cast<String, dynamic>() ??
        (b['late_fee_breakdown'] as Map?)?.cast<String, dynamic>() ??
        (b['late_fee_preview'] as Map?)?.cast<String, dynamic>();
    final recordedLateMinutes = int.tryParse(
      (returnInspection['late_minutes'] ?? lateFeeBreakdown?['late_minutes'])
              ?.toString() ??
          '',
    );
    final bookingEndAt = DateFormatter.parseLocal(b['end_at']);
    final effectiveReturnAt =
        DateFormatter.parseLocal(returnInspection['returned_at']) ??
        (bookingEndAt != null && recordedLateMinutes != null
            ? bookingEndAt.add(Duration(minutes: recordedLateMinutes))
            : null);
    final calculatedLateFee = ReturnLateFeeCalculator.calculate(
      booking: b,
      activeBusiness: ref.watch(businessProvider).activeBusiness,
      liveBreakdown: lateFeeBreakdown,
      now: effectiveReturnAt,
    );
    final lateMinutes = recordedLateMinutes ?? calculatedLateFee.lateMinutes;
    final lateFee = CurrencyFormatter.parse(
      returnInspection['late_fee'] ?? lateFeeBreakdown?['late_fee'] ?? 0,
    );
    final gracePeriodMinutes =
        int.tryParse(
          (returnInspection['grace_period_minutes'] ??
                  returnInspection['applied_grace_period_minutes'] ??
                  lateFeeBreakdown?['grace_period_minutes'])
              ?.toString() ??
              '',
        ) ??
        calculatedLateFee.gracePeriodMinutes;
    final rawBillableHours =
        returnInspection['billable_hours'] ??
        lateFeeBreakdown?['billable_hours'];
    final double billableHoursValue = rawBillableHours != null
        ? CurrencyFormatter.parse(rawBillableHours)
        : calculatedLateFee.billableHours;
    final billableHoursLabel =
        billableHoursValue == billableHoursValue.roundToDouble()
        ? '${billableHoursValue.toInt()} Jam Billable'
        : '${billableHoursValue.toStringAsFixed(1)} Jam Billable';
    final rawHourlyRate =
        returnInspection['hourly_rate'] ??
        returnInspection['hourly_late_rate'] ??
        lateFeeBreakdown?['hourly_rate'] ??
        lateFeeBreakdown?['hourly_late_rate'];
    final parsedRawHourlyRate =
        rawHourlyRate != null ? CurrencyFormatter.parse(rawHourlyRate) : 0.0;
    final hourlyRate = parsedRawHourlyRate > 0
        ? parsedRawHourlyRate
        : (billableHoursValue > 0 && lateFee > 0
              ? (lateFee / billableHoursValue)
              : calculatedLateFee.hourlyLateRate);
    final overdueDurationText = lateMinutes >= 60
        ? '${lateMinutes ~/ 60} Jam ${lateMinutes % 60} Menit ($lateMinutes Menit)'
        : '$lateMinutes Menit';
    final penaltyPaymentStatusText = lateFee > 0
        ? (remainingPenaltyDue <= 0
              ? 'Lunas (Terbayar)'
              : (penaltyPaid > 0
                    ? 'Sebagian (Sisa ${CurrencyFormatter.format(remainingPenaltyDue)})'
                    : 'Belum Dibayar'))
        : 'Bebas Denda';

    final isCentral = affiliate['is_central'] == true;
    final rawBranchName =
        (affiliate['name']?.toString() ?? (isCentral ? 'Pusat' : 'Cabang'))
            .trim();
    final formattedBranch = formatTitleCase(rawBranchName);
    final branchLower = formattedBranch.toLowerCase();
    final branchMetaLabel =
        branchLower.startsWith('cabang') || branchLower.startsWith('pusat')
        ? formattedBranch
        : '${isCentral ? 'Pusat' : 'Cabang'} $formattedBranch';

    final isAwaitingHandover = status == 'booked' ||
        status == 'reserved' ||
        status == 'confirmed' ||
        status == 'waiting_handover' ||
        status == 'late_pickup';
    final startAt = DateFormatter.parseLocal(b['start_at']);
    final graceDeadline = DateFormatter.parseLocal(
          b['grace_extended_until'] ?? b['grace_expires_at'],
        ) ??
        startAt?.add(const Duration(minutes: 60));
    final nowLocal = DateTime.now();
    final isOverduePickup = isAwaitingHandover &&
        (status == 'late_pickup' ||
            b['is_late_pickup'] == true ||
            b['is_overdue_pickup'] == true ||
            (graceDeadline != null && graceDeadline.isBefore(nowLocal)));
    final latePickupMinutes = (isOverduePickup && graceDeadline != null)
        ? nowLocal.difference(graceDeadline).inMinutes.clamp(1, 99999)
        : 0;
    final latePickupLabel = latePickupMinutes >= 60
        ? 'Terlambat Ambil (+${latePickupMinutes ~/ 60}j ${latePickupMinutes % 60}m)'
        : (latePickupMinutes > 0
            ? 'Terlambat Ambil (+${latePickupMinutes}m)'
            : 'Terlambat Ambil');

    final isWide = context.isWide;
    final copyCodeButton = InkWell(
      onTap: () {
        Clipboard.setData(ClipboardData(text: bookingCode));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Kode booking disalin ke clipboard'),
          ),
        );
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 28,
        height: 28,
        decoration: isWide
            ? BoxDecoration(
                color: AppColors.canvas,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.hairlineBorder),
              )
            : null,
        alignment: Alignment.center,
        child: const Icon(
          Icons.copy_rounded,
          size: 15,
          color: Color(0xFF64748B),
        ),
      ),
    );

    final statusBadges = <Widget>[
      buildPosStatusChip(paymentStatus, status),
      if (isOverduePickup || status == 'no_show' || status == 'expired')
        Container(
          key: const Key('detail_late_pickup_badge'),
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            color: (status == 'no_show' ||
                    status == 'expired' ||
                    latePickupMinutes >= 60)
                ? const Color(0xFFFEF2F2)
                : const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.schedule_outlined,
                size: 13,
                color: (status == 'no_show' ||
                        status == 'expired' ||
                        latePickupMinutes >= 60)
                    ? const Color(0xFFDC2626)
                    : const Color(0xFFB45309),
              ),
              const SizedBox(width: 4),
              Text(
                status == 'no_show'
                    ? 'NO-SHOW'
                    : (status == 'expired' ? 'KEDALUWARSA' : latePickupLabel),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: (status == 'no_show' ||
                          status == 'expired' ||
                          latePickupMinutes >= 60)
                      ? const Color(0xFFDC2626)
                      : const Color(0xFFB45309),
                ),
              ),
            ],
          ),
        ),
      if (isWide)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.hairlineBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.storefront_outlined,
                size: 14,
                color: AppColors.inkSecondary,
              ),
              const SizedBox(width: 5),
              Text(
                branchMetaLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: AppColors.inkSecondary,
                ),
              ),
            ],
          ),
        ),
    ];

    final headerSummaryWidgets = <Widget>[
      if (isLoadingDeep) ...[
        const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 12),
      ],
      if (isWide) ...[
        Row(
          key: const Key('pos_detail_tablet_top_bar'),
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  bookingCode,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                    fontFamily: 'monospace',
                    fontFeatures: [FontFeature.tabularFigures()],
                    color: AppColors.inkPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                copyCodeButton,
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: statusBadges,
                ),
              ),
            ),
          ],
        ),
        const Divider(
          height: 28,
          thickness: 1,
          color: AppColors.borderSubtle,
        ),
      ] else ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                bookingCode,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                  fontFamily: 'monospace',
                  fontFeatures: [FontFeature.tabularFigures()],
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
            const SizedBox(width: 6),
            copyCodeButton,
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: statusBadges,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(
              Icons.storefront_outlined,
              size: 15,
              color: Color(0xFF64748B),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                branchMetaLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 13,
                  color: Color(0xFF64748B),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const Divider(
          height: 28,
          thickness: 1,
          color: Color(0xFFF1F5F9),
        ),
      ],
    ];

    final showCollateralRow =
        ref.watch(businessProvider).isCollateralEnabled ||
            hasCollateralRecord(b);
    final formattedStartAt = startAt != null
        ? DateFormatter.formatFull(startAt)
        : (b['start_at']?.toString() ?? '-');
    final formattedEndAt = bookingEndAt != null
        ? DateFormatter.formatFull(bookingEndAt)
        : (b['end_at']?.toString() ?? '-');

    Widget buildTabletCard(Widget child) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.canvas,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.hairlineBorder),
        ),
        child: child,
      );
    }

    Widget buildPeriodCell(String label, String value, {bool isDanger = false}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.inkMuted,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDanger ? AppColors.danger : AppColors.inkPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    final partySectionWidgets = <Widget>[
      const Text(
        'PIHAK TERKAIT',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: Color(0xFF94A3B8),
        ),
      ),
      const SizedBox(height: 10),
      if (isWide)
        Row(
          key: const Key('pos_detail_tablet_party_grid'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Penyewa',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      customer['name']?.toString() ?? 'Pelanggan Walk-In',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    if (customer['phone'] != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        customer['phone'].toString(),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.inkSecondary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                    if (showCollateralRow) ...[
                      const SizedBox(height: 3),
                      Text(
                        'Jaminan: ${formatCollateralSummary(b)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Kasir / Petugas',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      creator['name']?.toString() ?? 'Kasir',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      branchMetaLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        )
      else ...[
        buildPosDetailKvRow(
          'Pelanggan',
          customer['name']?.toString() ?? 'Pelanggan Walk-In',
        ),
        if (customer['phone'] != null) ...[
          const SizedBox(height: 6),
          buildPosDetailKvRow('Telepon', customer['phone'].toString()),
        ],
        if (showCollateralRow) ...[
          const SizedBox(height: 6),
          buildPosDetailKvRow(
            'Jaminan',
            formatCollateralSummary(b),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          'Petugas/Kasir: ${creator['name'] ?? 'Kasir'}',
          style: const TextStyle(
            fontSize: 13.5,
            color: Color(0xFF64748B),
          ),
        ),
      ],
    ];

    final unitSectionWidgets = <Widget>[
      const Text(
        'UNIT / BARANG DISEWA',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: Color(0xFF94A3B8),
        ),
      ),
      const SizedBox(height: 10),
      if (items.isEmpty)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Text(
            b['items_summary']?.toString() ?? 'Unit Sewa',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
            ),
          ),
        )
      else
        ...items.map((item) {
          final asset = item['asset'] as Map? ?? {};
          final model = asset['model'] as Map? ?? {};
          final modelName = model['name'] ?? 'Unit Sewa';
          final storage = model['storage_capacity'] ?? '';
          final color = model['color'] ?? '';
          final sn = asset['serial_number'] ?? '-';
          final imei = asset['imei_1'] ?? '-';

          final swapOrBadge = (b['status'] == 'rented' &&
                  item['status'] != 'exchanged')
              ? OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 0,
                    ),
                    backgroundColor: isWide ? AppColors.accentSoft : null,
                    side: BorderSide(
                      color: isWide
                          ? AppColors.accentBorder
                          : const Color(0xFFCBD5E1),
                    ),
                    foregroundColor: isWide
                        ? AppColors.accentPressed
                        : const Color(0xFF0F172A),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: const Icon(
                    Icons.swap_horiz_rounded,
                    size: 14,
                  ),
                  label: const Text(
                    'Tukar Unit',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    final container = ProviderScope.containerOf(
                      context,
                      listen: false,
                    );
                    nav.pop();
                    final res = await nav.push(
                      MaterialPageRoute(
                        builder: (_) => ExchangeWizardScreen(booking: b),
                      ),
                    );
                    if (res != null) {
                      RentalQueueActions
                          .invalidatePostTransactionProvidersWithContainer(
                            container,
                          );
                    }
                  },
                )
              : (item['status'] == 'exchanged'
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'DITUKAR',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    )
                  : null);

          if (isWide) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.hairlineBorder),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.inventory_2_outlined,
                      size: 22,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$modelName $storage $color'.trim(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'SN: $sn • IMEI: $imei',
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: AppColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (swapOrBadge != null) ...[
                    const SizedBox(width: 8),
                    swapOrBadge,
                  ],
                ],
              ),
            );
          }

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.inventory_2_outlined,
                      size: 20,
                      color: Color(0xFF0F172A),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$modelName $storage $color'.trim(),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    ?swapOrBadge,
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'SN: $sn',
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      'IMEI: $imei',
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
    ];

    final exchangeSectionWidgets = exchanges.isEmpty
        ? const <Widget>[]
        : <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'RIWAYAT PERTUKARAN UNIT',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    foregroundColor: const Color(0xFF0F172A),
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 14),
                  label: const Text(
                    'Detail Lengkap',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => ExchangeHistorySheet.show(context, b),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...exchanges.asMap().entries.map((entry) {
              final idx = entry.key + 1;
              final exc = entry.value as Map;
              final oldAsset =
                  exc['old_asset'] as Map? ?? exc['oldAsset'] as Map? ?? {};
              final newAsset =
                  exc['new_asset'] as Map? ?? exc['newAsset'] as Map? ?? {};
              final oldModel = oldAsset['model'] as Map? ?? {};
              final newModel = newAsset['model'] as Map? ?? {};
              final diff = CurrencyFormatter.parse(exc['price_differential']);
              final waived = exc['fee_waived'] == true;
              final timeElapsed = exc['time_elapsed_hours'];
              final category = exc['reported_issue_category'] ?? 'other';

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Pertukaran #$idx  •  ${exc['exchange_reference'] ?? 'EXC-${exc['id']}'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        if (timeElapsed != null)
                          Text(
                            '+${timeElapsed}j dari awal sewa',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          Icons.phonelink_erase_rounded,
                          size: 14,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Lama: ${oldModel['name'] ?? 'Unit Lama'} (${oldAsset['asset_code'] ?? '-'})',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF475569),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        const Icon(
                          Icons.arrow_forward_rounded,
                          size: 14,
                          color: Color(0xFF0F172A),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Ganti: ${newModel['name'] ?? 'Unit Baru'} (${newAsset['asset_code'] ?? '-'})',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Keluhan: "${exc['customer_complaint'] ?? category}"',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const Divider(height: 14, color: Color(0xFFE2E8F0)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          waived
                              ? 'Selisih: Bebas Biaya (Waived)'
                              : (diff > 0
                                    ? 'Selisih: +${CurrencyFormatter.format(diff)}'
                                    : 'Selisih: Setara (Rp 0)'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: waived
                                ? const Color(0xFFB45309)
                                : (diff > 0
                                      ? const Color(0xFF047857)
                                      : const Color(0xFF475569)),
                          ),
                        ),
                        Text(
                          'Staff: ${exc['handler']?['name'] ?? 'Staff'}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ];

    final periodSectionWidgets = <Widget>[
      const Text(
        'PERIODE & DURASI RENTAL',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: Color(0xFF94A3B8),
        ),
      ),
      const SizedBox(height: 10),
      if (isWide) ...[
        Row(
          children: [
            Expanded(child: buildPeriodCell('Mulai Sewa', formattedStartAt)),
            const SizedBox(width: 10),
            Expanded(child: buildPeriodCell('Jadwal Kembali', formattedEndAt)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: buildPeriodCell(
                'Durasi Sewa',
                '${b['duration_hours'] ?? 24} Jam',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: returnInspection['returned_at'] != null
                  ? buildPeriodCell(
                      'Waktu Pengembalian',
                      DateFormatter.formatFull(returnInspection['returned_at']),
                    )
                  : buildPeriodCell(
                      'Keterlambatan',
                      lateMinutes > 0 ? overdueDurationText : 'Tepat Waktu',
                      isDanger: lateMinutes > 0,
                    ),
            ),
          ],
        ),
      ] else ...[
        buildPosTimelineRow('Mulai Rental', b['start_at']),
        const SizedBox(height: 8),
        buildPosTimelineRow('Jadwal Kembali', b['end_at']),
        if (returnInspection['returned_at'] != null) ...[
          const SizedBox(height: 8),
          buildPosTimelineRow(
            'Waktu Pengembalian',
            returnInspection['returned_at'],
          ),
        ],
        const SizedBox(height: 8),
        buildPosDetailKvRow(
          'Total Durasi',
          '${b['duration_hours'] ?? 24} Jam',
        ),
      ],
      if (returnInspection.isNotEmpty &&
          (lateMinutes > 0 || lateFee > 0)) ...[
        const Divider(
          height: 24,
          thickness: 1,
          color: Color(0xFFF1F5F9),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'AUDIT KETERLAMBATAN & DENDA',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: Color(0xFF94A3B8),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: lateFee > 0
                    ? (remainingPenaltyDue <= 0
                          ? const Color(0xFFECFDF5)
                          : const Color(0xFFFFFBEB))
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                lateFee > 0
                    ? (remainingPenaltyDue <= 0 ? 'LUNAS' : 'BELUM LUNAS')
                    : 'GRACE PERIOD',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: lateFee > 0
                      ? (remainingPenaltyDue <= 0
                            ? const Color(0xFF047857)
                            : const Color(0xFFB45309))
                      : const Color(0xFF475569),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        buildPosTimelineRow('Jadwal Kembali', b['end_at']),
        const SizedBox(height: 8),
        buildPosTimelineRow(
          'Waktu Pengembalian',
          returnInspection['returned_at'],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Durasi Keterlambatan',
              style: TextStyle(
                fontSize: 13.5,
                color: Color(0xFF64748B),
              ),
            ),
            Text(
              overdueDurationText,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
                color: lateFee > 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF0F172A),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        buildPosDetailKvRow(
          'Toleransi Bebas Denda',
          '$gracePeriodMinutes Menit (Grace Period)',
        ),
        const SizedBox(height: 8),
        buildPosDetailKvRow(
          'Tarif Denda per Jam',
          '${CurrencyFormatter.format(hourlyRate)} / Jam',
        ),
        const SizedBox(height: 8),
        buildPosDetailKvRow(
          'Jam Keterlambatan Dihitung',
          billableHoursLabel,
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Total Denda Keterlambatan',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
            Text(
              CurrencyFormatter.format(lateFee),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: Color(0xFFDC2626),
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Status Pembayaran Denda',
              style: TextStyle(
                fontSize: 13.5,
                color: Color(0xFF64748B),
              ),
            ),
            Text(
              penaltyPaymentStatusText,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                color: remainingPenaltyDue <= 0
                    ? const Color(0xFF047857)
                    : const Color(0xFFB45309),
              ),
            ),
          ],
        ),
      ],
    ];

    final leftDetailChildren = <Widget>[
      ...partySectionWidgets,
      const Divider(height: 28, thickness: 1, color: Color(0xFFF1F5F9)),
      ...unitSectionWidgets,
      if (exchangeSectionWidgets.isNotEmpty) ...[
        const Divider(height: 28, thickness: 1, color: Color(0xFFF1F5F9)),
        ...exchangeSectionWidgets,
      ],
      const Divider(height: 28, thickness: 1, color: Color(0xFFF1F5F9)),
      ...periodSectionWidgets,
    ];

    final rightDetailChildren = <Widget>[
      // 5. Financial Audit Breakdown
      const Text(
        'RINCIAN TAGIHAN & PEMBAYARAN',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: Color(0xFF94A3B8),
        ),
      ),
      const SizedBox(height: 10),
      buildPosPriceRow('Harga Sewa Pokok', subtotal),
      if (discount > 0) ...[
        const SizedBox(height: 6),
        buildPosPriceRow(
          'Diskon / Voucher',
          -discount,
          isDiscount: true,
        ),
      ],
      if (extensions.isNotEmpty) ...[
        ...extensions.map((ext) {
          final addHours = ext['additional_hours'] ?? 0;
          final addFee = CurrencyFormatter.parse(
            ext['additional_fee'],
          );
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: buildPosPriceRow(
              'Perpanjangan ($addHours Jam)',
              addFee,
            ),
          );
        }),
      ],
      if (exchanges.isNotEmpty) ...[
        ...exchanges.map((exc) {
          final oldAsset =
              (exc['old_asset'] as Map? ?? exc['oldAsset'] as Map? ?? {})
                  .cast<String, dynamic>();
          final newAsset =
              (exc['new_asset'] as Map? ?? exc['newAsset'] as Map? ?? {})
                  .cast<String, dynamic>();
          final oldModel = (oldAsset['model'] as Map?)?['name'] ?? 'Unit Lama';
          final newModel = (newAsset['model'] as Map?)?['name'] ?? 'Unit Baru';
          final diff = CurrencyFormatter.parse(
            exc['price_differential'],
          );
          final waived = exc['fee_waived'] == true;
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: buildPosPriceRow(
              waived
                  ? 'Tukar: $oldModel ➔ $newModel (Waived)'
                  : 'Tukar: $oldModel ➔ $newModel',
              waived ? 0.0 : diff,
            ),
          );
        }),
      ],
      if (returnInspection.isNotEmpty) ...[
        if (CurrencyFormatter.parse(returnInspection['late_fee']) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: buildPosPriceRow(
              'Denda Keterlambatan',
              CurrencyFormatter.parse(returnInspection['late_fee']),
            ),
          ),
        if (CurrencyFormatter.parse(returnInspection['damage_fee']) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: buildPosPriceRow(
              'Biaya Kerusakan/Denda',
              CurrencyFormatter.parse(returnInspection['damage_fee']),
            ),
          ),
      ],
      const Divider(height: 20, color: Color(0xFFF1F5F9)),
      buildPosPriceRow(
        'TOTAL TAGIHAN',
        totalBill + totalPenaltyDue,
        isBold: true,
        fontSize: 14.5,
      ),
      const SizedBox(height: 6),
      buildPosPriceRow(
        'Total Terbayar',
        totalPaid + penaltyPaid,
        color: const Color(0xFF047857),
      ),
      const SizedBox(height: 8),
      if (isWide)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: remainingDue > 0
                ? const Color(0xFFFFFBEB)
                : AppColors.successLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: remainingDue > 0
                  ? const Color(0xFFFDE68A)
                  : const Color(0xFFA7F3D0),
            ),
          ),
          child: buildPosPriceRow(
            'Sisa Tagihan',
            remainingDue,
            isBold: true,
            color: remainingDue > 0
                ? const Color(0xFFB45309)
                : AppColors.success,
            fontSize: 13.5,
          ),
        )
      else
        buildPosPriceRow(
          'Sisa Tagihan',
          remainingDue,
          isBold: true,
          color: remainingDue > 0
              ? const Color(0xFFDC2626)
              : const Color(0xFF047857),
          fontSize: 14.5,
        ),

      if (!isWide)
        PosDetailPaymentHistorySection(
          payments: payments,
          booking: b,
          onVoidPressed: (p, bookingId, branchId) => _showVoidDialog(
            context,
            p,
            bookingId,
            branchId: branchId,
          ),
        ),
    ];

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isWide ? 24 : 20,
              isWide ? 18 : 16,
              isWide ? 24 : 20,
              24,
            ),
            child: ResponsiveContentBox(
              maxWidth: isWide ? 1024 : double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...headerSummaryWidgets,
                  if (isWide)
                    ResponsiveSplitView(
                      breakpoint: AppBreakpoints.wide,
                      leftFlex: 115,
                      rightFlex: 85,
                      gap: 18,
                      left: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          buildTabletCard(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: partySectionWidgets,
                            ),
                          ),
                          const SizedBox(height: 14),
                          buildTabletCard(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: unitSectionWidgets,
                            ),
                          ),
                          if (exchangeSectionWidgets.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            buildTabletCard(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: exchangeSectionWidgets,
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          buildTabletCard(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: periodSectionWidgets,
                            ),
                          ),
                        ],
                      ),
                      right: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          buildTabletCard(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: rightDetailChildren,
                            ),
                          ),
                          if (payments.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            PosDetailPaymentHistorySection(
                              payments: payments,
                              booking: b,
                              asCard: true,
                              onVoidPressed: (p, bookingId, branchId) =>
                                  _showVoidDialog(
                                    context,
                                    p,
                                    bookingId,
                                    branchId: branchId,
                                  ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else ...[
                    ...leftDetailChildren,
                    const Divider(
                      height: 28,
                      thickness: 1,
                      color: Color(0xFFF1F5F9),
                    ),
                    ...rightDetailChildren,
                  ],
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),
        PosDetailStickyFooter(
          booking: b,
          isAwaitingHandover: isAwaitingHandover,
          isOverduePickup: isOverduePickup,
          remainingDue: remainingDue,
          totalAmount: totalBill + totalPenaltyDue,
          onPaymentRequested: onPaymentRequested,
        ),
      ],
    );
  }

  void _showVoidDialog(
    BuildContext context,
    Map p,
    dynamic bookingId, {
    int? branchId,
  }) {
    showDialog(
      context: context,
      builder: (dialogCtx) => PosVoidTransactionDialog(
        payment: p,
        bookingId: bookingId,
        branchId: branchId,
      ),
    );
  }
}
