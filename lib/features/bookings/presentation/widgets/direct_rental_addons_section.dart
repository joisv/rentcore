import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/currency_formatter.dart';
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
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
              ),
              const Text(
                'ADD-ON (OPSIONAL)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: Color(0xFF94A3B8),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                key: const Key('booking_addon_empty_state'),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Text(
                  'Belum ada unit add-on tersedia di cabang ini.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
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
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
            ),
            const Text(
              'ADD-ON (OPSIONAL)',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: Color(0xFF94A3B8),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 42,
              child: TextField(
                key: const Key('booking_addon_search_field'),
                controller: addonSearchController,
                onChanged: onSearchChanged,
                style: const TextStyle(fontSize: 13.5, color: Color(0xFF0F172A)),
                decoration: InputDecoration(
                  hintText: 'Cari add-on...',
                  hintStyle: const TextStyle(fontSize: 13.5, color: Color(0xFF94A3B8)),
                  prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0xFF64748B)),
                  suffixIcon: addonSearchQuery.isNotEmpty
                      ? IconButton(
                          key: const Key('booking_addon_search_clear'),
                          icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF64748B)),
                          onPressed: onSearchCleared,
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                    borderSide: const BorderSide(color: Color(0xFF0F172A), width: 1.5),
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
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  addonSearchQuery.isNotEmpty
                      ? 'Tidak ada add-on yang cocok dengan "$addonSearchQuery".'
                      : 'Tidak ada add-on tersedia.',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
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
                        final modelName = model['name']?.toString() ?? 'Aksesoris';
                        final price = computeAddonPrice(addon);
                        final assetCode = addon['asset_code']?.toString() ?? '-';

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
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
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => onToggleAddon(addon),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Checkbox(
                                      value: isSelected,
                                      activeColor: const Color(0xFF0F172A),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      onChanged: (_) => onToggleAddon(addon),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '$modelName • $assetCode',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w500,
                                          fontSize: 13.5,
                                          color: Color(0xFF0F172A),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '+ ${CurrencyFormatter.format(price)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12.5,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                        color: isSelected
                                            ? const Color(0xFF0F172A)
                                            : const Color(0xFF64748B),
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
              const Divider(height: 16, thickness: 1, color: Color(0xFFF1F5F9)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Subtotal Add-on (${selectedAddons.length}x)',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.format(addonSubtotal),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: Color(0xFF0F172A),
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
