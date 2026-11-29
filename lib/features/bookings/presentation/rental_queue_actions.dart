import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/services/thermal_printer_service.dart';
import '../../../core/utils/collateral_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../shared/widgets/collateral_picker_section.dart';
import '../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../auth/providers/business_provider.dart';
import '../../cashier/presentation/pos_transaction_detail_sheet.dart';
import '../../cashier/providers/cashier_provider.dart';
import '../../home/providers/dashboard_provider.dart';
import '../../payments/models/payment_context.dart';
import '../../payments/presentation/payment_page.dart';
import '../../printer/providers/printer_provider.dart';
import '../../vouchers/providers/voucher_provider.dart';
import '../providers/booking_provider.dart';
import 'exchange_wizard_screen.dart';
import 'return_wizard_screen.dart';

class _AdjustmentTarget {
  final int? itemId;
  final String label;
  final String shortName;
  final bool isPrimary;
  final int currentDurationHours;
  final double currentPrice;
  final Map<String, dynamic>? model;

  const _AdjustmentTarget({
    this.itemId,
    required this.label,
    required this.shortName,
    required this.isPrimary,
    required this.currentDurationHours,
    required this.currentPrice,
    this.model,
  });
}

class _DurationOption {
  final int? rateId;
  final int hours;
  final double price;
  final String label;
  final bool isQuickHour;

  const _DurationOption({
    this.rateId,
    required this.hours,
    required this.price,
    required this.label,
    this.isQuickHour = false,
  });
}

List<_DurationOption> _getDurationOptionsForTarget(
  Map<String, dynamic>? model, {
  double? fallbackCurrentPrice,
  int? fallbackCurrentHours,
}) {
  final rawTiers =
      (model?['pricing_tiers'] as List?) ??
      (model?['pricingTiers'] as List?) ??
      [];
  final tierOptions = <_DurationOption>[];

  for (final t in rawTiers) {
    if (t is Map) {
      final rateId = (t['id'] is num)
          ? (t['id'] as num).toInt()
          : int.tryParse(t['id']?.toString() ?? '');
      final val = int.tryParse(t['duration_value']?.toString() ?? '') ?? 0;
      final unit = (t['duration_unit']?.toString() ?? 'hour').toLowerCase();
      var hours = int.tryParse(t['duration_hours']?.toString() ?? '0') ?? 0;
      if (hours <= 0 && val > 0) {
        if (unit == 'day' || unit == 'hari') {
          hours = val * 24;
        } else if (unit == 'week' || unit == 'minggu') {
          hours = val * 168;
        } else {
          hours = val;
        }
      }
      final price = (t['price'] is num)
          ? (t['price'] as num).toDouble()
          : (double.tryParse(t['price']?.toString() ?? '0') ?? 0.0);
      final isActive = t['is_active'] != false;
      if (hours > 0 && isActive) {
        final effectiveVal = val > 0
            ? val
            : (hours % 24 == 0 ? hours ~/ 24 : hours);
        String lbl;
        if (unit == 'day' || unit == 'hari' || (hours >= 24 && hours % 24 == 0 && unit != 'hour')) {
          final days = (unit == 'day' || unit == 'hari')
              ? effectiveVal
              : (hours ~/ 24);
          lbl = '$days Hari ($hours Jam)';
        } else if (unit == 'week' || unit == 'minggu') {
          lbl = '$effectiveVal Minggu ($hours Jam)';
        } else {
          lbl = '$hours Jam';
        }
        tierOptions.add(
          _DurationOption(
            rateId: rateId,
            hours: hours,
            price: price,
            label: lbl,
            isQuickHour: false,
          ),
        );
      }
    }
  }

  tierOptions.sort((a, b) => a.hours.compareTo(b.hours));

  // Derive base hourly rate for prorating quick-hour chips (1, 3, 6, 12 Jam)
  double? baseHourlyRate;
  final rawTierHourly = model?['tier']?['hourly_rate'] ?? model?['hourly_rate'];
  if (rawTierHourly is num && rawTierHourly > 0) {
    baseHourlyRate = rawTierHourly.toDouble();
  }
  if (baseHourlyRate == null && tierOptions.isNotEmpty) {
    final dayTier = tierOptions.where((o) => o.hours == 24).firstOrNull;
    if (dayTier != null && dayTier.price > 0) {
      baseHourlyRate = dayTier.price / 24.0;
    } else {
      final firstTier = tierOptions.first;
      if (firstTier.hours > 0 && firstTier.price > 0) {
        baseHourlyRate = firstTier.price / firstTier.hours;
      }
    }
  }
  if (baseHourlyRate == null &&
      fallbackCurrentPrice != null &&
      fallbackCurrentPrice > 0 &&
      fallbackCurrentHours != null &&
      fallbackCurrentHours > 0) {
    baseHourlyRate = fallbackCurrentPrice / fallbackCurrentHours;
  }
  baseHourlyRate ??= 15000.0;

  final combined = <_DurationOption>[...tierOptions];
  const quickHours = [1, 3, 6, 12];
  for (final h in quickHours) {
    if (!combined.any((o) => o.hours == h)) {
      final proratedPrice = ((baseHourlyRate * h) / 500).round() * 500.0;
      combined.add(
        _DurationOption(
          hours: h,
          price: proratedPrice > 0 ? proratedPrice : (baseHourlyRate * h).roundToDouble(),
          label: '$h Jam',
          isQuickHour: true,
        ),
      );
    }
  }

  if (tierOptions.isEmpty && !combined.any((o) => o.hours == 24)) {
    combined.add(
      _DurationOption(
        hours: 24,
        price: (baseHourlyRate * 24).roundToDouble(),
        label: '1 Hari (24 Jam)',
        isQuickHour: false,
      ),
    );
  }

  combined.sort((a, b) => a.hours.compareTo(b.hours));
  return combined;
}

/// Shared rental queue actions used by Beranda (Dashboard) and Bookings views.
class RentalQueueActions {
  RentalQueueActions._();

  static const List<({List<String> keywords, IconData icon})>
  _categoryIconRules = [
    (
      keywords: [
        'tenda',
        'camp',
        'outdoor',
        'gunung',
        'carrier',
        'sleeping bag',
        'matras',
        'flysheet',
      ],
      icon: Icons.cabin_rounded,
    ),
    (
      keywords: [
        'kamera',
        'camera',
        'dslr',
        'mirrorless',
        'lensa',
        'lens',
        'sony a',
        'canon',
        'fujifilm',
      ],
      icon: Icons.camera_alt_rounded,
    ),
    (
      keywords: ['laptop', 'macbook', 'notebook', 'komputer', 'pc'],
      icon: Icons.laptop_mac_rounded,
    ),
    (
      keywords: ['proyektor', 'projector', 'infocus'],
      icon: Icons.videocam_rounded,
    ),
    (
      keywords: [
        'game',
        'konsol',
        'playstation',
        'ps4',
        'ps5',
        'nintendo',
        'xbox',
      ],
      icon: Icons.sports_esports_rounded,
    ),
    (
      keywords: ['tablet', 'ipad', 'tab'],
      icon: Icons.tablet_mac_rounded,
    ),
    (
      keywords: ['audio', 'speaker', 'sound', 'headphone', 'headset', 'mic'],
      icon: Icons.headphones_rounded,
    ),
    (keywords: ['drone', 'dji'], icon: Icons.flight_takeoff_rounded),
    (
      keywords: ['motor', 'sepeda', 'vehicle', 'mobil'],
      icon: Icons.two_wheeler_rounded,
    ),
    (
      keywords: [
        'phone',
        'iphone',
        'samsung',
        'xiaomi',
        'oppo',
        'vivo',
        'hp',
        'gadget',
        'smartphone',
      ],
      icon: Icons.phone_iphone_rounded,
    ),
    (
      keywords: ['alat', 'gear', 'aksesoris'],
      icon: Icons.inventory_2_outlined,
    ),
  ];

  /// Maps asset category, model name, and asset code to a display icon.
  static IconData getItemCategoryIcon({
    Map<String, dynamic>? model,
    Map<String, dynamic>? asset,
    Map<String, dynamic>? primaryItem,
  }) {
    final rawCat = model?['category'];
    final catName =
        (rawCat is Map ? rawCat['name'] : rawCat)?.toString().toLowerCase() ??
        '';
    final modelName = (model?['name'] ?? primaryItem?['name'] ?? '')
        .toString()
        .toLowerCase();
    final assetCode = (asset?['asset_code'] ?? '').toString().toLowerCase();

    final combined = '$catName $modelName $assetCode';
    for (final rule in _categoryIconRules) {
      if (rule.keywords.any(combined.contains)) {
        return rule.icon;
      }
    }
    return Icons.inventory_2_outlined;
  }

  static void _invalidateQueueProviders(WidgetRef ref) {
    ref.invalidate(bookingsListProvider);
    ref.invalidate(dashboardQueueBookingsProvider);
    ref.invalidate(dashboardKpiProvider);
  }

  static String _extractReadableError(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        final errors = data['errors'];
        if (errors is Map && errors.isNotEmpty) {
          final firstVal = errors.values.first;
          if (firstVal is List && firstVal.isNotEmpty) {
            return firstVal.first.toString();
          }
          return firstVal.toString();
        }
        final msg = data['message']?.toString();
        if (msg != null && msg.trim().isNotEmpty) {
          return msg;
        }
      }
    }
    return error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
  }

  /// Opens the full transaction detail bottom sheet with payment callback.
  static void openTransactionDetail(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PosTransactionDetailSheet(
        booking: booking,
        onPaymentRequested: (activeBooking) => openPosPaymentModal(
          context,
          ref,
          activeBooking,
          onRefresh: onRefresh,
        ),
      ),
    );
  }

  /// Opens the POS settlement / penalty payment sheet for a booking.
  static void openPosPaymentModal(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) {
    final returnInspection =
        booking['return_inspection'] as Map? ??
        booking['returnInspection'] as Map? ??
        {};
    final totalPenaltyDue = CurrencyFormatter.parse(
      returnInspection['total_penalty'] ??
          returnInspection['late_fee'] ??
          returnInspection['penalty_amount'] ??
          booking['total_penalty'] ??
          booking['penalty_amount'] ??
          booking['late_fee'] ??
          0,
    );
    final payments = (booking['payments'] as List?) ?? [];
    double penaltyPaid = 0.0;
    for (final p in payments) {
      if (p['status']?.toString().toLowerCase() == 'void') continue;
      if (p['type']?.toString().toLowerCase() == 'penalty') {
        penaltyPaid += CurrencyFormatter.parse(p['amount']);
      }
    }
    final remainingPenalty = (totalPenaltyDue - penaltyPaid).clamp(
      0.0,
      double.infinity,
    );

    final totalBill = CurrencyFormatter.parse(booking['total_bill']);
    double rentalPaid = 0.0;
    for (final p in payments) {
      if (p['status']?.toString().toLowerCase() == 'void') continue;
      final pt = p['type']?.toString().toLowerCase();
      if (pt == 'settlement' ||
          pt == 'dp' ||
          pt == 'extension' ||
          pt == 'rental' ||
          pt == 'exchange') {
        rentalPaid += CurrencyFormatter.parse(p['amount']);
      }
    }
    final remainingRental = (totalBill - rentalPaid).clamp(
      0.0,
      double.infinity,
    );

    final isPenaltyTarget = remainingRental <= 0 && remainingPenalty > 0;
    final paymentContext = isPenaltyTarget
        ? PaymentContext.penalty(booking: booking, penaltyDue: remainingPenalty)
        : PaymentContext.settlement(
            booking: booking,
            remainingDue: remainingRental > 0
                ? remainingRental
                : (remainingPenalty > 0 ? remainingPenalty : totalBill),
          );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PaymentPage(
        paymentContext: paymentContext,
        isModal: true,
        onPaymentSuccess: () {
          _invalidateQueueProviders(ref);
          onRefresh?.call();
        },
      ),
    );
  }

  /// Fetches and previews/prints the thermal receipt for a booking.
  static Future<void> printBookingReceipt(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking,
  ) async {
    try {
      final payments = (booking['payments'] as List?) ?? [];
      final latestTx = payments.isNotEmpty ? payments.last : null;
      final receiptId =
          latestTx?['receipt_number'] ?? latestTx?['id'] ?? booking['id'];

      final repo = ref.read(cashierRepositoryProvider);
      final receiptData = await repo.fetchReceipt(receiptId);

      if (!context.mounted) return;
      final bizState = ref.read(businessProvider);
      final printerSettings = ref.read(printerProvider).settings;
      final document = ReceiptDocumentData.fromTransaction(
        business: bizState,
        booking: booking,
        receiptData: receiptData,
        settings: printerSettings,
        title: 'STRUK TRANSAKSI SEWA',
        isReprint: true,
      );

      showDialog(
        context: context,
        builder: (ctx) => ThermalReceiptPreviewDialog.fromDocument(
          title: 'Struk Transaksi Sewa',
          document: document,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memuat struk: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  /// Launches the unit exchange wizard for swapping physical units.
  static Future<void> openExchangeWizard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) async {
    final res = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ExchangeWizardScreen(booking: booking)),
    );
    if (res != null) {
      _invalidateQueueProviders(ref);
      onRefresh?.call();
    }
  }

  /// Opens the Return Wizard, fetching booking detail first if items are missing.
  static Future<void> openReturnWizard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) async {
    final items = booking['items'];
    if (items is List && items.isNotEmpty) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ReturnWizardScreen(booking: booking)),
      );
      _invalidateQueueProviders(ref);
      onRefresh?.call();
      return;
    }

    final rawId = booking['booking_id'] ?? booking['id'];
    final bookingId = rawId is num
        ? rawId.toInt()
        : int.tryParse(rawId?.toString() ?? '') ?? 0;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: AppColors.obsidian),
      ),
    );

    try {
      final fullBooking = await ref
          .read(bookingRepositoryProvider)
          .fetchBookingDetail(bookingId);
      if (context.mounted) {
        Navigator.pop(context);
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ReturnWizardScreen(booking: fullBooking),
          ),
        );
        _invalidateQueueProviders(ref);
        onRefresh?.call();
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memuat detail sewa: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  /// Opens the unit handover / check-in sheet for awaiting-handover bookings.
  static void handleHandoverUnit(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) {
    final navigator = Navigator.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _CheckInHandoverSheet(
        booking: booking,
        onCompleted: () {
          _invalidateQueueProviders(ref);
          ref.invalidate(readyAssetsProvider);
          onRefresh?.call();
        },
        onProceedToHandoverPayment: ({
          required double remainingAmount,
          int? assetUnitId,
          String? collateralTypeId,
          String? collateralTypeName,
          String? collateralType,
          required String collateralStorageSlot,
          double? collateralDepositAmount,
          bool startNow = false,
          bool keepOriginalEndAt = false,
          double? adjustedContractTotal,
        }) {
          final paymentContext = PaymentContext.settlement(
            booking: booking,
            remainingDue: remainingAmount,
            isHandoverSettlement: true,
            assetUnitId: assetUnitId,
            collateralTypeId:
                collateralTypeId ?? booking['collateral_type_id']?.toString(),
            collateralTypeName:
                collateralTypeName ?? booking['collateral_type_name']?.toString(),
            collateralType:
                collateralType ?? booking['collateral_type']?.toString(),
            collateralStorageSlot: collateralStorageSlot,
            collateralDepositAmount: collateralDepositAmount,
            startNow: startNow,
            keepOriginalEndAt: keepOriginalEndAt,
            contractTotalOverride: adjustedContractTotal,
          );
          navigator.push(
            MaterialPageRoute(
              builder: (_) => PaymentPage(
                paymentContext: paymentContext,
                onPaymentSuccess: () {
                  _invalidateQueueProviders(ref);
                  ref.invalidate(readyAssetsProvider);
                  onRefresh?.call();
                },
              ),
            ),
          );
        },
      ),
    );
  }

  /// Opens the overflow actions bottom sheet (`[ ⋮ ]`) for a rental queue card.
  static void showOverflowActionsSheet(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) {
    final status = (booking['status'] ?? '').toString().toLowerCase();
    final isReturned = status == 'returned' || status == 'completed';
    final isNoShow = status == 'no_show' || status == 'cancelled' || status == 'expired';
    final isAwaitingHandover = status == 'booked' ||
        status == 'reserved' ||
        status == 'confirmed' ||
        status == 'waiting_handover' ||
        status == 'late_pickup';
    final isActive = !isAwaitingHandover && !isReturned && !isNoShow;
    final bookingCode = booking['booking_code']?.toString() ?? 'Sewa';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final actionTiles = <Widget>[
          if (isAwaitingHandover) ...[
            _buildOverflowActionTile(
              key: const Key('overflow_reschedule_tile'),
              icon: Icons.edit_calendar_outlined,
              title: 'Ubah Jadwal',
              subtitle: 'Majukan atau geser tanggal & jam ambil',
              onTap: () {
                Navigator.pop(ctx);
                openRescheduleFlow(
                  context,
                  ref,
                  booking,
                  onRefresh: onRefresh,
                );
              },
            ),
            _buildOverflowActionTile(
              icon: Icons.schedule_outlined,
              title: 'Perpanjang Batas Ambil (+30 mnt)',
              subtitle: 'Tambah toleransi sebelum No-Show',
              onTap: () async {
                Navigator.pop(ctx);
                await extendPickupGrace(
                  context,
                  ref,
                  booking,
                  onRefresh: onRefresh,
                );
              },
            ),
            _buildOverflowActionTile(
              key: const Key('overflow_mark_noshow_tile'),
              icon: Icons.person_off_outlined,
              title: 'Tandai No-Show',
              subtitle: 'Batalkan & lepas slot unit',
              isDanger: true,
              onTap: () {
                Navigator.pop(ctx);
                confirmMarkNoShow(
                  context,
                  ref,
                  booking,
                  onRefresh: onRefresh,
                );
              },
            ),
            _buildOverflowActionTile(
              key: const Key('overflow_cancel_booking_tile'),
              icon: Icons.cancel_outlined,
              title: 'Batalkan Booking',
              subtitle: 'Batalkan pesanan & kembalikan slot',
              isDanger: true,
              onTap: () {
                Navigator.pop(ctx);
                _confirmCancelBooking(
                  context,
                  ref,
                  booking,
                  onRefresh: onRefresh,
                );
              },
            ),
          ] else if (isActive) ...[
            _buildOverflowActionTile(
              icon: Icons.more_time_outlined,
              title: 'Tambah Jam / Perpanjang',
              subtitle: 'Sesuaikan durasi sewa berjalan',
              onTap: () {
                Navigator.pop(ctx);
                showDurationAdjustmentDialog(
                  context,
                  ref,
                  booking,
                  onRefresh: onRefresh,
                );
              },
            ),
            _buildOverflowActionTile(
              icon: Icons.swap_horiz_rounded,
              title: 'Ganti Unit Fisik',
              subtitle: 'Tukar unit jika ada kendala perangkat',
              onTap: () {
                Navigator.pop(ctx);
                openExchangeWizard(
                  context,
                  ref,
                  booking,
                  onRefresh: onRefresh,
                );
              },
            ),
            _buildOverflowActionTile(
              icon: Icons.print_outlined,
              title: 'Cetak Ulang Struk',
              subtitle: 'Cetak struk transaksi ke printer',
              onTap: () {
                Navigator.pop(ctx);
                printBookingReceipt(context, ref, booking);
              },
            ),
          ] else ...[
            _buildOverflowActionTile(
              icon: Icons.print_outlined,
              title: 'Cetak Ulang Struk',
              subtitle: 'Cetak struk transaksi ke printer',
              onTap: () {
                Navigator.pop(ctx);
                printBookingReceipt(context, ref, booking);
              },
            ),
          ],
        ];

        final dividedChildren = <Widget>[];
        for (var i = 0; i < actionTiles.length; i++) {
          if (i > 0) {
            dividedChildren.add(
              const Divider(
                height: 1,
                indent: 56,
                endIndent: 20,
                color: Color(0xFFF1F5F9),
              ),
            );
          }
          dividedChildren.add(actionTiles[i]);
        }

        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 10, bottom: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 16, 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Aksi Transaksi',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                  letterSpacing: -0.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                bookingCode,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF64748B),
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => Navigator.pop(ctx),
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
                  const SizedBox(height: 4),
                  ...dividedChildren,
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static Widget _buildOverflowActionTile({
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isDanger = false,
  }) {
    final color = isDanger ? const Color(0xFFDC2626) : const Color(0xFF0F172A);
    return ListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      minLeadingWidth: 28,
      leading: Icon(icon, size: 22, color: color),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14.5,
          color: color,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12.5,
          color: Color(0xFF64748B),
        ),
      ),
      onTap: onTap,
    );
  }

  /// Opens date & time pickers in `#111111` monochrome theme and confirms a booking reschedule.
  static Future<void> openRescheduleFlow(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) async {
    final bookingId = (booking['id'] as num?)?.toInt();
    if (bookingId == null) return;

    final now = DateTime.now();
    final currentStart =
        DateTime.tryParse(booking['start_at']?.toString() ?? '')?.toLocal() ??
        now;
    final currentEnd =
        DateTime.tryParse(booking['end_at']?.toString() ?? '')?.toLocal();
    final durationHours =
        ((booking['duration_hours'] as num?)?.toInt() ??
                (currentEnd != null
                    ? currentEnd.difference(currentStart).inHours
                    : 24))
            .clamp(1, 24 * 365);

    final firstDate = DateTime(now.year - 1);
    final lastDate = DateTime(now.year + 2);
    final initialDate = currentStart.isBefore(firstDate)
        ? firstDate
        : (currentStart.isAfter(lastDate) ? lastDate : currentStart);

    ThemeData buildMonochromeTheme(BuildContext pickerCtx) {
      return Theme.of(pickerCtx).copyWith(
        colorScheme: const ColorScheme.light(
          primary: Color(0xFF111111),
          onPrimary: Colors.white,
          surface: Colors.white,
          onSurface: Color(0xFF111111),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF111111),
          ),
        ),
      );
    }

    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: 'Pilih Tanggal Mulai Baru',
      builder: (ctx, child) =>
          Theme(data: buildMonochromeTheme(ctx), child: child!),
    );
    if (pickedDate == null || !context.mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(currentStart),
      helpText: 'Pilih Jam Mulai Baru',
      builder: (ctx, child) =>
          Theme(data: buildMonochromeTheme(ctx), child: child!),
    );
    if (pickedTime == null || !context.mounted) return;

    final newStartAt = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    final newEndAt = newStartAt.add(Duration(hours: durationHours));
    final previewLine =
        'Jadwal Baru: ${DateFormatter.formatFull(newStartAt)} • Selesai: ${DateFormatter.formatFull(newEndAt)}';

    final messenger = ScaffoldMessenger.of(context);
    var isSaving = false;
    String? errorMessage;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.edit_calendar_rounded,
                color: Color(0xFF111111),
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Konfirmasi Ubah Jadwal',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: Color(0xFF111111),
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                key: const Key('reschedule_preview_box'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  previewLine,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111111),
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Jadwal sebelumnya: ${DateFormatter.formatFull(currentStart)} ($durationHours jam)',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
              if (errorMessage != null) ...[
                const SizedBox(height: 10),
                Container(
                  key: const Key('reschedule_error_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    errorMessage!,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.danger,
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(dCtx),
              child: const Text(
                'Batal',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            ElevatedButton(
              key: const Key('confirm_reschedule_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF111111),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: isSaving
                  ? null
                  : () async {
                      setDialogState(() {
                        isSaving = true;
                        errorMessage = null;
                      });
                      try {
                        await ref
                            .read(bookingRepositoryProvider)
                            .rescheduleBooking(
                              bookingId,
                              newStartAt: newStartAt,
                              keepOriginalEndAt: false,
                            );
                        if (!dCtx.mounted) return;
                        Navigator.pop(dCtx);
                        _invalidateQueueProviders(ref);
                        ref.invalidate(readyAssetsProvider);
                        onRefresh?.call();
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Jadwal booking berhasil diperbarui.'),
                            backgroundColor: AppColors.success,
                          ),
                        );
                      } catch (e) {
                        if (!dCtx.mounted) return;
                        setDialogState(() {
                          isSaving = false;
                          errorMessage = _extractReadableError(e);
                        });
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Simpan Jadwal'),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> extendPickupGrace(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    int additionalMinutes = 30,
    VoidCallback? onRefresh,
  }) async {
    final bookingId = (booking['id'] as num?)?.toInt();
    if (bookingId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(bookingRepositoryProvider)
          .extendGracePeriod(bookingId, additionalMinutes: additionalMinutes);
      _invalidateQueueProviders(ref);
      ref.invalidate(bookingDetailProvider(bookingId));
      onRefresh?.call();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Batas ambil diperpanjang +$additionalMinutes menit.'),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal memperpanjang batas ambil: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  static void confirmMarkNoShow(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) {
    final bookingId = (booking['id'] as num?)?.toInt();
    if (bookingId == null) return;
    final bookingCode = booking['booking_code']?.toString() ?? '#$bookingId';
    final paidAmount = CurrencyFormatter.parse(booking['paid_amount']);
    final reasonController = TextEditingController();
    var dpDisposition = 'forfeited';

    showDialog(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => Dialog(
          backgroundColor: const Color(0xFFFFFFFF),
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.person_off_outlined,
                      color: Color(0xFFDC2626),
                      size: 22,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tandai No-Show',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Booking $bookingCode akan ditandai No-Show dan slot unit akan dilepas kembali ke inventaris.',
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: Color(0xFF475569),
                  ),
                ),
                if (paidAmount > 0) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Perlakuan DP (${CurrencyFormatter.format(paidAmount)}):',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () =>
                                setDialogState(() => dpDisposition = 'forfeited'),
                            child: Container(
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: dpDisposition == 'forfeited'
                                    ? const Color(0xFF0F172A)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'Hanguskan DP',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: dpDisposition == 'forfeited'
                                      ? const Color(0xFFFFFFFF)
                                      : const Color(0xFF475569),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: GestureDetector(
                            onTap: () =>
                                setDialogState(() => dpDisposition = 'refunded'),
                            child: Container(
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: dpDisposition == 'refunded'
                                    ? const Color(0xFF0F172A)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'Refund DP',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: dpDisposition == 'refunded'
                                      ? const Color(0xFFFFFFFF)
                                      : const Color(0xFF475569),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: reasonController,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                  ),
                  decoration: InputDecoration(
                    hintText: 'Catatan alasan (opsional)',
                    hintStyle: const TextStyle(
                      fontSize: 13.5,
                      color: Color(0xFF94A3B8),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Color(0xFF0F172A),
                        width: 1.2,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: const Color(0xFFFFFFFF),
                            foregroundColor: const Color(0xFF475569),
                            side: const BorderSide(color: Color(0xFFE2E8F0)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () => Navigator.pop(dCtx),
                          child: const Text(
                            'Batal',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: const Color(0xFFFFFFFF),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () async {
                            final reason = reasonController.text.trim();
                            Navigator.pop(dCtx);
                            final messenger = ScaffoldMessenger.of(context);
                            try {
                              final repo = ref.read(bookingRepositoryProvider);
                              if (dpDisposition == 'refunded') {
                                await repo.markNoShowWithDisposition(
                                  bookingId,
                                  reason: reason,
                                  dpDisposition: dpDisposition,
                                );
                              } else {
                                await repo.markNoShow(
                                  bookingId,
                                  reason: reason,
                                );
                              }
                              _invalidateQueueProviders(ref);
                              ref.invalidate(bookingDetailProvider(bookingId));
                              ref.invalidate(readyAssetsProvider);
                              onRefresh?.call();
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Booking $bookingCode ditandai No-Show.',
                                  ),
                                  backgroundColor: const Color(0xFF0F172A),
                                ),
                              );
                            } catch (e) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text('Gagal menandai No-Show: $e'),
                                  backgroundColor: const Color(0xFFDC2626),
                                ),
                              );
                            }
                          },
                          child: const Text(
                            'Konfirmasi No-Show',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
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
      ),
    );
  }

  static void _confirmCancelBooking(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    VoidCallback? onRefresh,
  }) {
    final bookingId = (booking['id'] as num?)?.toInt();
    if (bookingId == null) return;
    final bookingCode = booking['booking_code']?.toString() ?? '#$bookingId';
    final reasonController = TextEditingController();

    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Row(
          children: [
            Icon(Icons.cancel_outlined, color: AppColors.danger, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Batalkan Booking',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Booking $bookingCode akan dibatalkan dan slot unit akan dilepas kembali ke inventaris.',
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: InputDecoration(
                hintText: 'Catatan alasan pembatalan (opsional)',
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text(
              'Tutup',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () async {
              final reason = reasonController.text.trim();
              Navigator.pop(dCtx);
              final messenger = ScaffoldMessenger.of(context);
              try {
                await ref
                    .read(bookingRepositoryProvider)
                    .cancelBooking(bookingId, reason: reason);
                _invalidateQueueProviders(ref);
                onRefresh?.call();
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Booking $bookingCode berhasil dibatalkan.'),
                    backgroundColor: AppColors.obsidian,
                  ),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Gagal membatalkan booking: $e'),
                    backgroundColor: AppColors.danger,
                  ),
                );
              }
            },
            child: const Text('Konfirmasi Batal'),
          ),
        ],
      ),
    );
  }

  /// Opens the duration adjustment modal (`+ Tambah Jam` / `- Kurangi Jam`).
  static void showDurationAdjustmentDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> item, {
    VoidCallback? onRefresh,
  }) {
    final bookingId = (item['id'] as num).toInt();
    final bookingCode = item['booking_code']?.toString() ?? '#$bookingId';
    final customer = (item['customer'] as Map?) ?? {};
    final customerName = customer['name']?.toString() ?? 'Pelanggan';

    Map<String, dynamic>? resolvedModel;
    final rawItems = item['items'] as List?;
    if (rawItems != null && rawItems.isNotEmpty) {
      final first = rawItems.first;
      if (first is Map) {
        final asset = first['asset'] as Map?;
        if (asset != null && asset['model'] is Map) {
          resolvedModel = Map<String, dynamic>.from(asset['model']);
        }
      }
    }
    if (resolvedModel == null) {
      final primaryAsset =
          (item['primary_asset'] as Map?) ??
          (item['active_asset'] as Map?) ??
          (item['device'] as Map?) ??
          {};
      if (primaryAsset['model'] is Map) {
        resolvedModel = Map<String, dynamic>.from(primaryAsset['model']);
      } else if (primaryAsset['asset_model'] is Map) {
        resolvedModel = Map<String, dynamic>.from(primaryAsset['asset_model']);
      }
    }

    final deviceModel = resolvedModel?['name']?.toString() ?? 'Unit Sewa';
    final currentEndAt = DateTime.tryParse(item['end_at']?.toString() ?? '')
        ?.toLocal();

    final targets = <_AdjustmentTarget>[];
    if (rawItems != null && rawItems.isNotEmpty) {
      Map? primaryItem;
      for (final it in rawItems) {
        if (it is Map && it['item_type'] == 'primary') {
          primaryItem = it;
          break;
        }
      }
      primaryItem ??= rawItems.first is Map ? (rawItems.first as Map) : null;
      if (primaryItem != null) {
        final pAsset = primaryItem['asset'] as Map? ?? {};
        final pModel = pAsset['model'] as Map? ?? resolvedModel;
        final pName = pModel?['name']?.toString() ?? deviceModel;
        final pDur =
            int.tryParse(primaryItem['duration_value']?.toString() ?? '') ??
            int.tryParse(item['duration_hours']?.toString() ?? '24') ??
            24;
        final pPrice = (primaryItem['unit_price'] != null)
            ? CurrencyFormatter.parse(primaryItem['unit_price'])
            : CurrencyFormatter.parse(
                item['primary_subtotal'] ?? item['total_bill'] ?? 0,
              );

        targets.add(
          _AdjustmentTarget(
            itemId: primaryItem['id'] as int?,
            label: 'Utama: $pName',
            shortName: pName,
            isPrimary: true,
            currentDurationHours: pDur,
            currentPrice: pPrice,
            model: pModel != null ? Map<String, dynamic>.from(pModel) : null,
          ),
        );
      }

      for (final it in rawItems) {
        if (it is Map && it['item_type'] == 'addon') {
          final aAsset = it['asset'] as Map? ?? {};
          final aModel = aAsset['model'] as Map?;
          final aName = aModel?['name']?.toString() ?? 'Aksesoris';
          final aDur =
              int.tryParse(it['duration_value']?.toString() ?? '') ??
              int.tryParse(item['duration_hours']?.toString() ?? '24') ??
              24;
          final aPrice = CurrencyFormatter.parse(it['unit_price'] ?? 0);

          targets.add(
            _AdjustmentTarget(
              itemId: it['id'] as int?,
              label: 'Add-on: $aName',
              shortName: aName,
              isPrimary: false,
              currentDurationHours: aDur,
              currentPrice: aPrice,
              model: aModel != null ? Map<String, dynamic>.from(aModel) : null,
            ),
          );
        }
      }
    }

    if (targets.isEmpty) {
      final pDur =
          int.tryParse(item['duration_hours']?.toString() ?? '24') ?? 24;
      final pPrice = CurrencyFormatter.parse(
        item['primary_subtotal'] ?? item['total_bill'] ?? 0,
      );
      targets.add(
        _AdjustmentTarget(
          itemId: null,
          label: 'Utama: $deviceModel',
          shortName: deviceModel,
          isPrimary: true,
          currentDurationHours: pDur,
          currentPrice: pPrice,
          model: resolvedModel,
        ),
      );
    }

    int selectedTargetIndex = 0;
    String direction = 'increase';
    int? selectedHours;
    int multiplier = 1;
    bool showMultiplierClampWarning = false;
    final pinController = TextEditingController();
    final reasonController = TextEditingController();
    final voucherController = TextEditingController();
    bool isSubmitting = false;
    bool isValidatingVoucher = false;
    String? appliedVoucherCode;
    int? appliedVoucherId;
    double appliedVoucherDiscount = 0.0;
    String? voucherFeedbackMessage;
    bool isVoucherFeedbackError = false;

    final rawBranchId =
        item['affiliate_id'] ?? item['branch_id'] ?? (item['affiliate'] as Map?)?['id'];
    final rawCustomerId =
        (item['customer_id'] as num?)?.toInt() ??
        ((item['customer'] as Map?)?['id'] as num?)?.toInt();

    final payments = (item['payments'] as List?) ?? [];
    double alreadyPaidNet = 0.0;
    for (final p in payments) {
      if (p is Map) {
        if (p['status']?.toString().toLowerCase() == 'void') continue;
        final dir = p['direction']?.toString().toLowerCase();
        final type = p['type']?.toString().toLowerCase();
        final amt = CurrencyFormatter.parse(p['amount'] ?? 0);
        if (dir == 'inflow' ||
            type == 'settlement' ||
            type == 'dp' ||
            type == 'rental' ||
            type == 'extension') {
          alreadyPaidNet += amt;
        } else if (dir == 'outflow' || type == 'refund') {
          alreadyPaidNet -= amt;
        }
      }
    }
    if (alreadyPaidNet <= 0 && item['paid_amount'] != null) {
      alreadyPaidNet = CurrencyFormatter.parse(item['paid_amount']);
    }

    final originalTotalBill = CurrencyFormatter.parse(
      item['total_bill'] ?? item['total_amount'] ?? 0,
    );

    bool isOptionValidForReduction(
      _DurationOption opt,
      _AdjustmentTarget target,
      DateTime now,
    ) {
      if (target.currentDurationHours - opt.hours < 1) {
        return false;
      }
      if (target.isPrimary && currentEndAt != null) {
        final candidateEndAt = currentEndAt.subtract(
          Duration(hours: opt.hours),
        );
        if (!candidateEndAt.isAfter(now)) {
          return false;
        }
      }
      return true;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final now = DateTime.now();
            final activeTarget = targets[selectedTargetIndex];
            final isIncrease = direction == 'increase';

            final allDurationOptions = _getDurationOptionsForTarget(
              activeTarget.model,
              fallbackCurrentPrice: activeTarget.currentPrice,
              fallbackCurrentHours: activeTarget.currentDurationHours,
            );

            final validReductionOptions = allDurationOptions
                .where(
                  (opt) => isOptionValidForReduction(opt, activeTarget, now),
                )
                .toList();

            final hasValidReductionOptions =
                isIncrease || validReductionOptions.isNotEmpty;

            if (isIncrease) {
              if (selectedHours == null ||
                  !allDurationOptions.any((o) => o.hours == selectedHours)) {
                final explicitTiers = allDurationOptions
                    .where((o) => !o.isQuickHour)
                    .toList();
                selectedHours = explicitTiers.isNotEmpty
                    ? explicitTiers.first.hours
                    : (allDurationOptions.isNotEmpty
                          ? allDurationOptions.first.hours
                          : 6);
              }
            } else {
              if (validReductionOptions.isNotEmpty) {
                final currentIsValid =
                    selectedHours != null &&
                    validReductionOptions.any((o) => o.hours == selectedHours);
                if (!currentIsValid) {
                  // Automatically select the largest valid reduction option
                  selectedHours = validReductionOptions.last.hours;
                }
              }
            }

            final selectedOption = allDurationOptions.firstWhere(
              (o) => o.hours == selectedHours,
              orElse: () => allDurationOptions.isNotEmpty
                  ? allDurationOptions.first
                  : const _DurationOption(
                      hours: 6,
                      price: 90000,
                      label: '6 Jam',
                    ),
            );

            final maxAllowedMultiplier = _computeMaxDurationMultiplier(
              isIncrease: isIncrease,
              optionHours: selectedOption.hours,
              currentDurationHours: activeTarget.currentDurationHours,
              isPrimary: activeTarget.isPrimary,
              currentEndAt: currentEndAt,
            );
            if (multiplier > maxAllowedMultiplier) {
              multiplier = maxAllowedMultiplier;
            }
            final totalDeltaHours = selectedOption.hours * multiplier;
            final totalAdjustmentAmount = selectedOption.price * multiplier;
            final extensionSubtotal = totalAdjustmentAmount;
            final hasAppliedVoucher =
                isIncrease &&
                appliedVoucherCode != null &&
                appliedVoucherCode!.isNotEmpty;
            final effectiveVoucherDiscount = hasAppliedVoucher
                ? appliedVoucherDiscount.clamp(0.0, extensionSubtotal)
                : 0.0;
            final netExtensionAmount =
                (extensionSubtotal - effectiveVoucherDiscount).clamp(
                  0.0,
                  double.infinity,
                );
            final fee = isIncrease ? netExtensionAmount : totalAdjustmentAmount;
            final deltaFee = isIncrease
                ? netExtensionAmount
                : -totalAdjustmentAmount;

            Future<void> validateExtensionVoucherForSubtotal(
              double targetSubtotal, {
              String? codeOverride,
            }) async {
              final codeToValidate =
                  (codeOverride ?? appliedVoucherCode ?? voucherController.text)
                      .trim()
                      .toUpperCase();
              if (codeToValidate.isEmpty || targetSubtotal <= 0) {
                setModalState(() {
                  appliedVoucherCode = null;
                  appliedVoucherId = null;
                  appliedVoucherDiscount = 0.0;
                  voucherFeedbackMessage = null;
                  isVoucherFeedbackError = false;
                });
                return;
              }

              setModalState(() {
                isValidatingVoucher = true;
                voucherFeedbackMessage = null;
                isVoucherFeedbackError = false;
              });

              try {
                final voucherRepo = ref.read(voucherRepositoryProvider);
                final result = await voucherRepo.validateVoucher(
                  codeToValidate,
                  targetSubtotal,
                  branchId: rawBranchId,
                  customerId: rawCustomerId,
                );
                if (!ctx.mounted) return;
                final calcDiscount = CurrencyFormatter.parse(
                  result['calculated_discount'] ??
                      result['discount_amount'] ??
                      0,
                );
                final clamped = calcDiscount.clamp(0.0, targetSubtotal);
                final resolvedCode =
                    (result['code']?.toString() ?? codeToValidate)
                        .trim()
                        .toUpperCase();
                setModalState(() {
                  appliedVoucherCode = resolvedCode;
                  appliedVoucherId = (result['voucher_id'] as num?)?.toInt();
                  appliedVoucherDiscount = clamped;
                  voucherController.text = resolvedCode;
                  voucherFeedbackMessage =
                      'Voucher $resolvedCode diterapkan (-${CurrencyFormatter.format(clamped)})';
                  isVoucherFeedbackError = false;
                  isValidatingVoucher = false;
                });
              } catch (e) {
                if (!ctx.mounted) return;
                final readableError = ApiClient.extractErrorMessage(
                  e,
                  fallback: e.toString().replaceAll('Exception: ', ''),
                );
                setModalState(() {
                  appliedVoucherCode = null;
                  appliedVoucherId = null;
                  appliedVoucherDiscount = 0.0;
                  voucherFeedbackMessage = readableError;
                  isVoucherFeedbackError = true;
                  isValidatingVoucher = false;
                });
              }
            }

            DateTime? newEndAt;
            bool isEndAtInPast = false;
            if (activeTarget.isPrimary && currentEndAt != null) {
              if (isIncrease) {
                newEndAt = currentEndAt.add(Duration(hours: totalDeltaHours));
              } else {
                newEndAt = currentEndAt.subtract(
                  Duration(hours: totalDeltaHours),
                );
                isEndAtInPast = !newEndAt.isAfter(now);
              }
            } else if (currentEndAt != null) {
              newEndAt = currentEndAt;
            }

            final isBelowMinimumDuration =
                !isIncrease &&
                (activeTarget.currentDurationHours - totalDeltaHours < 1);

            final isValidAdjustment =
                isIncrease ||
                (validReductionOptions.isNotEmpty &&
                    !isEndAtInPast &&
                    !isBelowMinimumDuration);

            final estimatedNewTotal = (originalTotalBill + deltaFee).clamp(
              0.0,
              double.infinity,
            );
            final refundDue =
                (!isIncrease &&
                    isValidAdjustment &&
                    alreadyPaidNet > estimatedNewTotal)
                ? (alreadyPaidNet - estimatedNewTotal)
                : 0.0;

            final canSubmitReduction =
                !isIncrease &&
                isValidAdjustment &&
                (refundDue == 0 || pinController.text.trim().length >= 4);

            final mediaSize = MediaQuery.sizeOf(ctx);
            final topSafePadding = MediaQuery.paddingOf(ctx).top;
            final bottomKeyboardInset = MediaQuery.viewInsetsOf(ctx).bottom;

            return ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: mediaSize.height * 0.90,
              ),
              child: Padding(
                padding: EdgeInsets.only(
                  top: topSafePadding > 0 ? topSafePadding + 6 : 10,
                  bottom: bottomKeyboardInset,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Pinned Top Drag Handle & Header
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 36,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFCBD5E1),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Atur Durasi Sewa',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFF0F172A),
                                        letterSpacing: -0.3,
                                      ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Text(
                                  bookingCode,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11,
                                    color: Color(0xFF0F172A),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pelanggan: $customerName',
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFF1F5F9),
                    ),

                    // 2. Scrollable Middle Form Area
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (targets.length > 1) ...[
                              const Text(
                                'Pilih Item yang Disesuaikan:',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: List.generate(targets.length, (idx) {
                                  final t = targets[idx];
                                  final isSel = selectedTargetIndex == idx;
                                  return ChoiceChip(
                                    label: Text(
                                      '${t.label} (${t.currentDurationHours}j)',
                                    ),
                                    selected: isSel,
                                    onSelected: (_) {
                                      setModalState(() {
                                        selectedTargetIndex = idx;
                                        multiplier = 1;
                                        showMultiplierClampWarning = false;
                                      });
                                      if (isIncrease &&
                                          appliedVoucherCode != null) {
                                        final nextTarget = targets[idx];
                                        final nextOpts =
                                            _getDurationOptionsForTarget(
                                              nextTarget.model,
                                              fallbackCurrentPrice:
                                                  nextTarget.currentPrice,
                                              fallbackCurrentHours: nextTarget
                                                  .currentDurationHours,
                                            );
                                        final nextOpt = nextOpts.firstWhere(
                                          (o) => o.hours == selectedHours,
                                          orElse: () => nextOpts.first,
                                        );
                                        validateExtensionVoucherForSubtotal(
                                          nextOpt.price,
                                          codeOverride: appliedVoucherCode,
                                        );
                                      }
                                    },
                                    selectedColor: const Color(0xFF0F172A),
                                    backgroundColor: const Color(0xFFFFFFFF),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: BorderSide(
                                        color: isSel
                                            ? const Color(0xFF0F172A)
                                            : const Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    labelStyle: TextStyle(
                                      color: isSel
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                      fontWeight: isSel
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      fontSize: 12,
                                    ),
                                  );
                                }),
                              ),
                              const SizedBox(height: 10),
                            ],

                            // Segmented Control: Perpanjang (+) & Kurangi (-)
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      key: const Key('duration_tab_extend'),
                                      onTap: () => setModalState(() {
                                        direction = 'increase';
                                        multiplier = 1;
                                        showMultiplierClampWarning = false;
                                      }),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isIncrease
                                              ? const Color(0xFF0F172A)
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          'Perpanjang (+)',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isIncrease
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            color: isIncrease
                                                ? Colors.white
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: InkWell(
                                      key: const Key('duration_tab_reduce'),
                                      onTap: () => setModalState(() {
                                        direction = 'decrease';
                                        multiplier = 1;
                                        showMultiplierClampWarning = false;
                                        final nextValid = allDurationOptions
                                            .where(
                                              (opt) =>
                                                  isOptionValidForReduction(
                                                    opt,
                                                    activeTarget,
                                                    DateTime.now(),
                                                  ),
                                            )
                                            .toList();
                                        if (nextValid.isNotEmpty &&
                                            !nextValid.any(
                                              (o) => o.hours == selectedHours,
                                            )) {
                                          selectedHours = nextValid.last.hours;
                                        }
                                      }),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: !isIncrease
                                              ? const Color(0xFF0F172A)
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          'Kurangi (-)',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: !isIncrease
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            color: !isIncrease
                                                ? Colors.white
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),

                            if (!hasValidReductionOptions) ...[
                              // Calm notice card when zero valid reduction options exist
                              Container(
                                key: const Key('no_valid_reduction_notice_card'),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                    width: 1,
                                  ),
                                ),
                                child: const Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.info_outline_rounded,
                                      size: 18,
                                      color: Color(0xFF64748B),
                                    ),
                                    SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Durasi sewa saat ini sudah mendekati batas minimal dan tidak dapat dikurangi lagi.',
                                        style: TextStyle(
                                          color: Color(0xFF0F172A),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Text(
                                isIncrease
                                    ? 'Pilihan Durasi Perpanjangan:'
                                    : 'Pilihan Durasi Pengurangan:',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: allDurationOptions.map((opt) {
                                  final isSel = selectedHours == opt.hours;
                                  final isDisabled =
                                      !isIncrease &&
                                      !isOptionValidForReduction(
                                        opt,
                                        activeTarget,
                                        now,
                                      );

                                  final priceFormatted =
                                      CurrencyFormatter.format(opt.price);
                                  final prefix = opt.isQuickHour
                                      ? (isIncrease ? '+' : '-')
                                      : '';
                                  final chipText = isIncrease
                                      ? '$prefix${opt.label} • $priceFormatted'
                                      : '$prefix${opt.label} • -$priceFormatted';

                                  return ChoiceChip(
                                    label: Text(chipText),
                                    selected: isSel && !isDisabled,
                                    onSelected: isDisabled
                                        ? null
                                        : (_) {
                                            setModalState(() {
                                              selectedHours = opt.hours;
                                              multiplier = 1;
                                              showMultiplierClampWarning =
                                                  false;
                                            });
                                            if (isIncrease &&
                                                appliedVoucherCode != null) {
                                              validateExtensionVoucherForSubtotal(
                                                opt.price,
                                                codeOverride:
                                                    appliedVoucherCode,
                                              );
                                            }
                                          },
                                    showCheckmark: true,
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    checkmarkColor: isSel && !isDisabled
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                    selectedColor: const Color(0xFF0F172A),
                                    backgroundColor: const Color(
                                      0xFFFFFFFF,
                                    ),
                                    disabledColor: const Color(0xFFF8FAFC),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 5,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        8,
                                      ),
                                      side: BorderSide(
                                        color: isSel && !isDisabled
                                            ? const Color(0xFF0F172A)
                                            : const Color(0xFFE2E8F0),
                                        width: isSel && !isDisabled
                                            ? 1.5
                                            : 1.0,
                                      ),
                                    ),
                                    labelStyle: TextStyle(
                                      color: isSel && !isDisabled
                                          ? Colors.white
                                          : (isDisabled
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF0F172A)),
                                      fontWeight: isSel && !isDisabled
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      fontSize: 11.5,
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 10),
                              _buildDurationMultiplierRow(
                                multiplier: multiplier,
                                maxAllowedMultiplier: maxAllowedMultiplier,
                                totalDeltaHours: totalDeltaHours,
                                isSubmitting: isSubmitting,
                                onDecrement: () {
                                  if (multiplier > 1) {
                                    final nextMult = multiplier - 1;
                                    setModalState(() {
                                      multiplier = nextMult;
                                      showMultiplierClampWarning = false;
                                    });
                                    if (isIncrease &&
                                        appliedVoucherCode != null) {
                                      validateExtensionVoucherForSubtotal(
                                        selectedOption.price * nextMult,
                                        codeOverride: appliedVoucherCode,
                                      );
                                    }
                                  }
                                },
                                onIncrement: () {
                                  if (multiplier < maxAllowedMultiplier) {
                                    final nextMult = multiplier + 1;
                                    setModalState(() {
                                      multiplier = nextMult;
                                      showMultiplierClampWarning = false;
                                    });
                                    if (isIncrease &&
                                        appliedVoucherCode != null) {
                                      validateExtensionVoucherForSubtotal(
                                        selectedOption.price * nextMult,
                                        codeOverride: appliedVoucherCode,
                                      );
                                    }
                                  } else if (!isIncrease) {
                                    setModalState(() {
                                      showMultiplierClampWarning = true;
                                    });
                                  }
                                },
                              ),
                              if (isIncrease) ...[
                                const SizedBox(height: 10),
                                Container(
                                  key: const Key('extension_voucher_bar'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                      width: 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.confirmation_number_outlined,
                                        size: 18,
                                        color: Color(0xFF64748B),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: TextField(
                                          key: const Key(
                                            'extension_voucher_input',
                                          ),
                                          controller: voucherController,
                                          enabled:
                                              !isSubmitting &&
                                              !isValidatingVoucher &&
                                              !hasAppliedVoucher,
                                          textCapitalization:
                                              TextCapitalization.characters,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF0F172A),
                                          ),
                                          decoration: const InputDecoration(
                                            hintText: 'Kode voucher (opsional)',
                                            hintStyle: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w400,
                                              color: Color(0xFF94A3B8),
                                            ),
                                            isDense: true,
                                            border: InputBorder.none,
                                            contentPadding:
                                                EdgeInsets.symmetric(
                                                  vertical: 6,
                                                ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (hasAppliedVoucher)
                                        InkWell(
                                          key: const Key(
                                            'extension_voucher_remove_button',
                                          ),
                                          onTap: isSubmitting
                                              ? null
                                              : () => setModalState(() {
                                                  appliedVoucherCode = null;
                                                  appliedVoucherId = null;
                                                  appliedVoucherDiscount = 0.0;
                                                  voucherFeedbackMessage = null;
                                                  isVoucherFeedbackError =
                                                      false;
                                                  voucherController.clear();
                                                }),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFFFFFF),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: const Color(0xFFE2E8F0),
                                              ),
                                            ),
                                            child: const Text(
                                              'Ganti / Hapus',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                          ),
                                        )
                                      else
                                        SizedBox(
                                          height: 32,
                                          child: ElevatedButton(
                                            key: const Key(
                                              'extension_voucher_apply_button',
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF0F172A,
                                              ),
                                              foregroundColor: Colors.white,
                                              elevation: 0,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                            ),
                                            onPressed:
                                                (isSubmitting ||
                                                    isValidatingVoucher)
                                                ? null
                                                : () =>
                                                      validateExtensionVoucherForSubtotal(
                                                        extensionSubtotal,
                                                        codeOverride:
                                                            voucherController
                                                                .text,
                                                      ),
                                            child: isValidatingVoucher
                                                ? const SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: Colors.white,
                                                        ),
                                                  )
                                                : const Text(
                                                    'Terapkan',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (voucherFeedbackMessage != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    voucherFeedbackMessage!,
                                    key: const Key(
                                      'extension_voucher_feedback',
                                    ),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: isVoucherFeedbackError
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF059669),
                                    ),
                                  ),
                                ],
                              ],
                              if (!isIncrease &&
                                  (showMultiplierClampWarning ||
                                      isEndAtInPast)) ...[
                                const SizedBox(height: 10),
                                Container(
                                  key: const Key(
                                    'reduction_past_current_time_warning',
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0xFFFECACA),
                                    ),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(
                                        Icons.warning_amber_rounded,
                                        size: 16,
                                        color: Color(0xFFDC2626),
                                      ),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Batas pengembalian baru tidak boleh lebih awal dari waktu sekarang.',
                                          style: TextStyle(
                                            color: Color(0xFFDC2626),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),

                              // 3. Before-vs-After Comparison Summary Card
                              Container(
                                key: const Key(
                                  'duration_comparison_summary_card',
                                ),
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
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (currentEndAt != null) ...[
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Expanded(
                                            child: Text(
                                              'Jadwal Kembali Saat Ini',
                                              style: TextStyle(
                                                color: Color(0xFF64748B),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            DateFormatter.formatFull(
                                              currentEndAt,
                                            ),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                              color: Color(0xFF475569),
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                    if (newEndAt != null) ...[
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Expanded(
                                            child: Text(
                                              'Jadwal Kembali Baru',
                                              style: TextStyle(
                                                color: Color(0xFF0F172A),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            DateFormatter.formatFull(newEndAt),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12,
                                              color: Color(0xFF0F172A),
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      const Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: Color(0xFFE2E8F0),
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'Tagihan Awal',
                                            style: TextStyle(
                                              color: Color(0xFF64748B),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          CurrencyFormatter.format(
                                            originalTotalBill,
                                          ),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12,
                                            color: Color(0xFF475569),
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            isIncrease
                                                ? 'Biaya Tambahan ($totalDeltaHours Jam)'
                                                : 'Potongan Biaya ($totalDeltaHours Jam)',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                              color: Color(0xFF64748B),
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          isIncrease
                                              ? '+ ${CurrencyFormatter.format(extensionSubtotal)}'
                                              : '- ${CurrencyFormatter.format(totalAdjustmentAmount)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                            color: isIncrease
                                                ? const Color(0xFF0F172A)
                                                : AppColors.success,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (isIncrease &&
                                        hasAppliedVoucher &&
                                        effectiveVoucherDiscount > 0) ...[
                                      const SizedBox(height: 8),
                                      Row(
                                        key: const Key(
                                          'summary_voucher_discount_row',
                                        ),
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              'Diskon Voucher ($appliedVoucherCode)',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 12,
                                                color: Color(0xFF059669),
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '- ${CurrencyFormatter.format(effectiveVoucherDiscount)}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12.5,
                                              color: Color(0xFF059669),
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        key: const Key(
                                          'summary_net_extension_row',
                                        ),
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Expanded(
                                            child: Text(
                                              'Biaya Perpanjangan Bersih',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 12,
                                                color: Color(0xFF0F172A),
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '+ ${CurrencyFormatter.format(netExtensionAmount)}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12.5,
                                              color: Color(0xFF0F172A),
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    const Divider(
                                      height: 1,
                                      thickness: 1,
                                      color: Color(0xFFE2E8F0),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'Estimasi Total Tagihan Baru',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13,
                                              color: Color(0xFF0F172A),
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          CurrencyFormatter.format(
                                            estimatedNewTotal,
                                          ),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 16,
                                            color: Color(0xFF0F172A),
                                            letterSpacing: -0.3,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),

                              // Conditional Refund & PIN Manager Card
                              if (!isIncrease &&
                                  isValidAdjustment &&
                                  refundDue > 0) ...[
                                Container(
                                  key: const Key('duration_refund_pin_card'),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFFBEB),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFFDE68A),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.payments_outlined,
                                            size: 18,
                                            color: Color(0xFFD97706),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Pengembalian Dana (Refund): ${CurrencyFormatter.format(refundDue)}',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12.5,
                                                color: Color(0xFF0F172A),
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      const Text(
                                        'Otorisasi PIN Manager diperlukan untuk pengeluaran kas refund.',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      TextField(
                                        key: const Key(
                                          'duration_manager_pin_field',
                                        ),
                                        controller: pinController,
                                        obscureText: true,
                                        keyboardType: TextInputType.number,
                                        maxLength: 6,
                                        onChanged: (_) => setModalState(() {}),
                                        decoration: InputDecoration(
                                          labelText: 'PIN Manager *',
                                          hintText: '6 digit PIN Manager',
                                          prefixIcon: const Icon(
                                            Icons.lock_outline_rounded,
                                            size: 18,
                                          ),
                                          filled: true,
                                          fillColor: const Color(0xFFFFFFFF),
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0),
                                            ),
                                          ),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0),
                                            ),
                                          ),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 10,
                                              ),
                                          counterText: '',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                              ],

                              if (!isIncrease) ...[
                                TextField(
                                  controller: reasonController,
                                  decoration: InputDecoration(
                                    labelText:
                                        'Alasan Pengurangan Durasi (Opsional)',
                                    hintText:
                                        'mis. Pelanggan selesai lebih awal',
                                    prefixIcon: const Icon(
                                      Icons.notes_rounded,
                                      size: 20,
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xFFF8FAFC),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),

                    // 4. Pinned Bottom Action Hierarchy with SafeArea
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFF1F5F9),
                    ),
                    SafeArea(
                      top: false,
                      minimum: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (isIncrease) ...[
                              if (hasAppliedVoucher &&
                                  netExtensionAmount <= 0) ...[
                                SizedBox(
                                  height: 48,
                                  child: ElevatedButton(
                                    key: const Key(
                                      'duration_confirm_free_voucher_button',
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF0F172A),
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      elevation: 0,
                                    ),
                                    onPressed: isSubmitting
                                        ? null
                                        : () async {
                                            setModalState(
                                              () => isSubmitting = true,
                                            );
                                            try {
                                              await ref
                                                  .read(
                                                    bookingRepositoryProvider,
                                                  )
                                                  .adjustDuration(
                                                    bookingId: bookingId,
                                                    bookingItemId:
                                                        activeTarget.itemId,
                                                    direction: 'increase',
                                                    hoursDelta: totalDeltaHours,
                                                    additionalFee: 0.0,
                                                    extensionSubtotal:
                                                        extensionSubtotal,
                                                    voucherCode:
                                                        appliedVoucherCode,
                                                    voucherId: appliedVoucherId,
                                                  );
                                              if (ctx.mounted) {
                                                Navigator.pop(ctx);
                                              }
                                              _invalidateQueueProviders(ref);
                                              onRefresh?.call();
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      'Perpanjangan sewa $totalDeltaHours jam berhasil dikonfirmasi (Gratis Voucher)!',
                                                    ),
                                                    backgroundColor:
                                                        AppColors.success,
                                                  ),
                                                );
                                              }
                                            } catch (e) {
                                              setModalState(
                                                () => isSubmitting = false,
                                              );
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text('Gagal: $e'),
                                                    backgroundColor:
                                                        AppColors.danger,
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                    child: isSubmitting
                                        ? const SizedBox(
                                            height: 18,
                                            width: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Text(
                                            'Konfirmasi Perpanjangan (Gratis Voucher)',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                  ),
                                ),
                              ] else ...[
                                SizedBox(
                                  height: 48,
                                  child: ElevatedButton(
                                    key: const Key(
                                      'duration_process_payment_button',
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF0F172A),
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      elevation: 0,
                                    ),
                                    onPressed: isSubmitting
                                        ? null
                                        : () async {
                                            Navigator.pop(ctx);
                                            final result =
                                                await Navigator.push<
                                                  PaymentResult
                                                >(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) => PaymentPage(
                                                      paymentContext:
                                                          PaymentContext.extension(
                                                            booking: item,
                                                            bookingId:
                                                                bookingId,
                                                            bookingCode:
                                                                bookingCode,
                                                            customerName:
                                                                customerName,
                                                            deviceModel:
                                                                activeTarget
                                                                    .shortName,
                                                            additionalHours:
                                                                totalDeltaHours,
                                                            extensionFee:
                                                                netExtensionAmount,
                                                            extraPayload: {
                                                              if (activeTarget
                                                                      .itemId !=
                                                                  null)
                                                                'booking_item_id':
                                                                    activeTarget
                                                                        .itemId,
                                                              if (selectedOption
                                                                      .rateId !=
                                                                  null)
                                                                'rate_id':
                                                                    selectedOption
                                                                        .rateId,
                                                              'multiplier':
                                                                  multiplier,
                                                              'extension_subtotal':
                                                                  extensionSubtotal,
                                                              'net_extension_amount':
                                                                  netExtensionAmount,
                                                              if (hasAppliedVoucher) ...{
                                                                'voucher_code':
                                                                    appliedVoucherCode,
                                                                'voucher_id':
                                                                    ?appliedVoucherId,
                                                                'discount_amount':
                                                                    effectiveVoucherDiscount,
                                                              },
                                                            },
                                                          ),
                                                    ),
                                                  ),
                                                );

                                            if (result != null &&
                                                result.isSuccess) {
                                              _invalidateQueueProviders(ref);
                                              onRefresh?.call();
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      'Perpanjangan sewa $totalDeltaHours jam berhasil dibayar & diperbarui!',
                                                    ),
                                                    backgroundColor:
                                                        AppColors.success,
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                    child: const Text(
                                      'Proses Pembayaran',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 46,
                                  child: OutlinedButton.icon(
                                    key: const Key('duration_pay_later_button'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF0F172A),
                                      side: const BorderSide(
                                        color: Color(0xFFE2E8F0),
                                        width: 1.2,
                                      ),
                                      backgroundColor: const Color(0xFFFFFFFF),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    onPressed: isSubmitting
                                        ? null
                                        : () async {
                                            setModalState(
                                              () => isSubmitting = true,
                                            );
                                            try {
                                              await ref
                                                  .read(
                                                    bookingRepositoryProvider,
                                                  )
                                                  .adjustDuration(
                                                    bookingId: bookingId,
                                                    bookingItemId:
                                                        activeTarget.itemId,
                                                    direction: 'increase',
                                                    hoursDelta: totalDeltaHours,
                                                    additionalFee:
                                                        netExtensionAmount,
                                                    extensionSubtotal:
                                                        extensionSubtotal,
                                                    voucherCode:
                                                        hasAppliedVoucher
                                                        ? appliedVoucherCode
                                                        : null,
                                                    voucherId: hasAppliedVoucher
                                                        ? appliedVoucherId
                                                        : null,
                                                  );
                                              if (ctx.mounted) {
                                                Navigator.pop(ctx);
                                              }
                                              _invalidateQueueProviders(ref);
                                              onRefresh?.call();
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      'Sewa diperpanjang $totalDeltaHours jam (tagihan dicatat).',
                                                    ),
                                                  ),
                                                );
                                              }
                                            } catch (e) {
                                              setModalState(
                                                () => isSubmitting = false,
                                              );
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text('Gagal: $e'),
                                                    backgroundColor:
                                                        AppColors.danger,
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                    icon: isSubmitting
                                        ? const SizedBox(
                                            height: 16,
                                            width: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.receipt_long_outlined,
                                            size: 16,
                                            color: Color(0xFF0F172A),
                                          ),
                                    label: const Text(
                                      'Catat ke Tagihan (Bayar Nanti)',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F172A),
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ],
                            ] else ...[
                              SizedBox(
                                height: 48,
                                child: ElevatedButton(
                                  key: const Key(
                                    'duration_confirm_reduction_button',
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: canSubmitReduction
                                        ? const Color(0xFF0F172A)
                                        : const Color(0xFFF1F5F9),
                                    foregroundColor: canSubmitReduction
                                        ? Colors.white
                                        : const Color(0xFF94A3B8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    elevation: 0,
                                  ),
                                  onPressed:
                                      (!canSubmitReduction || isSubmitting)
                                      ? null
                                      : () async {
                                          setModalState(
                                            () => isSubmitting = true,
                                          );
                                          try {
                                            await ref
                                                .read(bookingRepositoryProvider)
                                                .adjustDuration(
                                                  bookingId: bookingId,
                                                  bookingItemId:
                                                      activeTarget.itemId,
                                                  direction: 'decrease',
                                                  hoursDelta: totalDeltaHours,
                                                  additionalFee: fee,
                                                  managerPin: refundDue > 0
                                                      ? pinController.text
                                                            .trim()
                                                      : null,
                                                  reason:
                                                      reasonController.text
                                                          .trim()
                                                          .isNotEmpty
                                                      ? reasonController.text
                                                            .trim()
                                                      : null,
                                                );
                                            if (ctx.mounted) Navigator.pop(ctx);
                                            _invalidateQueueProviders(ref);
                                            onRefresh?.call();
                                            if (context.mounted) {
                                              final refundText = refundDue > 0
                                                  ? ' Refund ${CurrencyFormatter.format(refundDue)} dicatat.'
                                                  : '';
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    'Durasi sewa berhasil dikurangi $totalDeltaHours jam.$refundText',
                                                  ),
                                                  backgroundColor:
                                                      AppColors.success,
                                                ),
                                              );
                                            }
                                          } catch (e) {
                                            setModalState(
                                              () => isSubmitting = false,
                                            );
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  content: Text('Gagal: $e'),
                                                  backgroundColor:
                                                      AppColors.danger,
                                                ),
                                              );
                                            }
                                          }
                                        },
                                  child: isSubmitting
                                      ? const SizedBox(
                                          height: 18,
                                          width: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Text(
                                          'Konfirmasi Pengurangan Durasi',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            SizedBox(
                              height: 44,
                              child: TextButton(
                                key: const Key('duration_cancel_button'),
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text(
                                  'Batal',
                                  style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Computes the upper bound for the duration package multiplier (max 30,
  /// clamped in decrease mode so reduced hours keep >= 1h and stay in future).
  static int _computeMaxDurationMultiplier({
    required bool isIncrease,
    required int optionHours,
    required int currentDurationHours,
    required bool isPrimary,
    required DateTime? currentEndAt,
  }) {
    const maxCap = 30;
    if (isIncrease || optionHours <= 0) {
      return maxCap;
    }
    var maxAllowedHours = (currentDurationHours - 1).clamp(0, 100000);
    if (isPrimary && currentEndAt != null) {
      final remainingMinutes = currentEndAt
          .difference(DateTime.now())
          .inMinutes;
      final maxByDeadline = remainingMinutes > 0 ? (remainingMinutes ~/ 60) : 0;
      if (maxByDeadline < maxAllowedHours) {
        maxAllowedHours = maxByDeadline;
      }
    }
    return (maxAllowedHours ~/ optionHours).clamp(1, maxCap);
  }

  /// Renders the horizontal `Jumlah Kelipatan` stepper row directly under rate chips.
  static Widget _buildDurationMultiplierRow({
    required int multiplier,
    required int maxAllowedMultiplier,
    required int totalDeltaHours,
    required bool isSubmitting,
    required VoidCallback onDecrement,
    required VoidCallback onIncrement,
  }) {
    final canDecrement = !isSubmitting && multiplier > 1;
    final canIncrement = !isSubmitting && multiplier < maxAllowedMultiplier;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Jumlah Kelipatan',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$totalDeltaHours Jam',
                key: const Key('duration_multiplier_total_hours'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('duration_multiplier_decrement'),
                  onTap: canDecrement ? onDecrement : null,
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(9),
                  ),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Icon(
                      Icons.remove,
                      size: 16,
                      color: canDecrement
                          ? AppColors.textPrimary
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                ),
              ),
              Container(
                constraints: const BoxConstraints(minWidth: 40),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                child: Text(
                  '${multiplier}x',
                  key: const Key('duration_multiplier_value'),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('duration_multiplier_increment'),
                  onTap: !isSubmitting ? onIncrement : null,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(9),
                  ),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Icon(
                      Icons.add,
                      size: 16,
                      color: canIncrement
                          ? AppColors.textPrimary
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CheckInHandoverSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> booking;
  final VoidCallback onCompleted;
  final void Function({
    required double remainingAmount,
    int? assetUnitId,
    String? collateralTypeId,
    String? collateralTypeName,
    String? collateralType,
    required String collateralStorageSlot,
    double? collateralDepositAmount,
    bool startNow,
    bool keepOriginalEndAt,
    double? adjustedContractTotal,
  }) onProceedToHandoverPayment;

  const _CheckInHandoverSheet({
    required this.booking,
    required this.onCompleted,
    required this.onProceedToHandoverPayment,
  });

  @override
  ConsumerState<_CheckInHandoverSheet> createState() =>
      _CheckInHandoverSheetState();
}

class _CheckInHandoverSheetState extends ConsumerState<_CheckInHandoverSheet> {
  late final TextEditingController _slotController;
  late final TextEditingController _depositController;
  late String _selectedCollateralTypeId;
  List<Map<String, dynamic>> _readyUnits = [];
  bool _isLoadingUnits = false;
  String? _unitsError;
  String? _submitError;
  int? _selectedUnitId;
  bool _isSubmitting = false;
  bool _keepOriginalEndAt = false;

  bool get _isFloating => widget.booking['asset_unit_id'] == null;

  DateTime? get _scheduledStartAt =>
      DateTime.tryParse(widget.booking['start_at']?.toString() ?? '')?.toLocal();

  DateTime? get _scheduledEndAt =>
      DateTime.tryParse(widget.booking['end_at']?.toString() ?? '')?.toLocal();

  bool get _isEarlyPickup {
    final start = _scheduledStartAt;
    return start != null && DateTime.now().isBefore(start);
  }

  @override
  void initState() {
    super.initState();
    _slotController = TextEditingController(
      text:
          widget.booking['collateral_storage_slot']?.toString() ??
          'Brankas A, Slot 01',
    );
    final rawDeposit = parseCollateralDepositAmount(widget.booking);
    _depositController = TextEditingController(
      text: rawDeposit != null ? rawDeposit.toInt().toString() : '',
    );
    final existingTypeId =
        widget.booking['collateral_type_id']?.toString().trim() ?? '';
    final activeTypes = ref.read(businessProvider).activeCollateralTypes;
    if (existingTypeId.isNotEmpty) {
      _selectedCollateralTypeId = existingTypeId;
    } else if (activeTypes.any((t) => t.id == 'ektp')) {
      _selectedCollateralTypeId = 'ektp';
    } else if (activeTypes.isNotEmpty) {
      _selectedCollateralTypeId = activeTypes.first.id;
    } else {
      _selectedCollateralTypeId = 'ektp';
    }
    _selectedUnitId = (widget.booking['asset_unit_id'] as num?)?.toInt();
    if (_isFloating) {
      _loadReadyUnits();
    }
  }

  @override
  void dispose() {
    _slotController.dispose();
    _depositController.dispose();
    super.dispose();
  }

  Future<void> _loadReadyUnits() async {
    final bookingId = (widget.booking['id'] as num?)?.toInt();
    if (bookingId == null) return;
    setState(() {
      _isLoadingUnits = true;
      _unitsError = null;
    });
    try {
      final units = await ref
          .read(bookingRepositoryProvider)
          .fetchAvailableUnitsForBooking(
            bookingId,
            startNow: _isEarlyPickup,
            keepOriginalEndAt: _isEarlyPickup && _keepOriginalEndAt,
          );
      if (!mounted) return;
      setState(() {
        _readyUnits = units;
        final hasCurrent =
            _selectedUnitId != null &&
            units.any((u) => (u['id'] as num?)?.toInt() == _selectedUnitId);
        if (!hasCurrent) {
          _selectedUnitId =
              units.isNotEmpty ? (units.first['id'] as num?)?.toInt() : null;
        }
        _isLoadingUnits = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingUnits = false;
        _unitsError = RentalQueueActions._extractReadableError(e);
      });
    }
  }

  ({
    double remainingAmount,
    double totalBill,
    double extraFee,
    int estimatedHours,
  })
  _computeAdjustedTotals() {
    final booking = widget.booking;
    final baseTotalBill = CurrencyFormatter.parse(
      booking['total_bill'] ?? booking['total_amount'] ?? 0,
    );
    double baseRemaining;
    if (booking['remaining_balance'] != null) {
      baseRemaining = CurrencyFormatter.parse(
        booking['remaining_balance'],
      ).clamp(0.0, double.infinity);
    } else {
      final payments = (booking['payments'] as List?) ?? [];
      double paid = 0.0;
      for (final p in payments) {
        if (p is Map) {
          if (p['status']?.toString().toLowerCase() == 'void') continue;
          final pt = p['type']?.toString().toLowerCase();
          if (pt == 'settlement' ||
              pt == 'dp' ||
              pt == 'extension' ||
              pt == 'rental' ||
              pt == 'exchange') {
            paid += CurrencyFormatter.parse(p['amount']);
          }
        }
      }
      if (paid <= 0 && booking['paid_amount'] != null) {
        paid = CurrencyFormatter.parse(booking['paid_amount']);
      }
      final paymentStatus =
          (booking['payment_status'] ?? '').toString().toLowerCase();
      baseRemaining = (paid <= 0 && paymentStatus == 'paid')
          ? 0.0
          : (baseTotalBill - paid).clamp(0.0, double.infinity);
    }

    final endAt = _scheduledEndAt;
    final startAt = _scheduledStartAt;
    final baseHours = ((booking['duration_hours'] as num?)?.toInt() ??
            ((startAt != null && endAt != null)
                ? endAt.difference(startAt).inHours
                : 24))
        .clamp(1, 24 * 365);

    if (!(_isEarlyPickup && _keepOriginalEndAt && endAt != null)) {
      return (
        remainingAmount: baseRemaining,
        totalBill: baseTotalBill,
        extraFee: 0.0,
        estimatedHours: baseHours,
      );
    }

    final now = DateTime.now();
    final newHours =
        ((endAt.difference(now).inMinutes) / 60.0).ceil().clamp(baseHours, 24 * 365);
    final extraHours = newHours - baseHours;
    if (extraHours <= 0) {
      return (
        remainingAmount: baseRemaining,
        totalBill: baseTotalBill,
        extraFee: 0.0,
        estimatedHours: baseHours,
      );
    }

    final primarySub = CurrencyFormatter.parse(
      booking['primary_subtotal'] ?? booking['subtotal_amount'] ?? baseTotalBill,
    );
    final modelMap =
        (booking['asset_model'] as Map?) ??
        (booking['active_asset']?['model'] as Map?) ??
        {};
    final tiers = (modelMap['pricing_tiers'] as List?) ?? [];
    double? newPrimarySub;
    double hourlyRate = baseHours > 0 ? (primarySub / baseHours) : 15000.0;

    for (final t in tiers) {
      if (t is Map) {
        final tHours = (t['duration_hours'] as num?)?.toInt();
        final extRate = CurrencyFormatter.parse(t['extension_hourly_rate'] ?? 0);
        if (extRate > 0) hourlyRate = extRate;
        if (tHours == newHours) {
          newPrimarySub = CurrencyFormatter.parse(t['price']);
          break;
        }
      }
    }
    newPrimarySub ??= primarySub + (extraHours * hourlyRate);
    final extraFee = (newPrimarySub - primarySub).clamp(0.0, double.infinity);

    return (
      remainingAmount: baseRemaining + extraFee,
      totalBill: baseTotalBill + extraFee,
      extraFee: extraFee,
      estimatedHours: newHours,
    );
  }

  Map<String, dynamic> _resolveHandoverCollateral() {
    final bizState = ref.read(businessProvider);
    if (!bizState.isCollateralEnabled) {
      return const {
        'enabled': false,
        'typeId': null,
        'typeName': null,
        'mode': CollateralInputMode.none,
        'slot': '',
        'deposit': 0.0,
      };
    }
    final activeTypes = bizState.activeCollateralTypes;
    String effectiveId = _selectedCollateralTypeId;
    if (effectiveId == CollateralInputMode.none && !bizState.requireCollateral) {
      return {
        'enabled': true,
        'typeId': CollateralInputMode.none,
        'typeName': 'Tanpa Jaminan',
        'mode': CollateralInputMode.none,
        'slot': '',
        'deposit': 0.0,
      };
    }
    CollateralTypeOption? option;
    for (final t in activeTypes) {
      if (t.id == effectiveId) {
        option = t;
        break;
      }
    }
    option ??= activeTypes.isNotEmpty
        ? activeTypes.first
        : const CollateralTypeOption(
            id: 'ektp',
            name: 'e-KTP',
            inputMode: CollateralInputMode.vaultSlot,
          );
    return {
      'enabled': true,
      'typeId': option.id,
      'typeName': option.name,
      'mode': option.inputMode,
      'slot': _slotController.text.trim(),
      'deposit': double.tryParse(_depositController.text.trim()) ?? 0.0,
    };
  }

  bool _validateHandoverInputs() {
    if (_isFloating && _selectedUnitId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih unit fisik yang akan diserahkan terlebih dahulu.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return false;
    }
    final resolved = _resolveHandoverCollateral();
    if (resolved['enabled'] != true) {
      return true;
    }
    final mode = resolved['mode'] as String;
    if (mode == CollateralInputMode.cashDeposit) {
      if ((resolved['deposit'] as double) <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Isi nominal deposit tunai jaminan terlebih dahulu.'),
            backgroundColor: AppColors.warning,
          ),
        );
        return false;
      }
      return true;
    }
    if (mode != CollateralInputMode.none &&
        (resolved['slot'] as String).isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Isi data jaminan / slot brankas terlebih dahulu.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return false;
    }
    return true;
  }

  void _proceedToPaymentForHandover(
    double remainingAmount,
    double adjustedContractTotal,
  ) {
    if (!_validateHandoverInputs()) return;
    final resolved = _resolveHandoverCollateral();
    final collateralEnabled = resolved['enabled'] == true;
    final slot = collateralEnabled ? resolved['slot'] as String : '';
    final deposit = collateralEnabled ? resolved['deposit'] as double : 0.0;
    final unitId = _selectedUnitId;
    final startNow = _isEarlyPickup;
    final keepOriginalEndAt = startNow && _keepOriginalEndAt;
    Navigator.pop(context);
    widget.onProceedToHandoverPayment(
      remainingAmount: remainingAmount,
      assetUnitId: unitId,
      collateralTypeId: collateralEnabled ? resolved['typeId'] as String? : null,
      collateralTypeName: collateralEnabled ? resolved['typeName'] as String? : null,
      collateralType: collateralEnabled ? resolved['typeName'] as String? : null,
      collateralStorageSlot: slot,
      collateralDepositAmount: collateralEnabled && deposit > 0 ? deposit : null,
      startNow: startNow,
      keepOriginalEndAt: keepOriginalEndAt,
      adjustedContractTotal: adjustedContractTotal,
    );
  }

  Future<void> _submitCheckIn() async {
    final bookingId = (widget.booking['id'] as num?)?.toInt();
    if (bookingId == null) return;
    if (!_validateHandoverInputs()) return;

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final resolved = _resolveHandoverCollateral();
    final collateralEnabled = resolved['enabled'] == true;
    final deposit = collateralEnabled ? resolved['deposit'] as double : 0.0;

    try {
      final res = await ref.read(bookingRepositoryProvider).checkInBooking(
            bookingId,
            assetUnitId: _selectedUnitId,
            collateralTypeId:
                collateralEnabled ? resolved['typeId'] as String? : null,
            collateralTypeName:
                collateralEnabled ? resolved['typeName'] as String? : null,
            collateralType:
                collateralEnabled ? resolved['typeName'] as String? : null,
            collateralStorageSlot:
                collateralEnabled && (resolved['slot'] as String).isNotEmpty
                    ? resolved['slot'] as String
                    : null,
            collateralDepositAmount:
                collateralEnabled && deposit > 0 ? deposit : null,
            startNow: _isEarlyPickup,
            keepOriginalEndAt: _isEarlyPickup && _keepOriginalEndAt,
          );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onCompleted();
      final notice = res['_notice']?.toString();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            (notice != null && notice.isNotEmpty)
                ? notice
                : 'Unit berhasil diserahkan dan sewa kini aktif.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final readable = RentalQueueActions._extractReadableError(e);
      setState(() {
        _isSubmitting = false;
        _submitError = readable;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal menyerahkan unit: $readable'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  String _buildUnitSpecsText(Map<dynamic, dynamic> unit) {
    final sn = unit['serial_number']?.toString();
    final grade = unit['condition_grade']?.toString();
    final bh = unit['battery_health'];
    return [
      if (sn != null && sn.isNotEmpty) 'SN: $sn',
      if (grade != null && grade.isNotEmpty) 'Grade $grade',
      if (bh != null) 'BH $bh%',
    ].join(' • ');
  }

  Widget _buildEarlyPickupRadioOption({
    required Key key,
    required bool value,
    required String title,
    required String subtitle,
  }) {
    final isSelected = _keepOriginalEndAt == value;
    return InkWell(
      key: key,
      onTap: () {
        if (_keepOriginalEndAt == value) return;
        setState(() {
          _keepOriginalEndAt = value;
          _submitError = null;
        });
        if (_isFloating) {
          _loadReadyUnits();
        }
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF111111)
                : const Color(0xFFE5E7EB),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 16,
              height: 16,
              margin: const EdgeInsets.only(top: 2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF111111)
                      : AppColors.textMuted,
                  width: 1.5,
                ),
              ),
              child: isSelected
                  ? Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF111111),
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF111111),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF6B7280),
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;
    final bookingCode =
        booking['booking_code']?.toString() ?? '#${booking['id'] ?? ''}';
    final customerName =
        booking['customer']?['name']?.toString() ??
        booking['customer_name']?.toString() ??
        'Pelanggan';

    final modelName =
        booking['asset_model']?['name']?.toString() ??
        booking['active_asset']?['model']?['name']?.toString() ??
        'Unit Sewa';
    final pinnedAsset =
        (booking['asset_unit'] as Map?) ??
        (booking['active_asset'] as Map?);

    final graceStr = (booking['grace_extended_until'] ?? booking['grace_expires_at'])?.toString();
    final graceAt =
        graceStr != null ? DateTime.tryParse(graceStr)?.toLocal() : null;
    final statusLower = (booking['status'] ?? '').toString().toLowerCase();
    final isOverduePickup =
        statusLower == 'late_pickup' ||
        booking['is_late_pickup'] == true ||
        booking['is_overdue_pickup'] == true ||
        (graceAt != null && graceAt.isBefore(DateTime.now()));

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Serahkan Unit',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$customerName • $modelName • $bookingCode',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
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
              if (_isEarlyPickup && _scheduledStartAt != null) ...[
                const SizedBox(height: 16),
                Column(
                  key: const Key('early_pickup_banner'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'AMBIL LEBIH AWAL • JADWAL: ${DateFormatter.formatDayMonth(_scheduledStartAt!).toUpperCase()}, ${DateFormatter.formatTime(_scheduledStartAt!)}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                        color: Color(0xFF6B7280),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    _buildEarlyPickupRadioOption(
                      key: const Key('early_pickup_shift_option'),
                      value: false,
                      title: 'Mulai sekarang, durasi tetap',
                      subtitle: 'Waktu selesai ikut maju otomatis',
                    ),
                    const SizedBox(height: 8),
                    _buildEarlyPickupRadioOption(
                      key: const Key('early_pickup_keep_end_option'),
                      value: true,
                      title: 'Mulai sekarang, batas kembali tetap',
                      subtitle: 'Tambah durasi & selisih tagihan',
                    ),
                  ],
                ),
              ],
              if (graceAt != null && !_isEarlyPickup) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('handover_grace_pill'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isOverduePickup
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isOverduePickup
                          ? const Color(0xFFFECACA)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isOverduePickup
                            ? Icons.warning_amber_rounded
                            : Icons.schedule_outlined,
                        size: 15,
                        color: isOverduePickup
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF0F172A),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isOverduePickup
                              ? 'Terlambat Ambil (Batas: ${DateFormatter.formatTime(graceAt)})'
                              : 'Batas ambil: ${DateFormatter.formatTime(graceAt)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: isOverduePickup
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),

              // Unit Selection for Floating Unit vs Pinned Display
              if (_isFloating) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'UNIT FISIK',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF94A3B8),
                        letterSpacing: 0.5,
                      ),
                    ),
                    if (_isLoadingUnits)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_unitsError != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _unitsError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  )
                else if (!_isLoadingUnits && _readyUnits.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Belum ada unit fisik berstatus Ready untuk model ini.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFB45309),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _readyUnits.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final unit = _readyUnits[idx];
                        final unitId = (unit['id'] as num?)?.toInt();
                        final isSelected = _selectedUnitId == unitId;
                        final code = unit['asset_code']?.toString() ?? '-';
                        final specs = _buildUnitSpecsText(unit);

                        return InkWell(
                          key: Key('checkin_unit_option_$unitId'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => _selectedUnitId = unitId),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFF8FAFC)
                                  : const Color(0xFFFFFFFF),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFE2E8F0),
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  size: 18,
                                  color: isSelected
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFF94A3B8),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        code,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F172A),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (specs.isNotEmpty)
                                        Text(
                                          specs,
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
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ] else if (pinnedAsset != null) ...[
                const Text(
                  'UNIT FISIK',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF94A3B8),
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: Color(0xFF0F172A),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Builder(
                          builder: (_) {
                            final code =
                                pinnedAsset['asset_code']?.toString() ?? '-';
                            final specs = _buildUnitSpecsText(pinnedAsset);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  code,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F172A),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (specs.isNotEmpty)
                                  Text(
                                    specs,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              Builder(
                builder: (context) {
                  final bizState = ref.watch(businessProvider);
                  if (!bizState.isCollateralEnabled) {
                    return const SizedBox.shrink();
                  }
                  final activeTypes = bizState.activeCollateralTypes;
                  final effectiveId = (_selectedCollateralTypeId ==
                              CollateralInputMode.none &&
                          !bizState.requireCollateral)
                      ? CollateralInputMode.none
                      : (activeTypes.any((t) => t.id == _selectedCollateralTypeId)
                          ? _selectedCollateralTypeId
                          : (activeTypes.isNotEmpty
                              ? activeTypes.first.id
                              : 'ektp'));

                  return Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: CollateralPickerSection(
                      activeTypes: activeTypes,
                      requireCollateral: bizState.requireCollateral,
                      selectedTypeId: effectiveId,
                      vaultOrNoteController: _slotController,
                      depositController: _depositController,
                      vaultOrNoteFieldKey: const Key('handover_collateral_field'),
                      onTypeSelected: (id) {
                        setState(() => _selectedCollateralTypeId = id);
                      },
                    ),
                  );
                },
              ),
              Builder(
                builder: (context) {
                  final totals = _computeAdjustedTotals();
                  final remainingAmount = totals.remainingAmount;
                  final needsSettlement = remainingAmount > 0;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (needsSettlement) ...[
                        const Divider(
                          height: 28,
                          thickness: 1,
                          color: Color(0xFFF1F5F9),
                        ),
                        Row(
                          key: const Key('handover_remaining_balance_row'),
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Sisa Tagihan',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                CurrencyFormatter.format(remainingAmount),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if (totals.extraFee > 0) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Termasuk selisih jadwal (${totals.estimatedHours} jam): +${CurrencyFormatter.format(totals.extraFee)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ],
                      if (_submitError != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          key: const Key('handover_submit_error_banner'),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFFFECACA),
                            ),
                          ),
                          child: Text(
                            _submitError!,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          key: const Key('confirm_checkin_button'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            foregroundColor: const Color(0xFFFFFFFF),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          onPressed: _isSubmitting
                              ? null
                              : (needsSettlement
                                  ? () => _proceedToPaymentForHandover(
                                      remainingAmount,
                                      totals.totalBill,
                                    )
                                  : _submitCheckIn),
                          child: _isSubmitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  needsSettlement
                                      ? 'Bayar & Serahkan Unit'
                                      : 'Serahkan Unit',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
