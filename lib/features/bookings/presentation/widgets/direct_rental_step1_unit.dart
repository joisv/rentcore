import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../shared/widgets/branch_target_dropdown.dart';
import '../../../../shared/widgets/unit_thumbnail.dart';
import '../../../inventory/providers/asset_provider.dart';
import 'direct_rental_chrome_widgets.dart';
import 'direct_rental_helpers.dart';

class DirectRentalStep1UnitSection extends StatelessWidget {
  final int? targetBranchId;
  final String? targetBranchName;
  final bool isConsolidatedFallback;
  final bool showAllBranchesUnits;
  final List<Map<String, dynamic>> availableBranches;
  final VoidCallback onSwitchBranch;
  final ValueChanged<int?>? onBranchSelected;

  final bool isScheduledBooking;
  final bool floatingAllowed;
  final bool showFloatingModels;
  final bool pinSpecificUnit;
  final ValueChanged<bool> onPinSpecificUnitChanged;

  final TextEditingController unitSearchController;
  final String unitSearchQuery;
  final ValueChanged<String> onUnitSearchChanged;
  final VoidCallback onUnitSearchCleared;

  final AsyncValue<List<dynamic>> readyAssetsAsync;
  final AsyncValue<List<dynamic>> categoriesAsync;
  final int? selectedAssetCategoryId;
  final ValueChanged<int?> onAssetCategorySelected;

  final String? assetValidationError;

  final bool isLoadingModelAvailability;
  final String? modelAvailabilityError;
  final VoidCallback onRetryModelAvailability;
  final List<Map<String, dynamic>> modelAvailabilityList;
  final int? selectedModelId;
  final Map<String, dynamic>? activeModel;
  final ValueChanged<Map<String, dynamic>> onModelSelected;

  final int? selectedAssetId;
  final Map<String, dynamic>? selectedAsset;
  final bool showAllUnits;
  final int initialUnitCap;
  final VoidCallback onShowAllUnits;
  final int? totalUnitsCount;
  final bool hasMoreServerUnits;
  final bool isLoadingServerUnits;
  final bool isLoadingMoreServerUnits;
  final VoidCallback? onLoadMoreUnits;
  final bool Function(int? assetId, int? modelId) isAssetAvailableForSchedule;
  final String? Function(int? assetId) getAssetConflictReason;
  final ValueChanged<Map<String, dynamic>> onAssetSelected;

  final bool isUnitSelected;
  final Widget scheduleBlockWidget;
  final String? durationValidationError;
  final int? selectedRateHours;
  final String selectedDurationUnit;
  final int selectedDurationValue;
  final int? selectedDuration;
  final int durationMultiplier;
  final int maxDurationMultiplier;
  final ValueChanged<RentalTierOption> onTierSelected;
  final ValueChanged<int> onMultiplierChanged;

  final TextEditingController voucherController;
  final VoidCallback onVoucherInputChanged;
  final bool isValidatingVoucher;
  final VoidCallback onValidateVoucher;
  final String? voucherMessage;
  final double discountAmount;

  final Widget addonsSectionWidget;

  const DirectRentalStep1UnitSection({
    super.key,
    required this.targetBranchId,
    required this.targetBranchName,
    required this.isConsolidatedFallback,
    this.showAllBranchesUnits = false,
    required this.availableBranches,
    required this.onSwitchBranch,
    this.onBranchSelected,
    required this.isScheduledBooking,
    required this.floatingAllowed,
    required this.showFloatingModels,
    required this.pinSpecificUnit,
    required this.onPinSpecificUnitChanged,
    required this.unitSearchController,
    required this.unitSearchQuery,
    required this.onUnitSearchChanged,
    required this.onUnitSearchCleared,
    required this.readyAssetsAsync,
    required this.categoriesAsync,
    required this.selectedAssetCategoryId,
    required this.onAssetCategorySelected,
    required this.assetValidationError,
    required this.isLoadingModelAvailability,
    required this.modelAvailabilityError,
    required this.onRetryModelAvailability,
    required this.modelAvailabilityList,
    required this.selectedModelId,
    required this.activeModel,
    required this.onModelSelected,
    required this.selectedAssetId,
    required this.selectedAsset,
    required this.showAllUnits,
    required this.initialUnitCap,
    required this.onShowAllUnits,
    this.totalUnitsCount,
    this.hasMoreServerUnits = false,
    this.isLoadingServerUnits = false,
    this.isLoadingMoreServerUnits = false,
    this.onLoadMoreUnits,
    required this.isAssetAvailableForSchedule,
    required this.getAssetConflictReason,
    required this.onAssetSelected,
    required this.isUnitSelected,
    required this.scheduleBlockWidget,
    required this.durationValidationError,
    required this.selectedRateHours,
    required this.selectedDurationUnit,
    required this.selectedDurationValue,
    required this.selectedDuration,
    required this.durationMultiplier,
    required this.maxDurationMultiplier,
    required this.onTierSelected,
    required this.onMultiplierChanged,
    required this.voucherController,
    required this.onVoucherInputChanged,
    required this.isValidatingVoucher,
    required this.onValidateVoucher,
    required this.voucherMessage,
    required this.discountAmount,
    required this.addonsSectionWidget,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (targetBranchId == null) ...[
            Container(
              key: const Key('consolidated_branch_booking_warning'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.dangerLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.store_mall_directory_outlined,
                    size: 18,
                    color: AppColors.danger,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tidak ada cabang aktif yang tersedia untuk transaksi booking.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (isConsolidatedFallback) ...[
            Container(
              key: const Key('consolidated_branch_fallback_banner'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.storefront_rounded,
                        size: 16,
                        color: Color(0xFF374151),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Mode Semua Cabang aktif. Booking diarahkan ke ${targetBranchName ?? 'cabang terpilih'}.',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF374151),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (availableBranches.length > 1)
                        InkWell(
                          onTap: onSwitchBranch,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              'Ubah',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111111),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (availableBranches.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    BranchTargetDropdown(
                      dropdownKey: const Key('booking_target_branch_dropdown'),
                      label: 'Cabang Tujuan *',
                      hintText: 'Pilih Cabang Tujuan...',
                      branches: availableBranches,
                      selectedBranchId: targetBranchId,
                      onChanged: (val) => onBranchSelected?.call(val),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const Text(
            'JENIS / MODEL BARANG',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
              color: Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('booking_unit_search_field'),
            controller: unitSearchController,
            onChanged: onUnitSearchChanged,
            style: const TextStyle(fontSize: 13.5, color: Color(0xFF0F172A)),
            decoration: InputDecoration(
              hintText: showFloatingModels
                  ? 'Cari nama model atau merek...'
                  : 'Cari nama unit, merek, atau kode...',
              hintStyle: const TextStyle(
                fontSize: 13.5,
                color: Color(0xFF94A3B8),
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 19,
                color: Color(0xFF64748B),
              ),
              suffixIcon: unitSearchQuery.isNotEmpty
                  ? IconButton(
                      key: const Key('booking_unit_search_clear'),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: Color(0xFF64748B),
                      ),
                      onPressed: onUnitSearchCleared,
                    )
                  : null,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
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
                  width: 1.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          categoriesAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (e, s) => const SizedBox.shrink(),
            data: (categories) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: categories.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        final isSelected = selectedAssetCategoryId == null;
                        return ChoiceChip(
                          label: const Text('Semua'),
                          selected: isSelected,
                          checkmarkColor: const Color(0xFFFFFFFF),
                          selectedColor: const Color(0xFF0F172A),
                          backgroundColor: const Color(0xFFFFFFFF),
                          side: BorderSide(
                            color: isSelected
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFE2E8F0),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => onAssetCategorySelected(null),
                          labelStyle: TextStyle(
                            color: isSelected
                                ? const Color(0xFFFFFFFF)
                                : const Color(0xFF475569),
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            fontSize: 12.5,
                          ),
                        );
                      }
                      final cat = categories[index - 1];
                      final isSelected = selectedAssetCategoryId == cat['id'];
                      return ChoiceChip(
                        label: Text(cat['name'] ?? ''),
                        selected: isSelected,
                        checkmarkColor: const Color(0xFFFFFFFF),
                        selectedColor: const Color(0xFF0F172A),
                        backgroundColor: const Color(0xFFFFFFFF),
                        side: BorderSide(
                          color: isSelected
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFE2E8F0),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => onAssetCategorySelected(
                          parseDirectRentalId(cat['id']),
                        ),
                        labelStyle: TextStyle(
                          color: isSelected
                              ? const Color(0xFFFFFFFF)
                              : const Color(0xFF475569),
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontSize: 12.5,
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
          if (isScheduledBooking && floatingAllowed) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Pilih nomor seri unit tertentu',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF111111),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Switch.adaptive(
                    key: const Key('toggle_pin_specific_unit'),
                    value: pinSpecificUnit,
                    activeThumbColor: const Color(0xFF111111),
                    onChanged: onPinSpecificUnitChanged,
                  ),
                ],
              ),
            ),
          ],
          if (assetValidationError != null) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.dangerLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: AppColors.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      assetValidationError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (showFloatingModels)
            _buildFloatingModelList()
          else
            _buildReadyAssetsList(),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          ),
          const Text(
            'DURASI & JADWAL',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 10),
          scheduleBlockWidget,
          const SizedBox(height: 12),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: isUnitSelected ? 1.0 : 0.55,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (durationValidationError != null) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.dangerLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 16,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            durationValidationError!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                readyAssetsAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (e, s) => const SizedBox.shrink(),
                  data: (assets) {
                    Map<String, dynamic>? matchedAsset;
                    for (final a in assets) {
                      if (parseDirectRentalId(a['id']) == selectedAssetId) {
                        matchedAsset = a;
                        break;
                      }
                    }
                    matchedAsset ??= selectedAsset;
                    final availableTiers =
                        (showFloatingModels && activeModel != null)
                            ? getAvailableTiersForModel(activeModel)
                            : (matchedAsset != null
                                ? getAvailableTiers(matchedAsset)
                                : getAvailableTiersForModel(activeModel));

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: availableTiers.map((tier) {
                              final isSelected = selectedRateHours == tier.hours &&
                                  selectedDurationUnit == tier.unit &&
                                  selectedDurationValue == tier.value;
                              return ChoiceChip(
                                label: Text(tier.label),
                                selected: isSelected,
                                checkmarkColor: const Color(0xFFFFFFFF),
                                selectedColor: const Color(0xFF0F172A),
                                backgroundColor: const Color(0xFFFFFFFF),
                                disabledColor: const Color(0xFFF8FAFC),
                                side: BorderSide(
                                  color: isSelected
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFE2E8F0),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                visualDensity: VisualDensity.compact,
                                onSelected: isUnitSelected
                                    ? (_) => onTierSelected(tier)
                                    : null,
                                labelStyle: TextStyle(
                                  fontSize: 12.5,
                                  color: isSelected
                                      ? const Color(0xFFFFFFFF)
                                      : const Color(0xFF475569),
                                  fontWeight: isSelected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        if (isUnitSelected && selectedDuration != null) ...[
                          const SizedBox(width: 8),
                          DirectRentalDurationMultiplierRow(
                            multiplier: durationMultiplier,
                            totalHours: selectedDuration!,
                            canDecrement: durationMultiplier > 1,
                            canIncrement:
                                durationMultiplier < maxDurationMultiplier,
                            onMultiplierChanged: onMultiplierChanged,
                          ),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: TextField(
                          controller: voucherController,
                          enabled: isUnitSelected,
                          textCapitalization: TextCapitalization.characters,
                          onChanged: (_) => onVoucherInputChanged(),
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: Color(0xFF0F172A),
                          ),
                          decoration: InputDecoration(
                            hintText: 'Kode voucher...',
                            hintStyle: const TextStyle(
                              fontSize: 13.5,
                              color: Color(0xFF94A3B8),
                            ),
                            prefixIcon: const Icon(
                              Icons.confirmation_number_outlined,
                              size: 18,
                              color: Color(0xFF64748B),
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0),
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFFE2E8F0),
                              ),
                            ),
                            disabledBorder: OutlineInputBorder(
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
                            side: const BorderSide(
                              color: AppColors.accentBorder,
                            ),
                          ),
                        ),
                        onPressed: (isUnitSelected && !isValidatingVoucher)
                            ? onValidateVoucher
                            : null,
                        child: isValidatingVoucher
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
                if (voucherMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    voucherMessage!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: discountAmount > 0
                          ? AppColors.success
                          : AppColors.danger,
                    ),
                  ),
                ],
              ],
            ),
          ),
          addonsSectionWidget,
        ],
      ),
    );
  }

  String? _resolveAssetBranchName(Map<dynamic, dynamic> asset) {
    final directName =
        (asset['affiliate'] is Map ? (asset['affiliate'] as Map)['name'] : null) ??
        (asset['branch'] is Map ? (asset['branch'] as Map)['name'] : null) ??
        asset['branch_name'] ??
        asset['affiliate_name'];
    final trimmed = directName?.toString().trim() ?? '';
    if (trimmed.isNotEmpty) return trimmed;
    final bId = parseDirectRentalId(asset['affiliate_id']) ??
        parseDirectRentalId(asset['branch_id']);
    if (bId != null) {
      for (final b in availableBranches) {
        if (parseDirectRentalId(b['id']) == bId) {
          final name = b['name']?.toString().trim() ?? '';
          if (name.isNotEmpty) return name;
        }
      }
    }
    return null;
  }

  Widget _buildReadyAssetsList() {
    return readyAssetsAsync.when(
      loading: () => const LinearProgressIndicator(),
      error: (e, _) => Text('Gagal memuat unit: $e'),
      data: (assets) {
        final filteredAssets = assets.where((a) {
          if (parseUnitIsAddon(a)) return false;
          final itemBranchId = parseDirectRentalId(a['affiliate_id']) ??
              parseDirectRentalId(a['branch_id']);
          if (!showAllBranchesUnits &&
              targetBranchId != null &&
              itemBranchId != null &&
              itemBranchId != targetBranchId) {
            return false;
          }
          final aId = parseDirectRentalId(a['id']);
          final isCurrentlySelected =
              selectedAssetId != null && aId == selectedAssetId;
          if (isCurrentlySelected) return true;
          final aModelId = parseDirectRentalId(a['model_id']) ??
              parseDirectRentalId(a['model']?['id']);
          final aCatId = parseDirectRentalId(a['model']?['category_id']);
          final matchesCategory = selectedAssetCategoryId == null ||
              aCatId == selectedAssetCategoryId;
          if (!matchesCategory) return false;
          if (isScheduledBooking &&
              pinSpecificUnit &&
              selectedModelId != null &&
              aModelId != selectedModelId) {
            return false;
          }
          return a is Map<String, dynamic> &&
              matchesUnitSearch(a, unitSearchQuery);
        }).toList();

        if (filteredAssets.isEmpty) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    unitSearchQuery.isNotEmpty
                        ? 'Tidak ada unit yang cocok dengan pencarian "$unitSearchQuery".'
                        : 'Tidak ada unit rental ready sewa saat ini di kategori ini.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final displayedAssets = showAllUnits
            ? filteredAssets
            : filteredAssets.take(initialUnitCap).toList();
        if (!showAllUnits && selectedAssetId != null) {
          final selectedInDisplayed = displayedAssets.any(
            (a) => parseDirectRentalId(a['id']) == selectedAssetId,
          );
          if (!selectedInDisplayed) {
            for (final a in filteredAssets) {
              if (parseDirectRentalId(a['id']) == selectedAssetId) {
                displayedAssets.insert(0, a);
                break;
              }
            }
          }
        }
        final hasMoreUnits =
            filteredAssets.length > initialUnitCap && !showAllUnits;
        final effectiveTotalUnits =
            (totalUnitsCount != null && totalUnitsCount! > filteredAssets.length)
            ? totalUnitsCount!
            : filteredAssets.length;
        final showTruncationBanner =
            effectiveTotalUnits > displayedAssets.length;

        return Column(
          children: [
            if (isLoadingServerUnits)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (showTruncationBanner)
              Container(
                key: const Key('booking_units_truncation_banner'),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: Color(0xFF475569),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Menampilkan ${displayedAssets.length} dari $effectiveTotalUnits unit. Ketik nama atau kode unit di pencarian untuk menemukan unit lainnya.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF475569),
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            for (int i = 0; i < displayedAssets.length; i++) ...[
              Builder(
                builder: (context) {
                  final asset = displayedAssets[i];
                  final assetId = parseDirectRentalId(asset['id']);
                  final modelId = parseDirectRentalId(asset['model_id']) ??
                      parseDirectRentalId(asset['model']?['id']);
                  final isSelected =
                      selectedAssetId != null && assetId == selectedAssetId;
                  final isAvailableOnSchedule =
                      isAssetAvailableForSchedule(assetId, modelId);
                  final model = asset['model'] ?? {};
                  final category = model['category'] ?? {};
                  final tiers = getAvailableTiers(asset);
                  final primaryRateLabel = formatPrimaryUnitRateLabel(tiers);
                  final snFormatted = formatLast4Sn(
                    asset['serial_number']?.toString(),
                  );
                  final grade = asset['condition_grade']?.toString();
                  final bh = asset['battery_health'];
                  final code = asset['asset_code']?.toString() ?? '';
                  final unitBranchName = showAllBranchesUnits && asset is Map
                      ? _resolveAssetBranchName(asset)
                      : null;
                  final conflictReason = getAssetConflictReason(assetId);
                  final metaText = !isAvailableOnSchedule
                      ? (conflictReason ?? 'Tidak tersedia pada jadwal ini')
                      : [
                          if (code.isNotEmpty) code,
                          if (unitBranchName != null && unitBranchName.isNotEmpty)
                            unitBranchName,
                          if (grade != null && grade.isNotEmpty) 'Grade $grade',
                          if (bh != null) 'BH $bh%',
                          if (snFormatted.isNotEmpty) 'SN: $snFormatted',
                        ].join(' • ');

                  return DirectRentalUnitSelectionRow(
                    isSelected: isSelected,
                    isEnabled: true,
                    isAvailable: isAvailableOnSchedule,
                    imageUrl: extractUnitImageUrl(
                      model: model is Map ? model : null,
                      asset: asset is Map ? asset : null,
                    ),
                    fallbackIcon: getDirectRentalCategoryIcon(category['name']),
                    title: model['name']?.toString() ?? '',
                    subtitle: metaText,
                    subtitleColor: isAvailableOnSchedule
                        ? const Color(0xFF6B7280)
                        : const Color(0xFFEF4444),
                    subtitleWeight: isAvailableOnSchedule
                        ? FontWeight.w400
                        : FontWeight.w500,
                    rateLabel: primaryRateLabel,
                    onTap: () => onAssetSelected(asset),
                  );
                },
              ),
            ],
            if (hasMoreUnits)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: InkWell(
                  key: const Key('booking_show_all_units'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: onShowAllUnits,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Text(
                      'Lihat semua (${filteredAssets.length} unit)',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ),
                ),
              ),
            if (hasMoreServerUnits &&
                onLoadMoreUnits != null &&
                (!hasMoreUnits || showAllUnits))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: isLoadingMoreServerUnits
                    ? const SizedBox(
                        height: 28,
                        width: 28,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : OutlinedButton.icon(
                        key: const Key('booking_load_more_units'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0F172A),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                        ),
                        onPressed: onLoadMoreUnits,
                        icon: const Icon(Icons.expand_more_rounded, size: 18),
                        label: const Text(
                          'Muat lebih banyak unit',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildFloatingModelList() {
    if (isLoadingModelAvailability) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: LinearProgressIndicator(),
      );
    }

    if (modelAvailabilityError != null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.dangerLight,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: AppColors.danger,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Gagal memuat ketersediaan model: $modelAvailabilityError',
                style: const TextStyle(fontSize: 12, color: AppColors.danger),
              ),
            ),
            TextButton(
              onPressed: onRetryModelAvailability,
              child: const Text('Coba Lagi'),
            ),
          ],
        ),
      );
    }

    final query = unitSearchQuery.trim().toLowerCase();
    final filteredModels = modelAvailabilityList.where((model) {
      if (parseModelIsAddon(model)) {
        return false;
      }
      final totalUnits = parseDirectRentalId(model['total_units']) ?? 0;
      if (totalUnits <= 0) {
        return false;
      }
      final modelId = parseDirectRentalId(model['id']);
      if (selectedModelId != null && modelId == selectedModelId) {
        return true;
      }
      final catId = parseDirectRentalId(model['category_id']) ??
          parseDirectRentalId(model['category']?['id']);
      if (selectedAssetCategoryId != null && catId != selectedAssetCategoryId) {
        return false;
      }
      if (query.isEmpty) return true;
      final name = model['name']?.toString().toLowerCase() ?? '';
      final brand = model['brand']?.toString().toLowerCase() ?? '';
      return name.contains(query) || brand.contains(query);
    }).toList();

    if (filteredModels.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Row(
          children: [
            Icon(Icons.inventory_2_outlined, color: AppColors.textMuted),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Tidak ada model perangkat tersedia pada kategori atau pencarian ini.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        for (int i = 0; i < filteredModels.length; i++) ...[
          Builder(
            builder: (context) {
              final model = filteredModels[i];
              final modelId = parseDirectRentalId(model['id']);
              final isSelected =
                  selectedModelId != null && selectedModelId == modelId;
              final availableSlots =
                  parseDirectRentalId(model['available_slots']) ?? 0;
              final totalUnits = parseDirectRentalId(model['total_units']) ?? 0;
              final isAvailable = availableSlots > 0;
              final category = model['category'] as Map?;
              final tiers = getAvailableTiersForModel(model);
              final primaryRateLabel = formatPrimaryUnitRateLabel(tiers);
              final subtitle = isAvailable
                  ? 'Tersedia $availableSlots dari $totalUnits unit'
                  : (isSelected ? 'Tidak tersedia pada jadwal ini' : 'Penuh');

              return DirectRentalUnitSelectionRow(
                itemKey: Key('floating_model_card_$modelId'),
                isSelected: isSelected,
                isEnabled: isAvailable,
                isAvailable: isAvailable,
                imageUrl: extractUnitImageUrl(model: model),
                fallbackIcon: getDirectRentalCategoryIcon(
                  category?['name']?.toString(),
                ),
                title: model['name']?.toString() ?? '',
                subtitle: subtitle,
                subtitleColor: isAvailable
                    ? const Color(0xFF6B7280)
                    : const Color(0xFFEF4444),
                subtitleWeight: isAvailable ? FontWeight.w400 : FontWeight.w500,
                rateLabel: primaryRateLabel,
                onTap: isAvailable ? () => onModelSelected(model) : null,
              );
            },
          ),
        ],
      ],
    );
  }
}
