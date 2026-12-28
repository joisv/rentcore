import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/services/qris_service.dart';
import '../../../core/services/thermal_printer_service.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/idempotency_helper.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';
import '../../cashier/presentation/widgets/quick_open_shift_modal.dart';
import '../../cashier/providers/cashier_provider.dart';
import '../../cashier/utils/shift_recovery_helper.dart';
import '../../printer/providers/printer_provider.dart';
import '../data/payment_repository.dart';
import '../models/payment_context.dart';
import 'widgets/payment_cash_sheet.dart';
import 'widgets/payment_detail_sheet.dart';
import 'widgets/payment_ewallet_bank_sheet.dart';
import 'widgets/payment_qris_sheet.dart';
import 'widgets/payment_success_view.dart';

class PaymentPage extends ConsumerStatefulWidget {
  final PaymentContext paymentContext;
  final bool isModal;
  final VoidCallback? onPaymentSuccess;
  final PaymentResult? initialResult;

  const PaymentPage({
    super.key,
    required this.paymentContext,
    this.isModal = false,
    this.onPaymentSuccess,
    this.initialResult,
  });

  @override
  ConsumerState<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends ConsumerState<PaymentPage> {
  final _cashReceivedController = TextEditingController();
  final _notesController = TextEditingController();
  final _externalRefController = TextEditingController();

  String _formatEditableAmount(double amount) {
    return amount.round().toString();
  }

  int? _selectedMethodId;
  String _selectedMethodCode = 'CASH';
  String _selectedMethodName = 'Tunai';
  String? _selectedQrisImageUrl;
  bool _isDynamicQrisEnabled = false;
  String? _qrisRawPayload;
  String _selectedEwallet = 'ShopeePay';
  bool _isProcessing = false;
  bool _methodInitialized = false;
  PaymentResult? _completedResult;
  String? _attemptIdempotencyKey;
  String? _attemptIdempotencySignature;

  @override
  void initState() {
    super.initState();
    final ctxKey = widget.paymentContext.idempotencyKey?.trim();
    if (ctxKey != null && ctxKey.isNotEmpty) {
      _attemptIdempotencyKey = ctxKey;
    }
    if (widget.initialResult != null) {
      _completedResult = widget.initialResult;
    }
    _cashReceivedController.addListener(() {
      if (mounted) setState(() {});
    });
    _cashReceivedController.text = _formatEditableAmount(widget.paymentContext.remainingDue);
  }

  @override
  void dispose() {
    _cashReceivedController.dispose();
    _notesController.dispose();
    _externalRefController.dispose();
    super.dispose();
  }

  bool _checkShiftActive(Map<String, dynamic>? data) {
    if (data == null) return false;
    if (data['has_active_shift'] == true) return true;
    if (data['is_active'] == true) return true;
    final shift = data['shift'] ?? data['data']?['shift'];
    if (shift is Map && (shift['status'] == 'open' || shift['is_active'] == true)) {
      return true;
    }
    return false;
  }

  bool _requiresOpenShift(Map<String, dynamic>? data) {
    final bizState = ref.read(businessProvider);
    final enforced =
        isShiftEnforcementEnabledFromPayload(data) ??
        bizState.shiftEnforcementEnabled;
    return enforced && !_checkShiftActive(data);
  }

  void _showQuickOpenShiftModal(BuildContext context, int? branchId) {
    QuickOpenShiftModal.show(
      context,
      branchId: branchId,
      branchName: widget.paymentContext.branchName,
      onShiftOpened: () {
        ref.invalidate(currentShiftProvider);
        if (branchId != null) {
          ref.invalidate(currentShiftByBranchProvider(branchId));
        }
      },
    );
  }

  Widget _buildShiftWarningBanner(BuildContext context, int? branchId) {
    return Material(
      key: const Key('shift_activation_warning_banner'),
      color: Colors.transparent,
      child: InkWell(
        key: const Key('open_shift_now_button'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showQuickOpenShiftModal(context, branchId),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFDE68A)),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: Color(0xFFB45309),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Shift kasir belum dibuka',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
              Text(
                'Buka Shift ›',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF92400E),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  AsyncValue<Map<String, dynamic>> _watchShiftForBranch(
    WidgetRef targetRef,
    int? effectiveBranchId,
  ) {
    return effectiveBranchId != null
        ? targetRef.watch(currentShiftByBranchProvider(effectiveBranchId))
        : targetRef.watch(currentShiftProvider);
  }

  Widget _buildShiftWarningSlot(
    BuildContext context,
    int? branchId,
    AsyncValue<Map<String, dynamic>> currentShiftAsync,
  ) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: currentShiftAsync.maybeWhen(
        data: (shiftData) {
          if (!_requiresOpenShift(shiftData)) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _buildShiftWarningBanner(context, branchId),
          );
        },
        orElse: () => const SizedBox.shrink(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctx = widget.paymentContext;
    final amountDue = ctx.remainingDue;
    final bizState = ref.watch(businessProvider);
    final effectiveBranchId = ctx.branchId ?? bizState.activeBranchId;
    final paymentMethodsByBranchAsync = ref.watch(
      paymentMethodsForBranchProvider(effectiveBranchId),
    );
    // Fall back to global provider only when branch-scoped fetch fails (e.g. legacy test overrides).
    final paymentMethodsAsync = paymentMethodsByBranchAsync.hasError
        ? ref.watch(paymentMethodsProvider)
        : paymentMethodsByBranchAsync;
    final paymentSettingsAsync = ref.watch(paymentSettingsProvider(effectiveBranchId));

    final currentShiftAsync = _watchShiftForBranch(ref, effectiveBranchId);

    final settingsData = paymentSettingsAsync.value;
    final config = (settingsData?['config'] as Map<String, dynamic>?) ??
                   (settingsData?['data']?['config'] as Map<String, dynamic>?);

    final paymentMethods = paymentMethodsAsync.value ?? const [
      {'code': 'CASH', 'name': 'Tunai', 'is_active': true},
      {'code': 'QRIS', 'name': 'QRIS', 'is_active': true},
      {'code': 'TRANSFER', 'name': 'Transfer Bank', 'is_active': true},
    ];

    // Method active toggles from settings / payment methods
    final isCashEnabled = config != null
        ? (config['cash_enabled'] != false)
        : paymentMethods.any((m) => (m['code'] ?? '').toString().toUpperCase() == 'CASH' && m['is_active'] != false);

    final qrisMethod = paymentMethods.where((m) => (m['code'] ?? '').toString().toUpperCase() == 'QRIS').firstOrNull;
    final isDynamicQrisEnabled = config != null
        ? (config['is_dynamic_qris_enabled'] == true)
        : (qrisMethod?['is_dynamic_qris_enabled'] == true);
    final qrisRawPayload = config?['qris_raw_payload'] as String? ?? (qrisMethod?['qris_raw_payload'] as String?);
    final qrisImageUrl = config?['qris_image_url'] as String? ?? (qrisMethod?['qris_image_url'] as String?);
    final qrisImagePath = config?['qris_image_path']?.toString();

    final hasQrisImageInConfig =
        (qrisImageUrl != null && qrisImageUrl.trim().isNotEmpty) ||
        (qrisImagePath != null && qrisImagePath.trim().isNotEmpty) ||
        (config?['has_qris_image'] == true);
    final hasAnyQrisBarcode =
        hasQrisImageInConfig ||
        (qrisRawPayload != null && qrisRawPayload.trim().isNotEmpty) ||
        bizState.hasQrisImage;

    final isQrisEnabled = config != null
        ? (config['qris_statis_enabled'] != false && config['is_qris_enabled'] != false)
        : (qrisMethod != null && qrisMethod['is_active'] != false) || bizState.isQrisEnabled;

    final isQrisPaymentAvailable = isQrisEnabled && hasAnyQrisBarcode;

    final isEwalletMasterEnabled = config != null ? (config['ewallet_enabled'] != false) : true;
    final providers = (config?['ewallet_providers'] as Map<String, dynamic>?) ?? {};
    final isShopeePayEnabled = isEwalletMasterEnabled && (providers['shopeepay'] != false);
    final isDanaEnabled = isEwalletMasterEnabled && (providers['dana'] != false);
    final isLinkAjaEnabled = isEwalletMasterEnabled && (providers['linkaja'] != false);
    final isOvoEnabled = isEwalletMasterEnabled && (providers['ovo'] != false);
    final isGopayEnabled = isEwalletMasterEnabled && (providers['gopay'] != false);
    final hasAnyActiveEwallet = isShopeePayEnabled || isDanaEnabled || isLinkAjaEnabled || isOvoEnabled || isGopayEnabled;

    final isBankTransferEnabled = config != null ? (config['bank_transfer_enabled'] != false) : true;

    final hasOtherDirectMethod = paymentMethods.any((m) {
      final code = (m['code'] ?? '').toString().toUpperCase();
      return code != 'CASH' && code != 'QRIS' && m['is_active'] != false;
    });
    final isOtherEnabled = hasAnyActiveEwallet || isBankTransferEnabled || hasOtherDirectMethod;

    paymentMethodsAsync.whenData((methods) {
      if (!_methodInitialized && methods.isNotEmpty) {
        _methodInitialized = true;
        if (isCashEnabled) {
          final cashMethod = methods.where((m) => (m['code'] ?? '').toString().toUpperCase() == 'CASH').firstOrNull;
          _selectedMethodId = cashMethod?['id'] as int?;
          _selectedMethodCode = 'CASH';
          _selectedMethodName = cashMethod?['name'] ?? 'Tunai';
        } else if (isOtherEnabled) {
          final otherMethod = methods.where((m) {
            final code = (m['code'] ?? '').toString().toUpperCase();
            return code != 'CASH' && code != 'QRIS' && m['is_active'] != false;
          }).firstOrNull;
          if (otherMethod != null) {
            _selectedMethodId = otherMethod['id'] as int?;
            _selectedMethodCode = (otherMethod['code'] ?? 'TRANSFER').toString().toUpperCase();
            _selectedMethodName = otherMethod['name'] ?? 'Pembayaran Lainnya';
          } else if (isBankTransferEnabled) {
            _selectedMethodId = null;
            _selectedMethodCode = 'TRANSFER';
            _selectedMethodName = 'Transfer Bank';
          }
        } else if (isQrisPaymentAvailable) {
          final resolvedQris = methods.where((m) => (m['code'] ?? '').toString().toUpperCase() == 'QRIS').firstOrNull;
          _selectedMethodId = resolvedQris?['id'] as int?;
          _selectedMethodCode = 'QRIS';
          _selectedMethodName = 'QRIS';
        }
      }
    });

    if (_completedResult != null) {
      return PopScope<PaymentResult>(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          Navigator.pop(context, _completedResult);
        },
        child: Scaffold(
          backgroundColor: const Color(0xFFFFFFFF),
          appBar: AppBar(
            backgroundColor: const Color(0xFFFFFFFF),
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.close_rounded, color: Color(0xFF0F172A)),
              onPressed: () => Navigator.pop(context, _completedResult),
            ),
            title: const Text(
              'Pembayaran Sukses',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
          body: _buildSuccessView(context, _completedResult!),
        ),
      );
    }

    final isTablet = context.isTablet;
    // Default: The Unified Universal Review & Pay Gateway
    return PopScope<PaymentResult>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _isProcessing) return;
        Navigator.pop(
          context,
          _completedResult ?? const PaymentResult(status: PaymentStatus.cancelled),
        );
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: isTablet ? AppColors.canvas : AppColors.surface,
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: isTablet
              ? Center(
                  child: Tooltip(
                    message: 'Batalkan Pembayaran',
                    child: InkWell(
                      onTap: _isProcessing
                          ? null
                          : () {
                              Navigator.pop(
                                context,
                                _completedResult ??
                                    const PaymentResult(
                                      status: PaymentStatus.cancelled,
                                    ),
                              );
                            },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        key: const Key('payment_tablet_back_button'),
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.canvas,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.hairlineBorder),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.chevron_left_rounded,
                          size: 20,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ),
                  ),
                )
              : IconButton(
                  icon: const Icon(Icons.arrow_back, color: AppColors.obsidian),
                  tooltip: 'Batalkan Pembayaran',
                  onPressed: _isProcessing
                      ? null
                      : () {
                          Navigator.pop(
                            context,
                            _completedResult ??
                                const PaymentResult(
                                  status: PaymentStatus.cancelled,
                                ),
                          );
                        },
                ),
          title: Text(ctx.pageHeaderTitle),
          centerTitle: false,
        ),
        body: Stack(
          children: [
            SafeArea(
              child: Column(
                children: [
              // Vertically Centered Tagihan + Rp Amount + Detail Link
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        ctx.tagihanLabel,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Rp${CurrencyFormatter.formatNumber(amountDue)}',
                        style: TextStyle(
                          fontSize: context.isTablet ? 44 : 40,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF111111),
                          letterSpacing: context.isTablet ? -0.8 : -0.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (ctx.transactionType == PaymentTransactionType.exchange) ...[
                        const SizedBox(height: 8),
                        if (ctx.bookingCode != null && ctx.bookingCode!.isNotEmpty)
                          Text(
                            ctx.bookingCode!,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        if (ctx.deviceName != null && ctx.deviceName!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Text(
                              ctx.deviceName!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: _isProcessing
                            ? null
                            : () => _showDetailSewaSheet(
                                  context,
                                  ctx,
                                  amountDue,
                                  isCashEnabled: isCashEnabled,
                                  paymentMethods: paymentMethods,
                                ),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          child: Text(
                            ctx.detailLinkText,
                            style: TextStyle(
                              fontSize: isTablet ? 13.5 : 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.accentPressed,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Bottom Action Buttons: Dynamically filtered based on toggles
              Padding(
                padding: EdgeInsets.fromLTRB(
                  context.isTablet ? 32 : 20,
                  0,
                  context.isTablet ? 32 : 20,
                  context.isTablet ? 32 : 28,
                ),
                child: ResponsiveContentBox(
                  maxWidth: 420,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildShiftWarningSlot(
                        context,
                        effectiveBranchId,
                        currentShiftAsync,
                      ),
                    Builder(
                      builder: (context) {
                        final hasAnyActiveMethod = isCashEnabled ||
                            isQrisPaymentAvailable ||
                            isOtherEnabled;
                        if (!hasAnyActiveMethod) {
                          return Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFEF4444)),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.info_outline_rounded, color: Color(0xFFDC2626), size: 18),
                                SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Tidak ada metode pembayaran aktif.',
                                    style: TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        final activeCards = <Widget>[
                          Expanded(
                            child: _buildBottomMethodCard(
                              cardKey: const Key('payment_method_card_qris'),
                              title: 'QRIS',
                              subtitle: isQrisPaymentAvailable
                                  ? null
                                  : (isQrisEnabled
                                        ? 'QRIS belum diunggah'
                                        : 'Tidak tersedia'),
                              enabled: isQrisPaymentAvailable && !_isProcessing,
                              customIcon: _buildQrisLogoWidget(
                                muted: !isQrisPaymentAvailable,
                              ),
                              onTap: isQrisPaymentAvailable && !_isProcessing
                                  ? () {
                                      final qMethod = paymentMethods
                                          .where(
                                            (m) =>
                                                (m['code'] ?? '')
                                                    .toString()
                                                    .toUpperCase() ==
                                                'QRIS',
                                          )
                                          .firstOrNull;
                                      _selectedMethodId =
                                          qMethod?['id'] as int?;
                                      _selectedMethodCode = 'QRIS';
                                      _selectedMethodName = 'QRIS';
                                      _selectedQrisImageUrl = qrisImageUrl;
                                      _isDynamicQrisEnabled =
                                          isDynamicQrisEnabled;
                                      _qrisRawPayload = qrisRawPayload;
                                      _showQrisSheet(context, ctx, amountDue);
                                    }
                                  : null,
                            ),
                          ),
                        ];

                        if (isCashEnabled) {
                          activeCards.add(
                            Expanded(
                              child: _buildBottomMethodCard(
                                cardKey: const Key('payment_method_card_cash'),
                                title: 'Tunai',
                                enabled: !_isProcessing,
                                customIcon: _buildCashBillIconWidget(),
                                onTap: _isProcessing
                                    ? null
                                    : () {
                                        final cashMethod = paymentMethods.where((m) => (m['code'] ?? '').toString().toUpperCase() == 'CASH').firstOrNull;
                                        _selectedMethodId = cashMethod?['id'] as int?;
                                        _selectedMethodCode = 'CASH';
                                        _selectedMethodName = cashMethod?['name'] ?? 'Tunai';
                                        _cashReceivedController.text = _formatEditableAmount(amountDue);
                                        _showCashSheet(context, ctx, amountDue);
                                      },
                              ),
                            ),
                          );
                        }

                        if (isOtherEnabled) {
                          activeCards.add(
                            Expanded(
                              child: _buildBottomMethodCard(
                                cardKey: const Key('payment_method_card_other'),
                                title: 'Lainnya',
                                enabled: !_isProcessing,
                                customIcon: _buildOptionIconWidget(),
                                onTap: _isProcessing
                                    ? null
                                    : () {
                                        if (_selectedEwallet.isNotEmpty) {
                                          _applySelectedPaymentOption(_selectedEwallet, paymentMethods);
                                        } else {
                                          final otherMethod = paymentMethods.where((m) {
                                            final code = (m['code'] ?? '').toString().toUpperCase();
                                            return code != 'CASH' && code != 'QRIS';
                                          }).firstOrNull;
                                          _selectedMethodId = otherMethod?['id'] as int?;
                                          _selectedMethodCode = otherMethod?['code']?.toString().toUpperCase() ?? 'TRANSFER';
                                          _selectedMethodName = otherMethod?['name'] ?? 'Pembayaran Lainnya';
                                        }
                                        _showEwalletSheet(
                                          context,
                                          ctx,
                                          amountDue,
                                          paymentMethods,
                                          isEwalletMasterEnabled: isEwalletMasterEnabled,
                                          isBankTransferEnabled: isBankTransferEnabled,
                                          isShopeePayEnabled: isShopeePayEnabled,
                                          isDanaEnabled: isDanaEnabled,
                                          isLinkAjaEnabled: isLinkAjaEnabled,
                                          isOvoEnabled: isOvoEnabled,
                                          isGopayEnabled: isGopayEnabled,
                                        );
                                      },
                              ),
                            ),
                          );
                        }

                        return Row(
                          children: [
                            for (int i = 0; i < activeCards.length; i++) ...[
                              if (i > 0) const SizedBox(width: 12),
                              activeCards[i],
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              ),
            ],
          ),
        ),
            if (_isProcessing)
              Positioned.fill(
                key: const Key('payment_processing_overlay'),
                child: AbsorbPointer(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.25),
                    alignment: Alignment.center,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 18,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 26,
                            height: 26,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Memproses pembayaran...',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // BOTTOM METHOD BUTTONS (CARD STYLE WITH BLACK BORDER)
  // =========================================================================
  Widget _buildBottomMethodCard({
    Key? cardKey,
    required String title,
    String? subtitle,
    bool enabled = true,
    required Widget customIcon,
    required VoidCallback? onTap,
  }) {
    final textColor = enabled ? Colors.black : const Color(0xFF94A3B8);
    return InkWell(
      key: cardKey,
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          color: enabled ? Colors.white : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: enabled ? Colors.black : const Color(0xFFE2E8F0),
            width: enabled ? 1.5 : 1.0,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            customIcon,
            const SizedBox(height: 4),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: context.isTablet ? 10.5 : 9.5,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
            if (subtitle != null && subtitle.isNotEmpty) ...[
              const SizedBox(height: 1),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQrisLogoWidget({bool muted = false}) {
    return SvgPicture.asset(
      'assets/logos/QRIS Logo - Black - zonalogo.com.svg',
      height: 22,
      fit: BoxFit.contain,
      colorFilter: muted
          ? const ColorFilter.mode(Color(0xFF94A3B8), BlendMode.srcIn)
          : null,
    );
  }

  Widget _buildCashBillIconWidget() {
    return SvgPicture.asset(
      'assets/logos/cash-stack-svgrepo-com.svg',
      height: 24,
      width: 24,
      fit: BoxFit.contain,
    );
  }

  Widget _buildOptionIconWidget() {
    return SvgPicture.asset(
      'assets/logos/option-svgrepo-com.svg',
      height: 22,
      width: 22,
      fit: BoxFit.contain,
    );
  }

  void _showAdaptivePaymentModal(
    BuildContext context, {
    required WidgetBuilder builder,
  }) {
    if (context.isTablet) {
      showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: AppColors.canvas,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 12,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: AppColors.hairlineBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: builder(dialogContext),
          ),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: builder,
    );
  }

  // =========================================================================
  // BOTTOM SHEET 1: DETAIL SEWA
  // =========================================================================
  void _showDetailSewaSheet(
    BuildContext context,
    PaymentContext ctx,
    double amountDue, {
    required bool isCashEnabled,
    required List<Map<String, dynamic>> paymentMethods,
  }) {
    var submitted = false;
    _showAdaptivePaymentModal(
      context,
      builder: (sheetContext) => PaymentDetailSheet(
        ctx: ctx,
        amountDue: amountDue,
        watchShiftForBranch: _watchShiftForBranch,
        requiresOpenShift: _requiresOpenShift,
        buildShiftWarningBanner: _buildShiftWarningBanner,
        onConfirmPayment: () {
          if (submitted) return;
          submitted = true;
          Navigator.pop(sheetContext);
          if (!isCashEnabled) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Pembayaran Tunai dinonaktifkan. Silakan pilih metode pembayaran lain yang aktif.',
                ),
                backgroundColor: AppColors.danger,
              ),
            );
            return;
          }
          final cashMethod = paymentMethods
              .where(
                (m) => (m['code'] ?? '').toString().toUpperCase() == 'CASH',
              )
              .firstOrNull;
          _selectedMethodId = cashMethod?['id'] as int?;
          _selectedMethodCode = 'CASH';
          _selectedMethodName = cashMethod?['name'] ?? 'Tunai';
          _cashReceivedController.text = _formatEditableAmount(amountDue);
          _showCashSheet(context, ctx, amountDue);
        },
      ),
    );
  }

  // =========================================================================
  // BOTTOM SHEET 2: PEMBAYARAN TUNAI
  // =========================================================================
  void _showCashSheet(
    BuildContext context,
    PaymentContext ctx,
    double amountDue,
  ) {
    var submitted = false;
    _showAdaptivePaymentModal(
      context,
      builder: (sheetContext) => PaymentCashSheet(
        ctx: ctx,
        amountDue: amountDue,
        cashReceivedController: _cashReceivedController,
        isProcessing: _isProcessing,
        formatEditableAmount: _formatEditableAmount,
        watchShiftForBranch: _watchShiftForBranch,
        requiresOpenShift: _requiresOpenShift,
        buildShiftWarningBanner: _buildShiftWarningBanner,
        onCashInputChanged: () {
          if (mounted) setState(() {});
        },
        onProcessPayment: () async {
          if (submitted) return;
          submitted = true;
          Navigator.pop(sheetContext);
          await _executePaymentProcess(amountDue);
        },
      ),
    );
  }

  // =========================================================================
  // BOTTOM SHEET 3: QRIS STATIS & DINAMIS
  // =========================================================================
  void _showQrisSheet(
    BuildContext context,
    PaymentContext ctx,
    double amountDue,
  ) {
    final isDynamic = _isDynamicQrisEnabled &&
        _qrisRawPayload != null &&
        QrisService.isValidQrisPayload(_qrisRawPayload);
    final String? dynamicPayload = isDynamic
        ? QrisService.generateDynamicQris(_qrisRawPayload!, amountDue.round())
        : null;
    final String? staticPayload =
        !isDynamic && QrisService.isValidQrisPayload(_qrisRawPayload)
            ? _qrisRawPayload!.trim()
            : null;

    var submitted = false;
    _showAdaptivePaymentModal(
      context,
      builder: (sheetContext) => PaymentQrisSheet(
        ctx: ctx,
        amountDue: amountDue,
        isDynamic: isDynamic,
        dynamicPayload: dynamicPayload,
        staticPayload: staticPayload,
        selectedQrisImageUrl: _selectedQrisImageUrl,
        isProcessing: _isProcessing,
        nonCashReferenceSection: _buildNonCashReferenceSection(),
        watchShiftForBranch: _watchShiftForBranch,
        requiresOpenShift: _requiresOpenShift,
        buildShiftWarningBanner: _buildShiftWarningBanner,
        onProcessPayment: () async {
          if (submitted) return;
          submitted = true;
          Navigator.pop(sheetContext);
          await _executePaymentProcess(amountDue);
        },
      ),
    );
  }

  // =========================================================================
  // BOTTOM SHEET 4: PEMBAYARAN LAINNYA
  // =========================================================================
  void _showEwalletSheet(
    BuildContext context,
    PaymentContext ctx,
    double amountDue,
    List<Map<String, dynamic>> paymentMethods, {
    required bool isEwalletMasterEnabled,
    required bool isBankTransferEnabled,
    required bool isShopeePayEnabled,
    required bool isDanaEnabled,
    required bool isLinkAjaEnabled,
    required bool isOvoEnabled,
    required bool isGopayEnabled,
  }) {
    var submitted = false;
    _showAdaptivePaymentModal(
      context,
      builder: (sheetContext) => PaymentEwalletBankSheet(
        ctx: ctx,
        paymentMethods: paymentMethods,
        isEwalletMasterEnabled: isEwalletMasterEnabled,
        isBankTransferEnabled: isBankTransferEnabled,
        isShopeePayEnabled: isShopeePayEnabled,
        isDanaEnabled: isDanaEnabled,
        isLinkAjaEnabled: isLinkAjaEnabled,
        isOvoEnabled: isOvoEnabled,
        isGopayEnabled: isGopayEnabled,
        isProcessing: _isProcessing,
        getSelectedOption: () => _selectedEwallet,
        onSelectOption: (id) {
          _selectedEwallet = id;
          _applySelectedPaymentOption(id, paymentMethods);
        },
        nonCashReferenceSection: _buildNonCashReferenceSection(),
        watchShiftForBranch: _watchShiftForBranch,
        requiresOpenShift: _requiresOpenShift,
        buildShiftWarningBanner: _buildShiftWarningBanner,
        onProcessPayment: () async {
          if (submitted) return;
          submitted = true;
          Navigator.pop(sheetContext);
          await _executePaymentProcess(amountDue);
        },
      ),
    );
  }

  String _mapProviderToCode(String id) {
    final cleanId = id.replaceAll('!', '').trim().toUpperCase();
    switch (cleanId) {
      case 'SHOPEEPAY':
        return 'SHOPEEPAY';
      case 'DANA':
        return 'DANA';
      case 'GOPAY':
        return 'GOPAY';
      case 'OVO':
        return 'OVO';
      case 'LINKAJA':
        return 'LINKAJA';
      case 'BCA':
        return 'BCA';
      case 'MANDIRI':
        return 'MANDIRI';
      case 'BRI':
        return 'BRI';
      case 'BNI':
        return 'BNI';
      default:
        return 'TRANSFER';
    }
  }

  void _applySelectedPaymentOption(
    String optionId,
    List<Map<String, dynamic>> paymentMethods,
  ) {
    final targetCode = _mapProviderToCode(optionId);
    final matched = paymentMethods.where((m) {
      final code = (m['code'] ?? '').toString().toUpperCase();
      final name = (m['name'] ?? '').toString().toUpperCase();
      return code == targetCode || name.contains(targetCode);
    }).firstOrNull;

    if (matched != null) {
      _selectedMethodId = matched['id'] as int?;
      _selectedMethodCode = (matched['code'] ?? targetCode)
          .toString()
          .toUpperCase();
      _selectedMethodName = matched['name'] ?? optionId;
    } else {
      const bankCodes = {'BCA', 'MANDIRI', 'BRI', 'BNI', 'TRANSFER'};
      final transferMethod = bankCodes.contains(targetCode)
          ? paymentMethods
                .where(
                  (m) =>
                      (m['code'] ?? '').toString().toUpperCase() == 'TRANSFER',
                )
                .firstOrNull
          : null;
      _selectedMethodId = transferMethod?['id'] as int?;
      _selectedMethodCode = targetCode;
      _selectedMethodName = optionId;
    }
  }

  // =========================================================================
  // EXECUTE PAYMENT TRANSACTION
  // =========================================================================
  Future<void> _executePaymentProcess(double amountDue) async {
    if (_isProcessing) return;
    final bizState = ref.read(businessProvider);
    final effectiveBranchId = widget.paymentContext.branchId ?? bizState.activeBranchId;
    final settingsAsync = ref.read(paymentSettingsProvider(effectiveBranchId));
    final config = (settingsAsync.value?['config'] as Map<String, dynamic>?) ??
                   (settingsAsync.value?['data']?['config'] as Map<String, dynamic>?);
    final resolvedBranchMethods =
        ref.read(paymentMethodsForBranchProvider(effectiveBranchId)).value ??
        (ref.read(paymentMethodsProvider.exists)
            ? ref.read(paymentMethodsProvider).value
            : null) ??
        const <Map<String, dynamic>>[];

    if (config != null) {
      if (_selectedMethodCode == 'CASH' && config['cash_enabled'] == false) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Metode pembayaran Tunai dinonaktifkan oleh pengaturan toko.'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }
      if (_selectedMethodCode == 'QRIS') {
        final methods = resolvedBranchMethods;
        final qMethod = methods
            .where((m) => (m['code'] ?? '').toString().toUpperCase() == 'QRIS')
            .firstOrNull;
        final qrisUrl =
            (config['qris_image_url'] ?? qMethod?['qris_image_url'] ?? '')
                .toString()
                .trim();
        final qrisPath = (config['qris_image_path'] ?? '').toString().trim();
        final qrisPayload =
            (config['qris_raw_payload'] ?? qMethod?['qris_raw_payload'] ?? '')
                .toString()
                .trim();
        final hasQris = qrisUrl.isNotEmpty ||
            qrisPath.isNotEmpty ||
            config['has_qris_image'] == true ||
            qrisPayload.isNotEmpty ||
            bizState.hasQrisImage;
        if (config['qris_statis_enabled'] == false ||
            config['is_qris_enabled'] == false ||
            !hasQris) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Metode pembayaran QRIS belum diunggah atau dinonaktifkan oleh pengaturan toko.',
              ),
              backgroundColor: AppColors.danger,
            ),
          );
          return;
        }
      }
      final cleanMethod = _selectedMethodCode.toUpperCase();
      if (['SHOPEEPAY', 'DANA', 'GOPAY', 'OVO', 'LINKAJA'].contains(cleanMethod)) {
        if (config['ewallet_enabled'] == false) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Metode pembayaran Dompet Digital dinonaktifkan oleh pengaturan toko.'),
              backgroundColor: AppColors.danger,
            ),
          );
          return;
        }
        final providers = (config['ewallet_providers'] as Map<String, dynamic>?) ?? {};
        final providerKey = cleanMethod.toLowerCase();
        if (providers.containsKey(providerKey) && providers[providerKey] == false) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Metode pembayaran $_selectedMethodName sedang dinonaktifkan.'),
              backgroundColor: AppColors.danger,
            ),
          );
          return;
        }
      } else if (['BCA', 'MANDIRI', 'BRI', 'BNI', 'TRANSFER'].contains(cleanMethod)) {
        if (config['bank_transfer_enabled'] == false) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Metode pembayaran Transfer Bank dinonaktifkan oleh pengaturan toko.'),
              backgroundColor: AppColors.danger,
            ),
          );
          return;
        }
      }
    }

    setState(() => _isProcessing = true);

    try {
      final isCash = _selectedMethodCode == 'CASH';
      final effectiveAmountToPay =
          isCash ? amountDue.roundToDouble() : amountDue;
      final cashReceived = isCash
          ? CurrencyFormatter.parse(_cashReceivedController.text)
          : effectiveAmountToPay;

      final methods = resolvedBranchMethods;
      int? resolvedMethodId = _selectedMethodId;
      if (resolvedMethodId == null && methods.isNotEmpty) {
        final target = _selectedMethodCode.trim().toUpperCase();
        final match = methods
            .where((m) => (m['code'] ?? '').toString().toUpperCase() == target)
            .firstOrNull;
        resolvedMethodId = match?['id'] as int?;
      }
      final trimmedExternalRef = _externalRefController.text.trim();
      final trimmedNotes = _notesController.text.trim();
      final attemptSignature = [
        widget.paymentContext.transactionType.name,
        widget.paymentContext.bookingId ?? '',
        effectiveBranchId ?? '',
        resolvedMethodId ?? '',
        _selectedMethodCode,
        effectiveAmountToPay,
        cashReceived,
        trimmedExternalRef,
        trimmedNotes,
      ].join('|');
      // Keep an explicit caller-supplied key on the first attempt, then rotate
      // via signature if the cashier edits method, amount, or reference after failure.
      if (_attemptIdempotencySignature == null &&
          _attemptIdempotencyKey != null) {
        _attemptIdempotencySignature = attemptSignature;
      } else {
        final resolvedKey = IdempotencyHelper.resolveForSignature(
          currentKey: _attemptIdempotencyKey,
          currentSignature: _attemptIdempotencySignature,
          signature: attemptSignature,
        );
        _attemptIdempotencyKey = resolvedKey.key;
        _attemptIdempotencySignature = resolvedKey.signature;
      }
      final repo = ref.read(paymentRepositoryProvider);
      final result = await runWithShiftRecovery<PaymentResult>(
        context: context,
        ref: ref,
        branchId: effectiveBranchId,
        branchName: widget.paymentContext.branchName,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isProcessing = !isModalOpen);
        },
        action: () => repo.executePayment(
          context: widget.paymentContext,
          paymentMethodId: resolvedMethodId,
          paymentMethodCode: _selectedMethodCode,
          paymentMethodName: _selectedMethodName,
          amountToPay: effectiveAmountToPay,
          cashReceived: cashReceived,
          notes: trimmedNotes.isNotEmpty ? trimmedNotes : null,
          idempotencyKey: _attemptIdempotencyKey!,
          externalReference:
              !isCash && trimmedExternalRef.isNotEmpty
                  ? trimmedExternalRef
                  : null,
        ),
      );
      _attemptIdempotencyKey = null;
      _attemptIdempotencySignature = null;

      widget.onPaymentSuccess?.call();

      if (!mounted) return;

      if (widget.paymentContext.transactionType == PaymentTransactionType.exchange) {
        Navigator.pop(context, result);
        return;
      }

      setState(() {
        _isProcessing = false;
        _completedResult = result;
      });
    } on ShiftRecoveryCancelledException {
      if (!mounted) return;
      setState(() => _isProcessing = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      final readableError = ApiClient.extractErrorMessage(e);
      final errorCode = ApiClient.extractErrorCode(e);
      final errorStr = readableError.toLowerCase();
      if (e is DioException && e.response?.statusCode == 422) {
        final (dialogIcon, dialogTitle) = _resolve422DialogHeader(
          errorCode: errorCode,
          errorLower: errorStr,
          transactionType: widget.paymentContext.transactionType,
        );
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                Icon(dialogIcon, color: AppColors.danger),
                const SizedBox(width: 8),
                Expanded(child: Text(dialogTitle)),
              ],
            ),
            content: Text(readableError),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Mengerti'),
              ),
            ],
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memproses pembayaran: $readableError'),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted && _completedResult == null) {
        setState(() => _isProcessing = false);
      }
    }
  }

  (IconData, String) _resolve422DialogHeader({
    required String? errorCode,
    required String errorLower,
    required PaymentTransactionType transactionType,
  }) {
    if (errorLower.contains('pin manager') ||
        errorLower.contains('manager_pin') ||
        errorLower.contains('otorisasi')) {
      return (Icons.lock_outline_rounded, 'Otorisasi Manager Diperlukan');
    }
    if (errorCode == 'BRANCH_REQUIRED') {
      return (Icons.store_mall_directory_outlined, 'Cabang Belum Dipilih');
    }
    final isAvailabilityError =
        errorLower.contains('jadwal') ||
        errorLower.contains('stok') ||
        errorLower.contains('bentrok') ||
        errorLower.contains('tersedia') ||
        errorLower.contains('overlap') ||
        transactionType == PaymentTransactionType.booking ||
        transactionType == PaymentTransactionType.extension ||
        transactionType == PaymentTransactionType.exchange;
    if (isAvailabilityError) {
      return (Icons.event_busy_rounded, 'Jadwal / Stok Tidak Tersedia');
    }
    return (Icons.error_outline_rounded, 'Transaksi Tidak Dapat Diproses');
  }

  String _normalizePaymentMethodDisplayName(String? name, String? code) {
    final raw = (name ?? code ?? '').trim();
    if (raw.isEmpty) return 'Tunai';
    if (code?.toUpperCase() == 'QRIS' ||
        raw.toUpperCase().contains('QRIS')) {
      return 'QRIS';
    }
    return raw;
  }

  Widget _buildSuccessView(BuildContext context, PaymentResult result) {
    final methodCode = (result.paymentMethodCode ?? _selectedMethodCode).toUpperCase();
    final rawMethodName = result.paymentMethodName ?? _selectedMethodName;
    final displayMethodName = _normalizePaymentMethodDisplayName(rawMethodName, methodCode);
    final isCash = methodCode == 'CASH' || rawMethodName.toLowerCase().contains('tunai');
    final ctx = widget.paymentContext;
    final isDp = ctx.isDownPayment || result.status == PaymentStatus.partial;

    return PaymentSuccessView(
      result: result,
      displayMethodName: displayMethodName,
      isCash: isCash,
      isDownPayment: isDp,
      isHandoverSettlement: ctx.isHandoverSettlement,
      contractTotalAmount: ctx.effectiveContractTotal,
      remainingBalance: ctx.remainingAfterCurrentPayment,
      onPrintReceipt: () => _printPaymentReceipt(result),
      onShareReceipt: () => _printPaymentReceipt(result, autoShareOnOpen: true),
      onDone: () => Navigator.pop(context, result),
    );
  }

  Widget _buildNonCashReferenceSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFDE68A)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFFB45309)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pastikan dana telah masuk ke mutasi/notifikasi merchant sebelum konfirmasi.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: Color(0xFF92400E),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('external_reference_input'),
          controller: _externalRefController,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'No. Referensi / Approval (Opsional)',
            hintText: 'Contoh: APR-99812 / Kode mutasi bank',
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
        ),
      ],
    );
  }

  void _printPaymentReceipt(PaymentResult result, {bool autoShareOnOpen = false}) {
    try {
      final printerSettings = ref.read(printerProvider).settings;
      final authState = ref.read(authProvider);
      final bizState = ref.read(businessProvider);
      final ctx = widget.paymentContext;
      final rawCashierName = authState.user?['name']?.toString().trim();
      final effectiveResult =
          (result.paymentMethodName != null &&
                  result.paymentMethodName!.trim().isNotEmpty)
              ? result
              : PaymentResult(
                  status: result.status,
                  transactionCode: result.transactionCode,
                  receiptNumber: result.receiptNumber,
                  amountPaid: result.amountPaid,
                  cashReceived: result.cashReceived,
                  cashChange: result.cashChange,
                  paymentMethodCode: result.paymentMethodCode,
                  paymentMethodName: _selectedMethodName,
                  responseData: result.responseData,
                  errorMessage: result.errorMessage,
                );

      final document = ReceiptDocumentData.fromTransaction(
        business: bizState,
        paymentContext: ctx,
        paymentResult: effectiveResult,
        settings: printerSettings,
        fallbackCashierName: rawCashierName,
        isReprint: false,
      );

      showDialog(
        context: context,
        builder: (dCtx) => ThermalReceiptPreviewDialog.fromDocument(
          title: 'Struk Pembayaran POS',
          document: document,
          autoShareOnOpen: autoShareOnOpen,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mencetak struk: $e'), backgroundColor: AppColors.danger),
      );
    }
  }
}
