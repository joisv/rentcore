import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/unit_thumbnail.dart';
import 'direct_rental_helpers.dart';

Future<int?> showDirectRentalTargetBranchPickerSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> branches,
  required int? currentBranchId,
}) {
  if (branches.isEmpty) return Future<int?>.value(null);
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Pilih Cabang Transaksi Booking',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Color(0xFF111111),
              ),
            ),
            const SizedBox(height: 10),
            for (final b in branches)
              ListTile(
                key: Key('booking_branch_option_${b['id']}'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: Icon(
                  Icons.storefront_rounded,
                  size: 20,
                  color: parseDirectRentalId(b['id']) == currentBranchId
                      ? const Color(0xFF111111)
                      : const Color(0xFF6B7280),
                ),
                title: Text(
                  b['name']?.toString() ?? 'Cabang',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: parseDirectRentalId(b['id']) == currentBranchId
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                trailing: parseDirectRentalId(b['id']) == currentBranchId
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF111111),
                        size: 18,
                      )
                    : null,
                onTap: () => Navigator.pop(sheetCtx, parseDirectRentalId(b['id'])),
              ),
          ],
        ),
      ),
    ),
  );
}

class DirectRentalModalHeader extends StatelessWidget {
  final String? branchName;
  final bool showSwitchBranch;
  final List<Map<String, dynamic>> availableBranches;
  final VoidCallback onClose;
  final VoidCallback? onSwitchBranch;

  const DirectRentalModalHeader({
    super.key,
    this.branchName,
    this.showSwitchBranch = false,
    this.availableBranches = const [],
    required this.onClose,
    this.onSwitchBranch,
  });

  @override
  Widget build(BuildContext context) {
    final formattedBranch = branchName != null && branchName!.isNotEmpty
        ? formatDirectRentalBranchTitle(branchName!)
        : null;
    return Container(
      width: double.infinity,
      color: AppColors.canvas,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                height: 40,
                child: IconButton(
                  key: const Key('new_booking_modal_close_button'),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  style: IconButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Color(0xFF0F172A),
                    size: 22,
                  ),
                  tooltip: 'Tutup',
                  onPressed: onClose,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Sewa / Booking Baru',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    if (formattedBranch != null)
                      Text(
                        'Cabang: $formattedBranch',
                        key: const Key('booking_active_branch_subtitle'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF64748B),
                        ),
                      ),
                  ],
                ),
              ),
              if (showSwitchBranch && availableBranches.length > 1)
                TextButton.icon(
                  key: const Key('booking_switch_branch_button'),
                  onPressed: onSwitchBranch,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: const Color(0xFF0F172A),
                  ),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                  label: const Text(
                    'Ganti',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class DirectRentalStepperHeader extends StatelessWidget {
  final int currentStep;
  final ValueChanged<int> onStepSelected;

  const DirectRentalStepperHeader({
    super.key,
    required this.currentStep,
    required this.onStepSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              Flexible(
                flex: 3,
                child: _buildStepItem(
                  step: 0,
                  label: '1. Unit',
                  icon: Icons.inventory_2_outlined,
                ),
              ),
              _buildStepDivider(0),
              Flexible(
                flex: 4,
                child: _buildStepItem(
                  step: 1,
                  label: '2. Penyewa',
                  icon: Icons.person_outline_rounded,
                ),
              ),
              _buildStepDivider(1),
              Flexible(
                flex: 4,
                child: _buildStepItem(
                  step: 2,
                  label: '3. Ringkasan',
                  icon: Icons.receipt_long_outlined,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStepItem({
    required int step,
    required String label,
    required IconData icon,
  }) {
    final isActive = currentStep == step;
    final isDone = currentStep > step;
    final color = isActive
        ? AppColors.inkPrimary
        : (isDone ? AppColors.success : AppColors.inkMuted);

    return InkWell(
      onTap: isDone ? () => onStepSelected(step) : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: isActive
                    ? const Color(0xFF0F172A)
                    : (isDone ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9)),
                shape: BoxShape.circle,
                border: isDone
                    ? Border.all(color: const Color(0xFFA7F3D0), width: 1)
                    : null,
              ),
              child: Center(
                child: isDone
                    ? const Icon(Icons.check_rounded, size: 13, color: Color(0xFF059669))
                    : Icon(
                        icon,
                        size: 12,
                        color: isActive ? const Color(0xFFFFFFFF) : const Color(0xFF94A3B8),
                      ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isActive
                        ? FontWeight.w700
                        : (isDone ? FontWeight.w600 : FontWeight.w500),
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepDivider(int step) {
    final isDone = currentStep > step;
    return Expanded(
      child: Container(
        height: 1.5,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        color: isDone ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0),
      ),
    );
  }
}

class DirectRentalUnitSelectionRow extends StatelessWidget {
  final Key? itemKey;
  final bool isSelected;
  final bool isEnabled;
  final bool isAvailable;
  final String? imageUrl;
  final IconData fallbackIcon;
  final String title;
  final String subtitle;
  final Color subtitleColor;
  final FontWeight subtitleWeight;
  final String rateLabel;
  final VoidCallback? onTap;

  const DirectRentalUnitSelectionRow({
    super.key,
    this.itemKey,
    required this.isSelected,
    required this.isEnabled,
    required this.isAvailable,
    required this.imageUrl,
    required this.fallbackIcon,
    required this.title,
    required this.subtitle,
    this.subtitleColor = const Color(0xFF64748B),
    this.subtitleWeight = FontWeight.w400,
    required this.rateLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isSelected
            ? (isAvailable ? const Color(0xFFDBEAFE) : AppColors.dangerLight)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: itemKey,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Opacity(
            opacity: (isEnabled || isSelected) ? 1.0 : 0.55,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                    size: 18,
                    color: isSelected
                        ? (isAvailable ? AppColors.accent : AppColors.danger)
                        : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 8),
                  UnitThumbnail(
                    imageUrl: imageUrl,
                    fallbackIcon: fallbackIcon,
                    size: 40,
                    iconSize: 18,
                    borderRadius: 8,
                    backgroundColor: AppColors.canvas,
                    iconColor: AppColors.inkSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14.5,
                            color: Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: subtitleWeight,
                            color: subtitleColor,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width < 350 ? 84 : 120,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        rateLabel,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                          color: Color(0xFF0F172A),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DirectRentalDurationMultiplierRow extends StatelessWidget {
  final int multiplier;
  final int totalHours;
  final bool canDecrement;
  final bool canIncrement;
  final ValueChanged<int> onMultiplierChanged;

  const DirectRentalDurationMultiplierRow({
    super.key,
    required this.multiplier,
    required this.totalHours,
    required this.canDecrement,
    required this.canIncrement,
    required this.onMultiplierChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('booking_multiplier_decrement'),
                  onTap: canDecrement ? () => onMultiplierChanged(multiplier - 1) : null,
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(9)),
                  child: SizedBox(
                    width: 34,
                    height: 36,
                    child: Icon(
                      Icons.remove_rounded,
                      size: 16,
                      color: canDecrement ? const Color(0xFF0F172A) : const Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ),
              Container(
                constraints: const BoxConstraints(minWidth: 34),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                child: Text(
                  '${multiplier}x',
                  key: const Key('booking_multiplier_value'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('booking_multiplier_increment'),
                  onTap: canIncrement ? () => onMultiplierChanged(multiplier + 1) : null,
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(9)),
                  child: SizedBox(
                    width: 34,
                    height: 36,
                    child: Icon(
                      Icons.add_rounded,
                      size: 16,
                      color: canIncrement ? const Color(0xFF0F172A) : const Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '$totalHours Jam',
          key: const Key('booking_multiplier_total_hours'),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Color(0xFF64748B),
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class DirectRentalStickyBottomNav extends StatelessWidget {
  final int currentStep;
  final bool canAdvanceStep1;
  final bool isUnitSelected;
  final bool isBusy;
  final bool isScheduledBooking;
  final bool payLaterScheduled;
  final double? estimatedTotal;
  final int? estimatedHours;
  final int selectedAddonsCount;
  final VoidCallback onNextToCustomerStep;
  final VoidCallback onNextToSummaryStep;
  final VoidCallback onBackStep;
  final VoidCallback onSubmitScheduledWithoutPayment;
  final VoidCallback onNavigateToUnifiedPaymentPage;

  const DirectRentalStickyBottomNav({
    super.key,
    required this.currentStep,
    required this.canAdvanceStep1,
    required this.isUnitSelected,
    required this.isBusy,
    required this.isScheduledBooking,
    required this.payLaterScheduled,
    this.estimatedTotal,
    this.estimatedHours,
    this.selectedAddonsCount = 0,
    required this.onNextToCustomerStep,
    required this.onNextToSummaryStep,
    required this.onBackStep,
    required this.onSubmitScheduledWithoutPayment,
    required this.onNavigateToUnifiedPaymentPage,
  });

  @override
  Widget build(BuildContext context) {
    final showEstimatedBar =
        currentStep < 2 &&
        isUnitSelected &&
        estimatedTotal != null &&
        estimatedHours != null;
    final addonSuffix =
        selectedAddonsCount > 0 ? ' + $selectedAddonsCount add-on' : '';

    return Container(
      color: AppColors.canvas,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showEstimatedBar) ...[
                Row(
                  key: const Key('booking_sticky_total_bar'),
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Estimasi Total ($estimatedHours Jam$addonSuffix)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      CurrencyFormatter.format(estimatedTotal!),
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              _buildRow(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRow() {
    if (currentStep == 0) {
      return SizedBox(
        height: 48,
        width: double.infinity,
        child: ElevatedButton(
          onPressed: canAdvanceStep1 ? onNextToCustomerStep : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0F172A),
            foregroundColor: const Color(0xFFFFFFFF),
            disabledBackgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.35),
            disabledForegroundColor: const Color(0xFFFFFFFF).withValues(alpha: 0.7),
            minimumSize: const Size.fromHeight(48),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: const Text(
            'Lanjut',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
        ),
      );
    }

    final backButton = SizedBox(
      width: 100,
      height: 48,
      child: OutlinedButton(
        onPressed: onBackStep,
        style: OutlinedButton.styleFrom(
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.inkPrimary,
          side: BorderSide.none,
          minimumSize: const Size(0, 48),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: const Text(
          'Kembali',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
    );

    if (currentStep == 1) {
      return Row(
        children: [
          backButton,
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: onNextToSummaryStep,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: const Color(0xFFFFFFFF),
                  minimumSize: const Size.fromHeight(48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text(
                  'Lanjut',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        backButton,
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: (!isUnitSelected || isBusy)
                  ? null
                  : (isScheduledBooking && payLaterScheduled
                      ? onSubmitScheduledWithoutPayment
                      : onNavigateToUnifiedPaymentPage),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: const Color(0xFFFFFFFF),
                disabledBackgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.35),
                disabledForegroundColor: const Color(0xFFFFFFFF).withValues(alpha: 0.7),
                minimumSize: const Size.fromHeight(48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: isBusy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : Text(
                      isScheduledBooking ? 'Simpan Booking' : 'Buat Sewa',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class DirectRentalVoucherField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;
  final bool isValidating;
  final VoidCallback onValidate;
  final String? message;
  final double discountAmount;

  const DirectRentalVoucherField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onChanged,
    required this.isValidating,
    required this.onValidate,
    required this.message,
    required this.discountAmount,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => onChanged(),
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.inkPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Kode voucher...',
                    hintStyle: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.inkMuted,
                    ),
                    prefixIcon: const Icon(
                      Icons.confirmation_number_outlined,
                      size: 18,
                      color: AppColors.inkSecondary,
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    disabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 44,
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.accentSoft,
                  foregroundColor: AppColors.accent,
                  minimumSize: const Size(88, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: (enabled && !isValidating) ? onValidate : null,
                child: isValidating
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accent,
                        ),
                      )
                    : const Text(
                        'Terapkan',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accent,
                        ),
                      ),
              ),
            ),
          ],
        ),
        if (message != null) ...[
          const SizedBox(height: 8),
          Text(
            message!,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: discountAmount > 0 ? AppColors.success : AppColors.danger,
            ),
          ),
        ],
      ],
    );
  }
}

class DirectRentalTabletModeTabs extends StatelessWidget {
  final bool isScheduledBooking;
  final VoidCallback onSelectImmediate;
  final VoidCallback onSelectScheduled;

  const DirectRentalTabletModeTabs({
    super.key,
    required this.isScheduledBooking,
    required this.onSelectImmediate,
    required this.onSelectScheduled,
  });

  @override
  Widget build(BuildContext context) {
    Widget buildTab({
      required Key key,
      required String label,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Material(
        color: active ? AppColors.canvas : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: active
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.hairlineBorder),
                  )
                : null,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? AppColors.inkPrimary : AppColors.inkSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      key: const Key('booking_tablet_mode_tabs'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          buildTab(
            key: const Key('booking_mode_direct_tab'),
            label: 'Sewa Langsung',
            active: !isScheduledBooking,
            onTap: onSelectImmediate,
          ),
          const SizedBox(width: 2),
          buildTab(
            key: const Key('booking_mode_scheduled_tab'),
            label: 'Booking Terjadwal',
            active: isScheduledBooking,
            onTap: onSelectScheduled,
          ),
        ],
      ),
    );
  }
}
