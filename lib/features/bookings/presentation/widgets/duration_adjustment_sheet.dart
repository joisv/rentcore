import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../core/utils/idempotency_helper.dart';
import '../../../cashier/utils/shift_recovery_helper.dart';
import '../../../payments/models/payment_context.dart';
import '../../../payments/presentation/payment_page.dart';
import '../../../vouchers/providers/voucher_provider.dart';
import '../../providers/booking_provider.dart';
import '../../utils/duration_adjustment_calculator.dart';
import '../rental_queue_actions.dart';

export '../../utils/duration_adjustment_calculator.dart';

/// Opens the duration adjustment modal (`+ Tambah Jam` / `- Kurangi Jam`).
void showDurationAdjustmentSheet(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> item, {
  VoidCallback? onRefresh,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFFFFFFFF),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => _DurationAdjustmentSheetBody(
      item: item,
      parentContext: context,
      onRefresh: onRefresh,
    ),
  );
}

class _DurationAdjustmentSheetBody extends ConsumerStatefulWidget {
  final Map<String, dynamic> item;
  final BuildContext parentContext;
  final VoidCallback? onRefresh;

  const _DurationAdjustmentSheetBody({
    required this.item,
    required this.parentContext,
    this.onRefresh,
  });

  @override
  ConsumerState<_DurationAdjustmentSheetBody> createState() =>
      _DurationAdjustmentSheetBodyState();
}

class _DurationAdjustmentSheetBodyState
    extends ConsumerState<_DurationAdjustmentSheetBody> {
  late final int _bookingId;
  late final String _bookingCode;
  late final String _customerName;
  late final DateTime? _currentEndAt;
  late final List<DurationAdjustmentTarget> _targets;
  late final dynamic _rawBranchId;
  late final int? _rawCustomerId;
  late final double _alreadyPaidNet;
  late final double _originalTotalBill;

  int _selectedTargetIndex = 0;
  String _direction = 'increase';
  int? _selectedHours;
  int _multiplier = 1;
  bool _showMultiplierClampWarning = false;
  bool _isSubmitting = false;
  bool _isValidatingVoucher = false;
  String? _appliedVoucherCode;
  int? _appliedVoucherId;
  double _appliedVoucherDiscount = 0.0;
  String? _voucherFeedbackMessage;
  bool _isVoucherFeedbackError = false;
  String? _submitIdempotencyKey;
  String? _submitAttemptSignature;
  int _voucherValidationSeq = 0;

  final _pinController = TextEditingController();
  final _reasonController = TextEditingController();
  final _voucherController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _bookingId = (item['id'] as num).toInt();
    _bookingCode = item['booking_code']?.toString() ?? '#$_bookingId';
    final customer = (item['customer'] as Map?) ?? {};
    _customerName = customer['name']?.toString() ?? 'Pelanggan';

    final resolvedModel = DurationAdjustmentCalculator.resolvePrimaryModel(
      item,
    );
    _currentEndAt = DurationAdjustmentCalculator.parseBookingEndAt(item);
    _targets = DurationAdjustmentCalculator.buildTargets(item, resolvedModel);
    _rawBranchId =
        item['affiliate_id'] ??
        item['branch_id'] ??
        (item['affiliate'] as Map?)?['id'];
    _rawCustomerId =
        (item['customer_id'] as num?)?.toInt() ??
        ((item['customer'] as Map?)?['id'] as num?)?.toInt();
    _alreadyPaidNet = DurationAdjustmentCalculator.calculateAlreadyPaidNet(
      item,
    );
    _originalTotalBill = CurrencyFormatter.parse(
      item['total_bill'] ?? item['total_amount'] ?? 0,
    );
  }

  @override
  void dispose() {
    _pinController.dispose();
    _reasonController.dispose();
    _voucherController.dispose();
    super.dispose();
  }

  Future<void> _validateExtensionVoucherForSubtotal(
    double targetSubtotal, {
    String? codeOverride,
  }) async {
    final codeToValidate =
        (codeOverride ?? _appliedVoucherCode ?? _voucherController.text)
            .trim()
            .toUpperCase();
    if (codeToValidate.isEmpty || targetSubtotal <= 0) {
      _voucherValidationSeq++;
      setState(() {
        _appliedVoucherCode = null;
        _appliedVoucherId = null;
        _appliedVoucherDiscount = 0.0;
        _voucherFeedbackMessage = null;
        _isVoucherFeedbackError = false;
        _isValidatingVoucher = false;
      });
      return;
    }

    final seq = ++_voucherValidationSeq;
    setState(() {
      _isValidatingVoucher = true;
      // Drop the previous subtotal's discount so a stale value can never be submitted.
      _appliedVoucherDiscount = 0.0;
      _voucherFeedbackMessage = null;
      _isVoucherFeedbackError = false;
    });

    try {
      final voucherRepo = ref.read(voucherRepositoryProvider);
      final result = await voucherRepo.validateVoucher(
        codeToValidate,
        targetSubtotal,
        branchId: _rawBranchId,
        customerId: _rawCustomerId,
      );
      if (!mounted || seq != _voucherValidationSeq) return;
      final calcDiscount = CurrencyFormatter.parse(
        result['calculated_discount'] ?? result['discount_amount'] ?? 0,
      );
      final clamped = calcDiscount.clamp(0.0, targetSubtotal);
      final resolvedCode = (result['code']?.toString() ?? codeToValidate)
          .trim()
          .toUpperCase();
      setState(() {
        _appliedVoucherCode = resolvedCode;
        _appliedVoucherId = (result['voucher_id'] as num?)?.toInt();
        _appliedVoucherDiscount = clamped;
        _voucherController.text = resolvedCode;
        _voucherFeedbackMessage =
            'Voucher $resolvedCode diterapkan (-${CurrencyFormatter.format(clamped)})';
        _isVoucherFeedbackError = false;
        _isValidatingVoucher = false;
      });
    } catch (e) {
      if (!mounted || seq != _voucherValidationSeq) return;
      final readableError = ApiClient.extractErrorMessage(
        e,
        fallback: e.toString().replaceAll('Exception: ', ''),
      );
      setState(() {
        _appliedVoucherCode = null;
        _appliedVoucherId = null;
        _appliedVoucherDiscount = 0.0;
        _voucherFeedbackMessage = readableError;
        _isVoucherFeedbackError = true;
        _isValidatingVoucher = false;
      });
    }
  }

  void _showParentSnackBar(String message, {Color? backgroundColor}) {
    if (!widget.parentContext.mounted) return;
    ScaffoldMessenger.of(widget.parentContext).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: backgroundColor),
    );
  }

  DurationOption? _pickDefaultExtendOption(
    List<DurationOption> allDurationOptions,
  ) {
    if (allDurationOptions.isEmpty) return null;
    if (_selectedHours != null) {
      final match = allDurationOptions
          .where((o) => o.hours == _selectedHours)
          .firstOrNull;
      if (match != null) return match;
    }
    final explicitTiers = allDurationOptions
        .where((o) => !o.isQuickHour)
        .toList();
    final dayTier = explicitTiers.where((o) => o.hours == 24).firstOrNull;
    if (dayTier != null) return dayTier;
    if (explicitTiers.isNotEmpty) return explicitTiers.first;
    return allDurationOptions.first;
  }

  void _clearAppliedVoucher() {
    _voucherValidationSeq++;
    _appliedVoucherCode = null;
    _appliedVoucherId = null;
    _appliedVoucherDiscount = 0.0;
    _voucherFeedbackMessage = null;
    _isVoucherFeedbackError = false;
    _isValidatingVoucher = false;
    _voucherController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final activeTarget = _targets[_selectedTargetIndex];
    final isIncrease = _direction == 'increase';

    final allDurationOptions =
        DurationAdjustmentCalculator.durationOptionsForTarget(
          activeTarget.model,
          fallbackCurrentPrice: activeTarget.currentPrice,
          fallbackCurrentHours: activeTarget.currentDurationHours,
        );

    final validReductionOptions = allDurationOptions
        .where(
          (opt) => DurationAdjustmentCalculator.isOptionValidForReduction(
            opt,
            activeTarget,
            _currentEndAt,
            now,
          ),
        )
        .toList();

    final hasValidReductionOptions =
        isIncrease || validReductionOptions.isNotEmpty;

    if (isIncrease) {
      if (_selectedHours == null ||
          !allDurationOptions.any((o) => o.hours == _selectedHours)) {
        _selectedHours = _pickDefaultExtendOption(allDurationOptions)?.hours ?? 6;
      }
    } else if (validReductionOptions.isNotEmpty) {
      final currentIsValid =
          _selectedHours != null &&
          validReductionOptions.any((o) => o.hours == _selectedHours);
      if (!currentIsValid) {
        _selectedHours = validReductionOptions.last.hours;
      }
    }

    final selectedOption = allDurationOptions.firstWhere(
      (o) => o.hours == _selectedHours,
      orElse: () => allDurationOptions.isNotEmpty
          ? allDurationOptions.first
          : const DurationOption(hours: 6, price: 90000, label: '6 Jam'),
    );

    final summary = DurationAdjustmentCalculator.calculateSummary(
      isIncrease: isIncrease,
      target: activeTarget,
      option: selectedOption,
      multiplier: _multiplier,
      originalTotalBill: _originalTotalBill,
      alreadyPaidNet: _alreadyPaidNet,
      currentEndAt: _currentEndAt,
      now: now,
      hasValidReductionOptions: validReductionOptions.isNotEmpty,
      appliedVoucherCode: _appliedVoucherCode,
      appliedVoucherDiscount: _appliedVoucherDiscount,
    );
    _multiplier = summary.effectiveMultiplier;

    final canSubmitReduction =
        !isIncrease &&
        summary.isValidAdjustment &&
        (summary.refundDue == 0 || _pinController.text.trim().length >= 4);

    final mediaSize = MediaQuery.sizeOf(context);
    final topSafePadding = MediaQuery.paddingOf(context).top;
    final bottomKeyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: mediaSize.height * 0.90),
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
                          style: Theme.of(widget.parentContext)
                              .textTheme
                              .titleLarge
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
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          _bookingCode,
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
                    'Pelanggan: $_customerName',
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
            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),

            // 2. Scrollable Middle Form Area
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_targets.length > 1) ...[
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
                        children: List.generate(_targets.length, (idx) {
                          final t = _targets[idx];
                          final isSel = _selectedTargetIndex == idx;
                          return ChoiceChip(
                            label: Text(
                              '${t.label} (${t.currentDurationHours}j)',
                            ),
                            selected: isSel,
                            onSelected: (_) {
                              setState(() {
                                _selectedTargetIndex = idx;
                                _multiplier = 1;
                                _showMultiplierClampWarning = false;
                              });
                              if (isIncrease && _appliedVoucherCode != null) {
                                final nextTarget = _targets[idx];
                                final nextOpts = DurationAdjustmentCalculator
                                    .durationOptionsForTarget(
                                      nextTarget.model,
                                      fallbackCurrentPrice:
                                          nextTarget.currentPrice,
                                      fallbackCurrentHours:
                                          nextTarget.currentDurationHours,
                                    );
                                final nextOpt = _pickDefaultExtendOption(
                                  nextOpts,
                                );
                                if (nextOpt != null) {
                                  _validateExtensionVoucherForSubtotal(
                                    nextOpt.price,
                                    codeOverride: _appliedVoucherCode,
                                  );
                                }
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
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              key: const Key('duration_tab_extend'),
                              onTap: () => setState(() {
                                if (_direction != 'increase') {
                                  _clearAppliedVoucher();
                                }
                                _direction = 'increase';
                                _multiplier = 1;
                                _showMultiplierClampWarning = false;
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
                                  borderRadius: BorderRadius.circular(8),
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
                              onTap: () => setState(() {
                                _clearAppliedVoucher();
                                _direction = 'decrease';
                                _multiplier = 1;
                                _showMultiplierClampWarning = false;
                                final nextValid = allDurationOptions
                                    .where(
                                      (opt) => DurationAdjustmentCalculator
                                          .isOptionValidForReduction(
                                            opt,
                                            activeTarget,
                                            _currentEndAt,
                                            DateTime.now(),
                                          ),
                                    )
                                    .toList();
                                if (nextValid.isNotEmpty &&
                                    !nextValid.any(
                                      (o) => o.hours == _selectedHours,
                                    )) {
                                  _selectedHours = nextValid.last.hours;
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
                                  borderRadius: BorderRadius.circular(8),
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
                          final isSel = _selectedHours == opt.hours;
                          final isDisabled =
                              !isIncrease &&
                              !DurationAdjustmentCalculator
                                  .isOptionValidForReduction(
                                    opt,
                                    activeTarget,
                                    _currentEndAt,
                                    now,
                                  );

                          final priceFormatted = CurrencyFormatter.format(
                            opt.price,
                          );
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
                                    setState(() {
                                      _selectedHours = opt.hours;
                                      _multiplier = 1;
                                      _showMultiplierClampWarning = false;
                                    });
                                    if (isIncrease &&
                                        _appliedVoucherCode != null) {
                                      _validateExtensionVoucherForSubtotal(
                                        opt.price,
                                        codeOverride: _appliedVoucherCode,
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
                            backgroundColor: const Color(0xFFFFFFFF),
                            disabledColor: const Color(0xFFF8FAFC),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: BorderSide(
                                color: isSel && !isDisabled
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFE2E8F0),
                                width: isSel && !isDisabled ? 1.5 : 1.0,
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
                        multiplier: _multiplier,
                        maxAllowedMultiplier: summary.maxAllowedMultiplier,
                        totalDeltaHours: summary.totalDeltaHours,
                        isSubmitting: _isSubmitting,
                        onDecrement: () {
                          if (_multiplier > 1) {
                            final nextMult = _multiplier - 1;
                            setState(() {
                              _multiplier = nextMult;
                              _showMultiplierClampWarning = false;
                            });
                            if (isIncrease && _appliedVoucherCode != null) {
                              _validateExtensionVoucherForSubtotal(
                                selectedOption.price * nextMult,
                                codeOverride: _appliedVoucherCode,
                              );
                            }
                          }
                        },
                        onIncrement: () {
                          if (_multiplier < summary.maxAllowedMultiplier) {
                            final nextMult = _multiplier + 1;
                            setState(() {
                              _multiplier = nextMult;
                              _showMultiplierClampWarning = false;
                            });
                            if (isIncrease && _appliedVoucherCode != null) {
                              _validateExtensionVoucherForSubtotal(
                                selectedOption.price * nextMult,
                                codeOverride: _appliedVoucherCode,
                              );
                            }
                          } else if (!isIncrease) {
                            setState(() {
                              _showMultiplierClampWarning = true;
                            });
                          }
                        },
                      ),
                      if (isIncrease) ...[
                        const SizedBox(height: 10),
                        _buildVoucherSection(summary),
                      ],
                      if (!isIncrease &&
                          (_showMultiplierClampWarning ||
                              summary.isEndAtInPast)) ...[
                        const SizedBox(height: 10),
                        Container(
                          key: const Key('reduction_past_current_time_warning'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFECACA)),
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
                      _buildComparisonSummaryCard(isIncrease, summary),
                      const SizedBox(height: 14),

                      // Conditional Refund & PIN Manager Card
                      if (!isIncrease &&
                          summary.isValidAdjustment &&
                          summary.refundDue > 0) ...[
                        _buildRefundPinCard(summary.refundDue),
                        const SizedBox(height: 14),
                      ],

                      if (!isIncrease)
                        TextField(
                          controller: _reasonController,
                          decoration: InputDecoration(
                            labelText: 'Alasan Pengurangan Durasi (Opsional)',
                            hintText: 'mis. Pelanggan selesai lebih awal',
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
                ),
              ),
            ),

            // 4. Pinned Bottom Action Hierarchy with SafeArea
            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
            _buildBottomActions(
              isIncrease: isIncrease,
              activeTarget: activeTarget,
              selectedOption: selectedOption,
              summary: summary,
              canSubmitReduction: canSubmitReduction,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoucherSection(DurationAdjustmentSummary summary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('extension_voucher_bar'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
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
                  key: const Key('extension_voucher_input'),
                  controller: _voucherController,
                  enabled:
                      !_isSubmitting &&
                      !_isValidatingVoucher &&
                      !summary.hasAppliedVoucher,
                  textCapitalization: TextCapitalization.characters,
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
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (summary.hasAppliedVoucher)
                InkWell(
                  key: const Key('extension_voucher_remove_button'),
                  onTap: _isSubmitting
                      ? null
                      : () {
                          _voucherValidationSeq++;
                          setState(() {
                            _appliedVoucherCode = null;
                            _appliedVoucherId = null;
                            _appliedVoucherDiscount = 0.0;
                            _voucherFeedbackMessage = null;
                            _isVoucherFeedbackError = false;
                            _voucherController.clear();
                          });
                        },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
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
                  child: TextButton(
                    key: const Key('extension_voucher_apply_button'),
                    style: TextButton.styleFrom(
                      backgroundColor: AppColors.accentSoft,
                      foregroundColor: AppColors.accent,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: const BorderSide(color: AppColors.accentBorder),
                      ),
                    ),
                    onPressed: (_isSubmitting || _isValidatingVoucher)
                        ? null
                        : () => _validateExtensionVoucherForSubtotal(
                            summary.extensionSubtotal,
                            codeOverride: _voucherController.text,
                          ),
                    child: _isValidatingVoucher
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.accent,
                            ),
                          )
                        : const Text(
                            'Terapkan',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.accent,
                            ),
                          ),
                  ),
                ),
            ],
          ),
        ),
        if (_voucherFeedbackMessage != null) ...[
          const SizedBox(height: 6),
          Text(
            _voucherFeedbackMessage!,
            key: const Key('extension_voucher_feedback'),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: _isVoucherFeedbackError
                  ? const Color(0xFFDC2626)
                  : const Color(0xFF059669),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildComparisonSummaryCard(
    bool isIncrease,
    DurationAdjustmentSummary summary,
  ) {
    return Container(
      key: const Key('duration_comparison_summary_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_currentEndAt != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                  DateFormatter.formatFull(_currentEndAt),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: Color(0xFF475569),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (summary.newEndAt != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                  DateFormatter.formatFull(summary.newEndAt),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: Color(0xFF0F172A),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),
            const SizedBox(height: 10),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                CurrencyFormatter.format(_originalTotalBill),
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: Color(0xFF475569),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  isIncrease
                      ? 'Biaya Tambahan (${summary.totalDeltaHours} Jam)'
                      : 'Potongan Biaya (${summary.totalDeltaHours} Jam)',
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
                    ? '+ ${CurrencyFormatter.format(summary.extensionSubtotal)}'
                    : '- ${CurrencyFormatter.format(summary.totalAdjustmentAmount)}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: isIncrease
                      ? const Color(0xFF0F172A)
                      : AppColors.success,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (isIncrease &&
              summary.hasAppliedVoucher &&
              summary.effectiveVoucherDiscount > 0) ...[
            const SizedBox(height: 8),
            Row(
              key: const Key('summary_voucher_discount_row'),
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Diskon Voucher ($_appliedVoucherCode)',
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
                  '- ${CurrencyFormatter.format(summary.effectiveVoucherDiscount)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: Color(0xFF059669),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              key: const Key('summary_net_extension_row'),
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                  '+ ${CurrencyFormatter.format(summary.netExtensionAmount)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: Color(0xFF0F172A),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                CurrencyFormatter.format(summary.estimatedNewTotal),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.3,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRefundPinCard(double refundDue) {
    return Container(
      key: const Key('duration_refund_pin_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
            style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('duration_manager_pin_field'),
            controller: _pinController,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'PIN Manager *',
              hintText: '6 digit PIN Manager',
              prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
              filled: true,
              fillColor: const Color(0xFFFFFFFF),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              counterText: '',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActions({
    required bool isIncrease,
    required DurationAdjustmentTarget activeTarget,
    required DurationOption selectedOption,
    required DurationAdjustmentSummary summary,
    required bool canSubmitReduction,
  }) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isIncrease) ...[
              if (summary.hasAppliedVoucher &&
                  summary.netExtensionAmount <= 0) ...[
                SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    key: const Key('duration_confirm_free_voucher_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    onPressed: (_isSubmitting || _isValidatingVoucher)
                        ? null
                        : () => _submitFreeVoucherExtension(
                            activeTarget,
                            summary,
                          ),
                    child: _isSubmitting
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
                    key: const Key('duration_process_payment_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    onPressed: (_isSubmitting || _isValidatingVoucher)
                        ? null
                        : () => _proceedToExtensionPayment(
                            activeTarget,
                            selectedOption,
                            summary,
                          ),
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
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: (_isSubmitting || _isValidatingVoucher)
                        ? null
                        : () => _confirmAndSubmitPayLaterExtension(
                            activeTarget,
                            summary,
                          ),
                    icon: _isSubmitting
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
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
                  key: const Key('duration_confirm_reduction_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: canSubmitReduction
                        ? AppColors.accent
                        : const Color(0xFFF1F5F9),
                    foregroundColor: canSubmitReduction
                        ? Colors.white
                        : const Color(0xFF94A3B8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  onPressed: (!canSubmitReduction || _isSubmitting)
                      ? null
                      : () => _submitReduction(activeTarget, summary),
                  child: _isSubmitting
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
                onPressed: () => Navigator.pop(context),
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
    );
  }

  String _resolveSubmitIdempotencyKey(String signature) {
    if (_submitIdempotencyKey == null || _submitAttemptSignature != signature) {
      _submitAttemptSignature = signature;
      _submitIdempotencyKey = IdempotencyHelper.generateUuidV4();
    }
    return _submitIdempotencyKey!;
  }

  void _clearSubmitIdempotencyKey() {
    _submitIdempotencyKey = null;
    _submitAttemptSignature = null;
  }

  int? get _branchId {
    final raw = _rawBranchId;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  Future<void> _submitFreeVoucherExtension(
    DurationAdjustmentTarget activeTarget,
    DurationAdjustmentSummary summary,
  ) async {
    final container = ProviderScope.containerOf(
      widget.parentContext,
      listen: false,
    );
    final attemptKey = _resolveSubmitIdempotencyKey(
      'free|$_bookingId|${activeTarget.itemId}|${summary.totalDeltaHours}|'
      '${summary.extensionSubtotal}|$_appliedVoucherCode|$_appliedVoucherId',
    );
    setState(() => _isSubmitting = true);
    try {
      await runWithShiftRecovery<Map<String, dynamic>>(
        context: context,
        ref: ref,
        container: container,
        branchId: _branchId,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isSubmitting = !isModalOpen);
        },
        action: () => container
            .read(bookingRepositoryProvider)
            .adjustDuration(
              bookingId: _bookingId,
              bookingItemId: activeTarget.itemId,
              direction: 'increase',
              hoursDelta: summary.totalDeltaHours,
              additionalFee: 0.0,
              extensionSubtotal: summary.extensionSubtotal,
              voucherCode: _appliedVoucherCode,
              voucherId: _appliedVoucherId,
              idempotencyKey: attemptKey,
              branchId: _branchId,
            ),
      );
      _clearSubmitIdempotencyKey();
      if (mounted) Navigator.pop(context);
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        container,
      );
      widget.onRefresh?.call();
      _showParentSnackBar(
        'Perpanjangan sewa ${summary.totalDeltaHours} jam berhasil dikonfirmasi (Gratis Voucher)!',
        backgroundColor: AppColors.success,
      );
    } on ShiftRecoveryCancelledException {
      if (mounted) setState(() => _isSubmitting = false);
    } catch (e) {
      if (mounted) setState(() => _isSubmitting = false);
      _showParentSnackBar(
        'Gagal: ${ApiClient.extractErrorMessage(e)}',
        backgroundColor: AppColors.danger,
      );
    }
  }

  Future<void> _proceedToExtensionPayment(
    DurationAdjustmentTarget activeTarget,
    DurationOption selectedOption,
    DurationAdjustmentSummary summary,
  ) async {
    final container = ProviderScope.containerOf(
      widget.parentContext,
      listen: false,
    );
    final attemptKey = _resolveSubmitIdempotencyKey(
      'paid|$_bookingId|${activeTarget.itemId}|${summary.totalDeltaHours}|'
      '${summary.netExtensionAmount}|${summary.extensionSubtotal}|'
      '${summary.hasAppliedVoucher ? _appliedVoucherCode : ''}|'
      '${summary.hasAppliedVoucher ? _appliedVoucherId : ''}',
    );
    var didInvalidate = false;
    void handlePaymentSuccess() {
      if (didInvalidate) return;
      didInvalidate = true;
      _clearSubmitIdempotencyKey();
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        container,
      );
      widget.onRefresh?.call();
    }

    Navigator.pop(context);
    final result = await Navigator.push<PaymentResult>(
      widget.parentContext,
      MaterialPageRoute(
        builder: (_) => PaymentPage(
          paymentContext: PaymentContext.extension(
            booking: widget.item,
            bookingId: _bookingId,
            bookingCode: _bookingCode,
            customerName: _customerName,
            deviceModel: activeTarget.shortName,
            additionalHours: summary.totalDeltaHours,
            extensionFee: summary.netExtensionAmount,
            idempotencyKey: attemptKey,
            extraPayload: {
              if (activeTarget.itemId != null)
                'booking_item_id': activeTarget.itemId,
              if (selectedOption.rateId != null)
                'rate_id': selectedOption.rateId,
              'multiplier': summary.effectiveMultiplier,
              'extension_subtotal': summary.extensionSubtotal,
              'net_extension_amount': summary.netExtensionAmount,
              if (summary.hasAppliedVoucher) ...{
                'voucher_code': _appliedVoucherCode,
                'voucher_id': ?_appliedVoucherId,
                'discount_amount': summary.effectiveVoucherDiscount,
              },
            },
          ),
          onPaymentSuccess: handlePaymentSuccess,
        ),
      ),
    );

    if (result != null && result.isSuccess) {
      handlePaymentSuccess();
      _showParentSnackBar(
        'Perpanjangan sewa ${summary.totalDeltaHours} jam berhasil dibayar & diperbarui!',
        backgroundColor: AppColors.success,
      );
    }
  }

  Future<void> _confirmAndSubmitPayLaterExtension(
    DurationAdjustmentTarget activeTarget,
    DurationAdjustmentSummary summary,
  ) async {
    final amountText = CurrencyFormatter.format(summary.netExtensionAmount);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 20,
              color: Color(0xFF0F172A),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Konfirmasi Catat ke Tagihan',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Durasi sewa akan ditambahkan dan selisih biaya sebesar $amountText akan dicatat sebagai sisa tagihan (pembayaran belum tercatat masuk ke kas). Lanjutkan?',
          style: const TextStyle(
            fontSize: 13,
            color: Color(0xFF475569),
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            key: const Key('cancel_pay_later_extension_button'),
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text(
              'Batal',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            key: const Key('confirm_pay_later_extension_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0F172A),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Lanjutkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _submitPayLaterExtension(activeTarget, summary);
  }

  Future<void> _submitPayLaterExtension(
    DurationAdjustmentTarget activeTarget,
    DurationAdjustmentSummary summary,
  ) async {
    final container = ProviderScope.containerOf(
      widget.parentContext,
      listen: false,
    );
    final attemptKey = _resolveSubmitIdempotencyKey(
      'paylater|$_bookingId|${activeTarget.itemId}|${summary.totalDeltaHours}|'
      '${summary.netExtensionAmount}|${summary.extensionSubtotal}|'
      '${summary.hasAppliedVoucher ? _appliedVoucherCode : ''}|'
      '${summary.hasAppliedVoucher ? _appliedVoucherId : ''}',
    );
    setState(() => _isSubmitting = true);
    try {
      await runWithShiftRecovery<Map<String, dynamic>>(
        context: context,
        ref: ref,
        container: container,
        branchId: _branchId,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isSubmitting = !isModalOpen);
        },
        action: () => container
            .read(bookingRepositoryProvider)
            .adjustDuration(
              bookingId: _bookingId,
              bookingItemId: activeTarget.itemId,
              direction: 'increase',
              hoursDelta: summary.totalDeltaHours,
              additionalFee: summary.netExtensionAmount,
              extensionSubtotal: summary.extensionSubtotal,
              voucherCode: summary.hasAppliedVoucher ? _appliedVoucherCode : null,
              voucherId: summary.hasAppliedVoucher ? _appliedVoucherId : null,
              idempotencyKey: attemptKey,
              branchId: _branchId,
            ),
      );
      _clearSubmitIdempotencyKey();
      if (mounted) Navigator.pop(context);
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        container,
      );
      widget.onRefresh?.call();
      _showParentSnackBar(
        'Sewa diperpanjang ${summary.totalDeltaHours} jam (tagihan dicatat).',
      );
    } on ShiftRecoveryCancelledException {
      if (mounted) setState(() => _isSubmitting = false);
    } catch (e) {
      if (mounted) setState(() => _isSubmitting = false);
      _showParentSnackBar(
        'Gagal: ${ApiClient.extractErrorMessage(e)}',
        backgroundColor: AppColors.danger,
      );
    }
  }

  Future<void> _submitReduction(
    DurationAdjustmentTarget activeTarget,
    DurationAdjustmentSummary summary,
  ) async {
    final container = ProviderScope.containerOf(
      widget.parentContext,
      listen: false,
    );
    final trimmedPin = summary.refundDue > 0 ? _pinController.text.trim() : null;
    final trimmedReason = _reasonController.text.trim().isNotEmpty
        ? _reasonController.text.trim()
        : null;
    final attemptKey = _resolveSubmitIdempotencyKey(
      'decrease|$_bookingId|${activeTarget.itemId}|${summary.totalDeltaHours}|'
      '${summary.fee}|${trimmedPin ?? ''}|${trimmedReason ?? ''}',
    );
    setState(() => _isSubmitting = true);
    try {
      await runWithShiftRecovery<Map<String, dynamic>>(
        context: context,
        ref: ref,
        container: container,
        branchId: _branchId,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isSubmitting = !isModalOpen);
        },
        action: () => container
            .read(bookingRepositoryProvider)
            .adjustDuration(
              bookingId: _bookingId,
              bookingItemId: activeTarget.itemId,
              direction: 'decrease',
              hoursDelta: summary.totalDeltaHours,
              additionalFee: summary.fee,
              managerPin: trimmedPin,
              reason: trimmedReason,
              idempotencyKey: attemptKey,
              branchId: _branchId,
            ),
      );
      _clearSubmitIdempotencyKey();
      if (mounted) Navigator.pop(context);
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        container,
      );
      widget.onRefresh?.call();
      final refundText = summary.refundDue > 0
          ? ' Refund ${CurrencyFormatter.format(summary.refundDue)} dicatat.'
          : '';
      _showParentSnackBar(
        'Durasi sewa berhasil dikurangi ${summary.totalDeltaHours} jam.$refundText',
        backgroundColor: AppColors.success,
      );
    } on ShiftRecoveryCancelledException {
      if (mounted) setState(() => _isSubmitting = false);
    } catch (e) {
      if (mounted) setState(() => _isSubmitting = false);
      _showParentSnackBar(
        'Gagal: ${ApiClient.extractErrorMessage(e)}',
        backgroundColor: AppColors.danger,
      );
    }
  }
}

/// Renders the horizontal `Jumlah Kelipatan` stepper row directly under rate chips.
Widget _buildDurationMultiplierRow({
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
