import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/unit_thumbnail.dart';
import '../../../inventory/providers/asset_provider.dart';
import 'direct_rental_helpers.dart';

class DirectRentalAddonsSection extends StatelessWidget {
  final AsyncValue<List<dynamic>> readyAssetsAsync;
  final int? activeBranchId;
  final int? selectedAddonCategoryId;
  final TextEditingController addonSearchController;
  final String addonSearchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchCleared;
  final List<Map<String, dynamic>> selectedAddons;
  final double addonSubtotal;
  final double Function(Map<String, dynamic> addon) computeAddonPrice;
  final ValueChanged<Map<String, dynamic>> onToggleAddon;

  const DirectRentalAddonsSection({
    super.key,
    required this.readyAssetsAsync,
    required this.activeBranchId,
    required this.selectedAddonCategoryId,
    required this.addonSearchController,
    required this.addonSearchQuery,
    required this.onSearchChanged,
    required this.onSearchCleared,
    required this.selectedAddons,
    required this.addonSubtotal,
    required this.computeAddonPrice,
    required this.onToggleAddon,
  });

  @override
  Widget build(BuildContext context) {
    return readyAssetsAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (assets) {
        final addonAssets = assets.where((a) {
          if (!parseUnitIsAddon(a)) return false;
          final itemBranchId =
              parseDirectRentalId(a['affiliate_id']) ?? parseDirectRentalId(a['branch_id']);
          if (activeBranchId != null &&
              itemBranchId != null &&
              itemBranchId != activeBranchId) {
            return false;
          }
          return true;
        }).toList();

        if (addonAssets.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
              const Text(
                'ADD-ON / AKSESORIS (OPSIONAL)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: AppColors.inkMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                key: const Key('booking_addon_empty_state'),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Belum ada unit add-on tersedia di cabang ini.',
                  style: TextStyle(fontSize: 12, color: AppColors.inkMuted),
                ),
              ),
            ],
          );
        }

        final categoryFilteredAddons = selectedAddonCategoryId == null
            ? addonAssets
            : addonAssets
                .where((a) => a['model']?['category_id'] == selectedAddonCategoryId)
                .toList();

        final addonQuery = addonSearchQuery.trim().toLowerCase();
        final filteredAddons = addonQuery.isEmpty
            ? categoryFilteredAddons
            : categoryFilteredAddons.where((a) {
                final model = a['model'] as Map? ?? {};
                final category = model['category'] as Map? ?? {};
                final name = (model['name']?.toString() ?? '').toLowerCase();
                final brand = (model['brand']?.toString() ?? '').toLowerCase();
                final desc = (model['description']?.toString() ?? '').toLowerCase();
                final code = (a['asset_code']?.toString() ?? '').toLowerCase();
                final cat = (category['name']?.toString() ?? '').toLowerCase();
                return name.contains(addonQuery) ||
                    brand.contains(addonQuery) ||
                    desc.contains(addonQuery) ||
                    code.contains(addonQuery) ||
                    cat.contains(addonQuery);
              }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            const Text(
              'ADD-ON / AKSESORIS (OPSIONAL)',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: AppColors.inkMuted,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              child: TextField(
                key: const Key('booking_addon_search_field'),
                controller: addonSearchController,
                onChanged: onSearchChanged,
                style: const TextStyle(fontSize: 13, color: AppColors.inkPrimary),
                decoration: InputDecoration(
                  hintText: 'Cari aksesoris...',
                  hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                  prefixIcon: const Icon(Icons.search_rounded, size: 17, color: AppColors.inkMuted),
                  suffixIcon: addonSearchQuery.isNotEmpty
                      ? IconButton(
                          key: const Key('booking_addon_search_clear'),
                          icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.inkMuted),
                          onPressed: onSearchCleared,
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (filteredAddons.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  addonSearchQuery.isNotEmpty
                      ? 'Tidak ada add-on yang cocok dengan "$addonSearchQuery".'
                      : 'Tidak ada add-on tersedia.',
                  style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                ),
              )
            else
              Column(
                children: [
                  for (final rawAddon in filteredAddons)
                    Builder(
                      builder: (context) {
                        final addon = rawAddon is Map<String, dynamic>
                            ? rawAddon
                            : Map<String, dynamic>.from(rawAddon as Map);
                        final isSelected = selectedAddons.any((a) => a['id'] == addon['id']);
                        final model = addon['model'] as Map? ?? {};
                        final category = model['category'] as Map?;
                        final modelName = model['name']?.toString() ?? 'Aksesoris';
                        final price = computeAddonPrice(addon);
                        final assetCode = addon['asset_code']?.toString() ?? '-';

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFDBEAFE)
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => onToggleAddon(addon),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Checkbox(
                                      value: isSelected,
                                      activeColor: AppColors.accent,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      side: const BorderSide(
                                        color: Color(0xFF94A3B8),
                                        width: 1.5,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      onChanged: (_) => onToggleAddon(addon),
                                    ),
                                    const SizedBox(width: 6),
                                    UnitThumbnail(
                                      imageUrl: extractUnitImageUrl(
                                        model: model,
                                        asset: addon,
                                      ),
                                      fallbackIcon: getDirectRentalCategoryIcon(
                                        category?['name']?.toString(),
                                      ),
                                      size: 36,
                                      iconSize: 16,
                                      borderRadius: 8,
                                      backgroundColor: AppColors.canvas,
                                      iconColor: AppColors.inkSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            modelName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13.5,
                                              color: AppColors.inkPrimary,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            assetCode,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppColors.inkSecondary,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '+ ${CurrencyFormatter.format(price)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12.5,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            if (selectedAddons.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Subtotal Add-on (${selectedAddons.length}x)',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.format(addonSubtotal),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: AppColors.inkPrimary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
