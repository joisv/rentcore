import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/services/thermal_printer_service.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/idempotency_helper.dart';
import '../../../core/widgets/spotlight_guide_overlay.dart';
import '../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';
import '../../cashier/presentation/pos_transaction_detail_sheet.dart';
import '../../cashier/providers/cashier_provider.dart';
import '../../cashier/utils/shift_recovery_helper.dart';
import '../../home/providers/dashboard_provider.dart';
import '../../inventory/providers/asset_provider.dart';
import '../../payments/models/payment_context.dart';
import '../../payments/presentation/payment_page.dart';
import '../../printer/providers/printer_provider.dart';
import '../providers/booking_provider.dart';
import 'exchange_wizard_screen.dart';
import 'return_wizard_screen.dart';
import 'widgets/check_in_handover_sheet.dart';
import 'widgets/duration_adjustment_sheet.dart';

/// Shared rental queue actions used by Beranda (Dashboard) and Bookings views.
class RentalQueueActions {
  RentalQueueActions._();

  /// Sticky grace-extension keys per booking, cleared on confirmed success.
  static final Map<int, String> _graceAttemptKeys = {};
  static bool _isSchedulingBookingMenuGuide = false;

  /// Concise bullet points matching the exact actions in [showOverflowActionsSheet]
  /// for the given [booking]'s current status.
  static List<String> bookingMenuGuideBulletsFor(Map<String, dynamic> booking) {
    final status = (booking['status'] ?? '').toString().toLowerCase();
    final isReturned = status == 'returned' || status == 'completed';
    final isNoShow =
        status == 'no_show' || status == 'cancelled' || status == 'expired';
    final isAwaitingHandover =
        status == 'booked' ||
        status == 'reserved' ||
        status == 'confirmed' ||
        status == 'waiting_handover' ||
        status == 'late_pickup';

    if (isAwaitingHandover) {
      return const [
        'Ubah jadwal ambil unit atau perpanjang batas ambil (+30 mnt)',
        'Tandai No-Show jika pelanggan tidak hadir',
        'Batalkan booking & kembalikan slot unit',
      ];
    }
    if (!isReturned && !isNoShow) {
      return const [
        'Tambah jam / perpanjang durasi sewa berjalan',
        'Ganti unit fisik jika ada kendala perangkat',
        'Cetak ulang struk transaksi',
      ];
    }
    return const [
      'Cetak ulang struk transaksi ke printer',
    ];
  }

  static Future<void> _waitForNextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return completer.future;
  }

  static String? _resolveActiveUserId(ProviderContainer container) {
    if (!container.exists(authProvider)) return null;
    return normalizeEntityId(container.read(authProvider).user?['id']);
  }

  static bool _hasSeenBookingMenuGuide(
    SharedPreferences prefs,
    String? userId,
  ) {
    if (userId != null && userId.isNotEmpty) {
      return prefs.getBool('${kHasSeenBookingMenuGuideKey}_$userId') ?? false;
    }
    return prefs.getBool(kHasSeenBookingMenuGuideKey) ?? false;
  }

  static Future<void> _markBookingMenuGuideSeen(
    SharedPreferences prefs,
    String? userId,
  ) async {
    if (userId != null && userId.isNotEmpty) {
      await prefs.setBool('${kHasSeenBookingMenuGuideKey}_$userId', true);
    }
    await prefs.setBool(kHasSeenBookingMenuGuideKey, true);
  }

  /// Checks `has_seen_booking_menu_guide` and, when [firstBookingMenuGuideProvider]
  /// is active and [targetKey] is mounted on-screen (scrolling it into view if
  /// below the fold), shows the one-time spotlight coach mark pointing to the
  /// card's 3-dots (`⋮`) button.
  static Future<void> maybeShowFirstBookingMenuGuide({
    required BuildContext context,
    required WidgetRef ref,
    required GlobalKey targetKey,
    required Map<String, dynamic> targetBooking,
    VoidCallback? onRefresh,
  }) async {
    if (_isSchedulingBookingMenuGuide || SpotlightGuideOverlay.isActive) return;
    if (!context.mounted || !TickerMode.valuesOf(context).enabled) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    if (ref.read(firstBookingMenuGuideProvider) == null) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final userId = _resolveActiveUserId(container);
    _isSchedulingBookingMenuGuide = true;

    bool canStillPresent() {
      if (!context.mounted || !TickerMode.valuesOf(context).enabled) {
        return false;
      }
      final currentRoute = ModalRoute.of(context);
      if (currentRoute != null && !currentRoute.isCurrent) return false;
      if (container.read(firstBookingMenuGuideProvider) == null ||
          SpotlightGuideOverlay.isActive) {
        return false;
      }
      return true;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      if (!context.mounted) return;

      if (_hasSeenBookingMenuGuide(prefs, userId)) {
        container.read(firstBookingMenuGuideProvider.notifier).clear();
        return;
      }

      if (!context.mounted || !canStillPresent()) return;
      await _waitForNextFrame();
      if (!context.mounted || !canStillPresent()) return;

      var targetRect = SpotlightGuideOverlay.measureTargetRect(
        targetKey,
        hostContext: context,
      );
      if (targetRect == null) {
        final targetCtx = targetKey.currentContext;
        if (targetCtx != null &&
            targetCtx.mounted &&
            Scrollable.maybeOf(targetCtx) != null) {
          // On real phone viewports the queue sits below the KPI grid / setup banner.
          await Scrollable.ensureVisible(
            targetCtx,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: 0.5,
          );
          await _waitForNextFrame();
          if (!context.mounted || !canStillPresent()) return;
          targetRect = SpotlightGuideOverlay.measureTargetRect(
            targetKey,
            hostContext: context,
          );
        }
      }
      if (targetRect == null || !context.mounted) return;

      if (ScreenTourManager.controller.isActive) {
        ScreenTourManager.dismissActiveTour();
      }

      SpotlightGuideOverlay.show(
        context: context,
        targetKey: targetKey,
        title: 'Kelola Transaksi di Sini',
        bullets: bookingMenuGuideBulletsFor(targetBooking),
        primaryActionLabel: 'Lihat Menu',
        secondaryActionLabel: 'Mengerti',
        onDismiss: () {
          container.read(firstBookingMenuGuideProvider.notifier).clear();
          unawaited(_markBookingMenuGuideSeen(prefs, userId));
        },
        onPrimaryAction: () {
          if (!context.mounted) return;
          showOverflowActionsSheet(
            context,
            ref,
            targetBooking,
            onRefresh: onRefresh,
          );
        },
      );
    } catch (_) {
      // Non-critical onboarding hint; never interrupt booking queue rendering.
    } finally {
      _isSchedulingBookingMenuGuide = false;
    }
  }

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
    (keywords: ['tablet', 'ipad', 'tab'], icon: Icons.tablet_mac_rounded),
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
    (keywords: ['alat', 'gear', 'aksesoris'], icon: Icons.inventory_2_outlined),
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

  static void invalidateQueueProviders(WidgetRef ref) {
    ref.invalidate(bookingsListProvider);
    ref.invalidate(dashboardQueueBookingsProvider);
    ref.invalidate(dashboardKpiProvider);
  }

  static int? resolveBookingBranchId(Map<String, dynamic> booking) {
    final raw =
        booking['affiliate_id'] ??
        booking['branch_id'] ??
        (booking['affiliate'] is Map ? booking['affiliate']['id'] : null);
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  static void invalidatePostTransactionProviders(WidgetRef ref) {
    invalidateQueueProviders(ref);
    ref.invalidate(inventoryListProvider);
    ref.invalidate(readyAssetsProvider);
    ref.invalidate(readyAddonAssetsProvider);
    ref.invalidate(closingSummaryProvider);
    ref.invalidate(cashierShiftSummaryProvider);
    ref.invalidate(currentShiftProvider);
    ref.invalidate(currentShiftByBranchProvider);
  }

  static void invalidatePostTransactionProvidersWithContainer(
    ProviderContainer container,
  ) {
    container.invalidate(bookingsListProvider);
    container.invalidate(dashboardQueueBookingsProvider);
    container.invalidate(dashboardKpiProvider);
    container.invalidate(inventoryListProvider);
    container.invalidate(readyAssetsProvider);
    container.invalidate(readyAddonAssetsProvider);
    container.invalidate(closingSummaryProvider);
    container.invalidate(cashierShiftSummaryProvider);
    container.invalidate(currentShiftProvider);
    container.invalidate(currentShiftByBranchProvider);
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
    final totalPenaltyDue = resolveTotalPenaltyDue(booking);
    final penaltyPaid = calculatePenaltyPaid(booking);
    final remainingPenalty = (totalPenaltyDue - penaltyPaid).clamp(
      0.0,
      double.infinity,
    );

    final remainingRental = calculateBookingRemainingBalance(booking);

    if (remainingRental <= 0 && remainingPenalty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Transaksi ini sudah lunas.'),
          backgroundColor: AppColors.success,
        ),
      );
      return;
    }

    final isPenaltyTarget = remainingRental <= 0 && remainingPenalty > 0;
    final paymentContext = isPenaltyTarget
        ? PaymentContext.penalty(booking: booking, penaltyDue: remainingPenalty)
        : PaymentContext.settlement(
            booking: booking,
            remainingDue: remainingRental > 0
                ? remainingRental
                : remainingPenalty,
          );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PaymentPage(
        paymentContext: paymentContext,
        isModal: true,
        onPaymentSuccess: () {
          invalidatePostTransactionProviders(ref);
          final bookingId = booking['id'] ?? booking['booking_id'];
          if (bookingId != null) {
            ref.invalidate(bookingDetailProvider(bookingId));
            ref.invalidate(bookingDetailByBranchProvider);
          }
          onRefresh?.call();
        },
      ),
    );
  }

  /// Fetches and previews/prints the thermal receipt for a booking.
  static Future<void> printBookingReceipt(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking, {
    String title = 'STRUK TRANSAKSI SEWA',
    String dialogTitle = 'Struk Transaksi Sewa',
    bool isReprint = true,
  }) async {
    try {
      final payments = (booking['payments'] as List?) ?? const [];
      Map? latestValidTx;
      for (final raw in payments.reversed) {
        if (raw is! Map) continue;
        final status = raw['status']?.toString().toLowerCase();
        if (status == 'void' || status == 'voided') continue;
        latestValidTx = raw;
        break;
      }
      final receiptId =
          latestValidTx?['receipt_number'] ?? latestValidTx?['id'];
      if (receiptId == null || receiptId.toString().trim().isEmpty) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Belum ada transaksi pembayaran untuk dicetak.'),
            backgroundColor: AppColors.warning,
          ),
        );
        return;
      }

      final repo = ref.read(cashierRepositoryProvider);
      final receiptData = await repo.fetchReceipt(
        receiptId,
        branchId: resolveBookingBranchId(booking),
      );

      if (!context.mounted) return;
      final bizState = ref.read(businessProvider);
      final printerSettings = ref.read(printerProvider).settings;
      final document = ReceiptDocumentData.fromTransaction(
        business: bizState,
        booking: booking,
        receiptData: receiptData,
        settings: printerSettings,
        title: title,
        isReprint: isReprint,
      );

      showDialog(
        context: context,
        builder: (ctx) => ThermalReceiptPreviewDialog.fromDocument(
          title: dialogTitle,
          document: document,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memuat struk: ${ApiClient.extractErrorMessage(e)}'),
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
    final container = ProviderScope.containerOf(context, listen: false);
    final res = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ExchangeWizardScreen(booking: booking)),
    );
    if (res != null) {
      invalidatePostTransactionProvidersWithContainer(container);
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
    final container = ProviderScope.containerOf(context, listen: false);
    final items = booking['items'];
    if (items is List && items.isNotEmpty) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ReturnWizardScreen(booking: booking)),
      );
      invalidatePostTransactionProvidersWithContainer(container);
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
      final fullBooking = await container
          .read(bookingRepositoryProvider)
          .fetchBookingDetail(
            bookingId,
            branchId: resolveBookingBranchId(booking),
          );
      if (context.mounted) {
        Navigator.pop(context);
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ReturnWizardScreen(booking: fullBooking),
          ),
        );
        invalidatePostTransactionProvidersWithContainer(container);
        onRefresh?.call();
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Gagal memuat detail sewa: ${ApiClient.extractErrorMessage(e)}',
            ),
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
    ProviderContainer? container,
  }) {
    final navigator = Navigator.of(context);
    final effectiveContainer =
        container ?? ProviderScope.containerOf(context, listen: false);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => CheckInHandoverSheet(
        booking: booking,
        onCompleted: () {
          invalidatePostTransactionProvidersWithContainer(effectiveContainer);
          onRefresh?.call();
        },
        onProceedToHandoverPayment:
            ({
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
                    collateralTypeId ??
                    booking['collateral_type_id']?.toString(),
                collateralTypeName:
                    collateralTypeName ??
                    booking['collateral_type_name']?.toString(),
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
                      invalidatePostTransactionProvidersWithContainer(
                        effectiveContainer,
                      );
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
    final isNoShow =
        status == 'no_show' || status == 'cancelled' || status == 'expired';
    final isAwaitingHandover =
        status == 'booked' ||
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
                openRescheduleFlow(context, ref, booking, onRefresh: onRefresh);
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
                confirmMarkNoShow(context, ref, booking, onRefresh: onRefresh);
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
                openExchangeWizard(context, ref, booking, onRefresh: onRefresh);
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
        style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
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
    final currentEnd = DateTime.tryParse(booking['end_at']?.toString() ?? '')
        ?.toLocal();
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
          style: TextButton.styleFrom(foregroundColor: const Color(0xFF111111)),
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
    String? attemptKey;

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
                        attemptKey ??= IdempotencyHelper.generateUuidV4();
                        await ref
                            .read(bookingRepositoryProvider)
                            .rescheduleBooking(
                              bookingId,
                              newStartAt: newStartAt,
                              keepOriginalEndAt: false,
                              idempotencyKey: attemptKey,
                              branchId: resolveBookingBranchId(booking),
                            );
                        if (!dCtx.mounted) return;
                        Navigator.pop(dCtx);
                        invalidateQueueProviders(ref);
                        ref.invalidate(readyAssetsProvider);
                        onRefresh?.call();
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Jadwal booking berhasil diperbarui.',
                            ),
                            backgroundColor: AppColors.success,
                          ),
                        );
                      } catch (e) {
                        if (!dCtx.mounted) return;
                        setDialogState(() {
                          isSaving = false;
                          errorMessage = ApiClient.extractErrorMessage(e);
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
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final attemptKey = _graceAttemptKeys.putIfAbsent(
      bookingId,
      IdempotencyHelper.generateUuidV4,
    );
    try {
      await container
          .read(bookingRepositoryProvider)
          .extendGracePeriod(
            bookingId,
            additionalMinutes: additionalMinutes,
            idempotencyKey: attemptKey,
            branchId: resolveBookingBranchId(booking),
          );
      _graceAttemptKeys.remove(bookingId);
      invalidatePostTransactionProvidersWithContainer(container);
      container.invalidate(bookingDetailProvider(bookingId));
      container.invalidate(bookingDetailByBranchProvider);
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
          content: Text(
            'Gagal memperpanjang batas ambil: ${ApiClient.extractErrorMessage(e)}',
          ),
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
    final paidAmount = calculateNetRentalPaid(
      booking,
      fallbackToPaidAmount: true,
    );
    final branchId = resolveBookingBranchId(booking);
    var reasonText = '';
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    var dpDisposition = 'forfeited';
    var isSubmitting = false;
    String? attemptKey;

    showDialog(
      context: context,
      barrierDismissible: false,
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
                            onTap: () => setDialogState(
                              () => dpDisposition = 'forfeited',
                            ),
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
                            onTap: () => setDialogState(
                              () => dpDisposition = 'refunded',
                            ),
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
                  enabled: !isSubmitting,
                  onChanged: (v) => reasonText = v,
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
                          onPressed: isSubmitting
                              ? null
                              : () => Navigator.pop(dCtx),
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
                          onPressed: isSubmitting
                              ? null
                              : () async {
                                  final reason = reasonText.trim();
                                  setDialogState(() => isSubmitting = true);
                                  attemptKey ??=
                                      IdempotencyHelper.generateUuidV4();
                                  try {
                                    final repo = container.read(
                                      bookingRepositoryProvider,
                                    );
                                    await runWithShiftRecovery<void>(
                                      context: dCtx,
                                      container: container,
                                      branchId: branchId,
                                      onModalVisibilityChanged: (isModalOpen) {
                                        if (dCtx.mounted) {
                                          setDialogState(
                                            () => isSubmitting = !isModalOpen,
                                          );
                                        }
                                      },
                                      action: () async {
                                        if (dpDisposition == 'refunded') {
                                          await repo.markNoShowWithDisposition(
                                            bookingId,
                                            reason: reason,
                                            dpDisposition: dpDisposition,
                                            idempotencyKey: attemptKey,
                                            branchId: branchId,
                                          );
                                        } else {
                                          await repo.markNoShow(
                                            bookingId,
                                            reason: reason,
                                            idempotencyKey: attemptKey,
                                            branchId: branchId,
                                          );
                                        }
                                      },
                                    );
                                    attemptKey = null;
                                    if (dCtx.mounted) Navigator.pop(dCtx);
                                    invalidatePostTransactionProvidersWithContainer(
                                      container,
                                    );
                                    container.invalidate(
                                      bookingDetailProvider(bookingId),
                                    );
                                    onRefresh?.call();
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Booking $bookingCode ditandai No-Show.',
                                        ),
                                        backgroundColor: const Color(
                                          0xFF0F172A,
                                        ),
                                      ),
                                    );
                                  } on ShiftRecoveryCancelledException {
                                    if (dCtx.mounted) {
                                      setDialogState(
                                        () => isSubmitting = false,
                                      );
                                    }
                                  } catch (e) {
                                    if (dCtx.mounted) {
                                      setDialogState(
                                        () => isSubmitting = false,
                                      );
                                    }
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Gagal menandai No-Show: ${ApiClient.extractErrorMessage(e)}',
                                        ),
                                        backgroundColor: const Color(
                                          0xFFDC2626,
                                        ),
                                      ),
                                    );
                                  }
                                },
                          child: isSubmitting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text(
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
    final branchId =
        (booking['affiliate_id'] as num?)?.toInt() ??
        (booking['branch_id'] as num?)?.toInt() ??
        ((booking['affiliate'] is Map)
            ? (booking['affiliate']['id'] as num?)?.toInt()
            : null);
    final alreadyPaid = calculateNetRentalPaid(
      booking,
      fallbackToPaidAmount: true,
    );
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CancelBookingDialog(
        bookingId: bookingId,
        bookingCode: bookingCode,
        branchId: branchId,
        alreadyPaid: alreadyPaid,
        container: container,
        messenger: messenger,
        onRefresh: onRefresh,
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
    showDurationAdjustmentSheet(context, ref, item, onRefresh: onRefresh);
  }
}

class _CancelBookingDialog extends StatefulWidget {
  final int bookingId;
  final String bookingCode;
  final int? branchId;
  final double alreadyPaid;
  final ProviderContainer container;
  final ScaffoldMessengerState messenger;
  final VoidCallback? onRefresh;

  const _CancelBookingDialog({
    required this.bookingId,
    required this.bookingCode,
    required this.branchId,
    required this.alreadyPaid,
    required this.container,
    required this.messenger,
    this.onRefresh,
  });

  @override
  State<_CancelBookingDialog> createState() => _CancelBookingDialogState();
}

class _CancelBookingDialogState extends State<_CancelBookingDialog> {
  final _reasonController = TextEditingController();
  final _pinController = TextEditingController();
  late final TextEditingController _refundAmountController;
  late bool _refundCash;
  bool _isSubmitting = false;
  String? _refundError;
  String? _pinError;
  String? _attemptKey;

  bool get _isOwner =>
      widget.container.read(businessProvider).isCurrentUserOwner;

  double get _parsedRefundAmount {
    if (widget.alreadyPaid <= 0 || !_refundCash) return 0.0;
    return CurrencyFormatter.parse(_refundAmountController.text);
  }

  bool get _requiresManagerPin => !_isOwner && _parsedRefundAmount > 0;

  @override
  void initState() {
    super.initState();
    _refundCash = widget.alreadyPaid > 0;
    _refundAmountController = TextEditingController(
      text: widget.alreadyPaid > 0 ? widget.alreadyPaid.round().toString() : '',
    );
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _pinController.dispose();
    _refundAmountController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    double? refundAmount;
    String? managerPin;
    if (widget.alreadyPaid > 0 && _refundCash) {
      final parsed = CurrencyFormatter.parse(_refundAmountController.text);
      if (parsed <= 0 || parsed > widget.alreadyPaid) {
        setState(() {
          _refundError =
              'Nominal refund harus antara Rp 1 hingga ${CurrencyFormatter.format(widget.alreadyPaid)}.';
        });
        return;
      }
      refundAmount = parsed;

      if (!_isOwner) {
        final pin = _pinController.text.trim();
        if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
          setState(() {
            _pinError =
                'Masukkan 6 digit PIN Manager untuk menyetujui refund tunai.';
          });
          return;
        }
        managerPin = pin;
      }
    }

    setState(() {
      _isSubmitting = true;
      _refundError = null;
      _pinError = null;
    });
    _attemptKey ??= IdempotencyHelper.generateUuidV4();
    try {
      await runWithShiftRecovery<Map<String, dynamic>>(
        context: context,
        container: widget.container,
        branchId: widget.branchId,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isSubmitting = !isModalOpen);
        },
        action: () => widget.container
            .read(bookingRepositoryProvider)
            .cancelBooking(
              widget.bookingId,
              reason: _reasonController.text.trim(),
              refundAmount: refundAmount,
              refundMethod: refundAmount != null ? 'cash' : null,
              managerPin: managerPin,
              idempotencyKey: _attemptKey,
              branchId: widget.branchId,
            ),
      );
      _attemptKey = null;
      if (mounted) Navigator.pop(context);
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        widget.container,
      );
      if (widget.branchId != null) {
        widget.container.invalidate(
          currentShiftByBranchProvider(widget.branchId),
        );
      }
      widget.container.invalidate(closingSummaryProvider);
      widget.container.invalidate(bookingDetailProvider(widget.bookingId));
      widget.container.invalidate(bookingDetailByBranchProvider);
      widget.onRefresh?.call();
      widget.messenger.showSnackBar(
        SnackBar(
          content: Text(
            refundAmount != null
                ? 'Booking ${widget.bookingCode} dibatalkan & refund tunai ${CurrencyFormatter.format(refundAmount)} dicatat.'
                : 'Booking ${widget.bookingCode} berhasil dibatalkan.',
          ),
          backgroundColor: AppColors.obsidian,
        ),
      );
    } on ShiftRecoveryCancelledException {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
      widget.messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Gagal membatalkan booking: ${ApiClient.extractErrorMessage(e)}',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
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
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Booking ${widget.bookingCode} akan dibatalkan dan slot unit akan dilepas kembali ke inventaris.',
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            if (widget.alreadyPaid > 0) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Kembalikan Pembayaran Tunai (Refund)',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Sudah dibayar: ${CurrencyFormatter.format(widget.alreadyPaid)}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          key: const Key('cancel_booking_refund_toggle'),
                          value: _refundCash,
                          activeThumbColor: AppColors.obsidian,
                          onChanged: _isSubmitting
                              ? null
                              : (val) => setState(() {
                                  _refundCash = val;
                                  _refundError = null;
                                  _pinError = null;
                                }),
                        ),
                      ],
                    ),
                    if (_refundCash) ...[
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('cancel_booking_refund_amount_field'),
                        controller: _refundAmountController,
                        enabled: !_isSubmitting,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          setState(() {
                            _refundError = null;
                          });
                        },
                        decoration: InputDecoration(
                          labelText: 'Nominal Refund Tunai',
                          prefixText: 'Rp ',
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: AppColors.border,
                            ),
                          ),
                        ),
                      ),
                      if (_refundError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _refundError!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (_requiresManagerPin) ...[
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('cancel_booking_manager_pin_field'),
                          controller: _pinController,
                          enabled: !_isSubmitting,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          onChanged: (_) {
                            if (_pinError != null) {
                              setState(() => _pinError = null);
                            }
                          },
                          decoration: InputDecoration(
                            labelText: 'PIN Manager',
                            hintText: '6 digit PIN Manager',
                            prefixIcon: const Icon(
                              Icons.lock_outline_rounded,
                              size: 18,
                            ),
                            counterText: '',
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: AppColors.border,
                              ),
                            ),
                          ),
                        ),
                        if (_pinError != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _pinError!,
                            key: const Key('cancel_booking_manager_pin_error'),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _reasonController,
              enabled: !_isSubmitting,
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
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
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
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Konfirmasi Batal'),
        ),
      ],
    );
  }
}
