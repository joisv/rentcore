import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../shared/widgets/business_selector_sheet.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../cashier/presentation/widgets/report_shared_widgets.dart';

class InventoryOwnerOnlyPolicyBanner extends StatelessWidget {
  const InventoryOwnerOnlyPolicyBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Container(
        key: const Key('inventory_owner_only_notice'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: const Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 16,
              color: Color(0xFF64748B),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Pendaftaran unit baru hanya dapat dilakukan oleh Owner sesuai kebijakan bisnis.',
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF64748B),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InventoryBranchBar extends StatelessWidget {
  final BusinessState bizState;

  const InventoryBranchBar({super.key, required this.bizState});

  @override
  Widget build(BuildContext context) {
    final isConsolidated = bizState.isConsolidated;
    final branchName = isConsolidated
        ? 'Semua Cabang (Konsolidasi)'
        : (bizState.resolvedBranchName.isNotEmpty
            ? formatReportBranchName(bizState.resolvedBranchName)
            : 'Pilih Cabang');
    final isCentral = !isConsolidated && bizState.isCentralBranch;

    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Icon(
              isConsolidated
                  ? Icons.hub_outlined
                  : (isCentral
                      ? Icons.store_outlined
                      : Icons.storefront_outlined),
              size: 16,
              color: const Color(0xFF0F172A),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: 'Cabang: ',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                  children: [
                    TextSpan(
                      text: branchName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    if (isCentral)
                      const TextSpan(
                        text: ' (Pusat)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.info,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            InkWell(
              onTap: () => BusinessSelectorSheet.show(context),
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Ganti',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                    SizedBox(width: 2),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: AppColors.accent,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InventorySearchAndFilterBar extends StatelessWidget {
  final TextEditingController searchController;
  final bool hasActiveFilter;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onOpenFilterModal;

  const InventorySearchAndFilterBar({
    super.key,
    required this.searchController,
    required this.hasActiveFilter,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onOpenFilterModal,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 44,
              child: TextField(
                key: const Key('inventory_unified_search_field'),
                controller: searchController,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  hintText: 'Cari model, kode unit, atau serial number...',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF94A3B8),
                    fontWeight: FontWeight.w400,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: Color(0xFF94A3B8),
                  ),
                  suffixIcon: searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            size: 18,
                            color: Color(0xFF64748B),
                          ),
                          onPressed: onClearSearch,
                        )
                      : null,
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFFE2E8F0),
                      width: 1,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFF0F172A),
                      width: 1.4,
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFFE2E8F0),
                      width: 1,
                    ),
                  ),
                ),
                onChanged: onSearchChanged,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('inventory_filter_button'),
              onTap: onOpenFilterModal,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: hasActiveFilter
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFE2E8F0),
                    width: 1,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 20,
                      color: hasActiveFilter
                          ? const Color(0xFF0F172A)
                          : const Color(0xFF475569),
                    ),
                    if (hasActiveFilter)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          key: const Key('inventory_filter_active_dot'),
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Color(0xFF10B981),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class InventoryCategoryQuickFilterStrip extends StatelessWidget {
  final List<Map<String, dynamic>> categories;
  final int? activeCategoryId;
  final ValueChanged<int?> onSelectCategory;

  const InventoryCategoryQuickFilterStrip({
    super.key,
    required this.categories,
    required this.activeCategoryId,
    required this.onSelectCategory,
  });

  Widget _buildPill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : AppColors.canvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? AppColors.accentBorder
                  : AppColors.hairlineBorder,
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? AppColors.accent : AppColors.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            _buildPill(
              label: 'Semua',
              selected: activeCategoryId == null,
              onTap: () => onSelectCategory(null),
            ),
            ...categories.map((cat) {
              final catId = int.tryParse('${cat['id'] ?? ''}');
              final catName = cat['name']?.toString() ?? '';
              if (catId == null || catName.isEmpty) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _buildPill(
                  label: catName,
                  selected: activeCategoryId == catId,
                  onTap: () => onSelectCategory(
                    activeCategoryId == catId ? null : catId,
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
