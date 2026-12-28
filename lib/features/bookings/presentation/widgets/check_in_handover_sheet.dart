import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/collateral_helper.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../core/utils/idempotency_helper.dart';
import '../../../../shared/widgets/collateral_picker_section.dart';
import '../../../auth/providers/business_provider.dart';
import '../../providers/booking_provider.dart';
import '../../utils/duration_adjustment_calculator.dart';

class CheckInHandoverSheet extends ConsumerStatefulWidget {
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

  const CheckInHandoverSheet({
    super.key,
    required this.booking,
    required this.onCompleted,
    required this.onProceedToHandoverPayment,
  });

  @override
  ConsumerState<CheckInHandoverSheet> createState() =>
      _CheckInHandoverSheetState();
}

class _CheckInHandoverSheetState extends ConsumerState<CheckInHandoverSheet> {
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
  String? _attemptKey;
  String? _attemptKeySignature;

  bool get _isFloating => widget.booking['asset_unit_id'] == null;

  int? get _bookingBranchId {
    final raw = widget.booking['affiliate_id'] ??
        widget.booking['branch_id'] ??
        (widget.booking['affiliate'] as Map?)?['id'];
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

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
            branchId: _bookingBranchId,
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
        _unitsError = ApiClient.extractErrorMessage(e);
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
    final baseRemaining = calculateBookingRemainingBalance(booking);

    final endAt = _scheduledEndAt;
    final startAt = _scheduledStartAt;
    final baseHours = (int.tryParse(booking['duration_hours']?.toString() ?? '') ??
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
    double hourlyRate = baseHours > 0 ? (primarySub / baseHours) : defaultHourlyRateFallback;
    double? matchedBaseTierRate;
    double? fallbackExtRate;

    for (final t in tiers) {
      if (t is Map) {
        final tHours = int.tryParse(t['duration_hours']?.toString() ?? '');
        final extRate = CurrencyFormatter.parse(t['extension_hourly_rate'] ?? 0);
        if (extRate > 0) {
          if (tHours == baseHours) {
            matchedBaseTierRate = extRate;
          } else {
            fallbackExtRate ??= extRate;
          }
        }
        if (tHours == newHours) {
          newPrimarySub = CurrencyFormatter.parse(t['price']);
          break;
        }
      }
    }
    hourlyRate = matchedBaseTierRate ?? fallbackExtRate ?? hourlyRate;
    newPrimarySub ??= (primarySub + (extraHours * hourlyRate)).roundToDouble();
    final extraFee =
        (newPrimarySub - primarySub).clamp(0.0, double.infinity).roundToDouble();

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
      'deposit': CurrencyFormatter.parse(_depositController.text),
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
    if (_isSubmitting) return;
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
    final sig = [
      bookingId,
      _selectedUnitId,
      _isEarlyPickup,
      _keepOriginalEndAt,
      collateralEnabled,
      resolved['typeId'],
      resolved['slot'],
      deposit.round(),
    ].join('|');
    final resolvedKey = IdempotencyHelper.resolveForSignature(
      currentKey: _attemptKey,
      currentSignature: _attemptKeySignature,
      signature: sig,
    );
    _attemptKey = resolvedKey.key;
    _attemptKeySignature = resolvedKey.signature;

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
            idempotencyKey: _attemptKey,
            branchId: _bookingBranchId,
          );
      _attemptKey = null;
      _attemptKeySignature = null;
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
      final readable = ApiClient.extractErrorMessage(e);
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
