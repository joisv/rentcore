import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../shared/widgets/airy_filter_pill.dart';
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
    return AiryFilterPill(
      label: label,
      isSelected: selected,
      onTap: onTap,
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

/// Unified Stitch filter toolbar (`InventoryTablet.html` & `InventoryGithub.html`):
/// `#F8FAFC` rounded card housing the search box, inline status filter chips,
/// and inline category pills in one cohesive block.
class InventoryTabletFilterToolbar extends StatelessWidget {
  final bool isCompact;
  final TextEditingController searchController;
  final String? activeStatusFilter;
  final int? activeCategoryId;
  final List<Map<String, dynamic>> categories;
  final int totalUnits;
  final int readyUnits;
  final int rentedUnits;
  final int maintenanceUnits;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final ValueChanged<String?> onSelectStatus;
  final ValueChanged<int?> onSelectCategory;
  final VoidCallback onOpenFilterModal;

  const InventoryTabletFilterToolbar({
    super.key,
    this.isCompact = false,
    required this.searchController,
    required this.activeStatusFilter,
    required this.activeCategoryId,
    required this.categories,
    required this.totalUnits,
    required this.readyUnits,
    required this.rentedUnits,
    required this.maintenanceUnits,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onSelectStatus,
    required this.onSelectCategory,
    required this.onOpenFilterModal,
  });

  @override
  Widget build(BuildContext context) {
    final hasAnyFilter =
        activeStatusFilter != null || activeCategoryId != null;

    Widget buildStatusChip(String label, String? statusValue) {
      final active = activeStatusFilter == statusValue;
      final radius = isCompact ? 8.0 : 9.0;
      return Material(
        color: active ? AppColors.inkPrimary : AppColors.canvas,
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          key: Key(
            '${isCompact ? 'inventory_mobile_status_' : 'inventory_tablet_status_'}${statusValue ?? 'all'}',
          ),
          borderRadius: BorderRadius.circular(radius),
          onTap: () => onSelectStatus(statusValue),
          child: Container(
            height: isCompact ? 30 : 32,
            padding: EdgeInsets.symmetric(horizontal: isCompact ? 11 : 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: active ? AppColors.inkPrimary : AppColors.hairlineBorder,
              ),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: isCompact ? 12 : 12.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? Colors.white : AppColors.inkSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget buildCatPill(String label, int? catId) {
      final active = activeCategoryId == catId;
      return Material(
        color: active ? AppColors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => onSelectCategory(active && catId != null ? null : catId),
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active ? AppColors.accentBorder : Colors.transparent,
              ),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? AppColors.accentPressed : AppColors.inkSecondary,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final searchField = SizedBox(
      height: isCompact ? 40 : 38,
      child: TextField(
        key: const Key('inventory_unified_search_field'),
        controller: searchController,
        style: const TextStyle(
          fontSize: 13,
          color: AppColors.inkPrimary,
        ),
        decoration: InputDecoration(
          hintText: isCompact
              ? 'Cari model, kode unit, atau serial number...'
              : 'Cari model, kode SKU, atau nomor seri...',
          hintStyle: const TextStyle(
            fontSize: 13,
            color: AppColors.inkMuted,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 18,
            color: AppColors.inkMuted,
          ),
          suffixIcon: searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(
                    Icons.clear_rounded,
                    size: 16,
                    color: AppColors.inkMuted,
                  ),
                  onPressed: onClearSearch,
                )
              : null,
          filled: true,
          fillColor: AppColors.canvas,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 9,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(
              color: AppColors.hairlineBorder,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(
              color: AppColors.inkPrimary,
              width: 1.3,
            ),
          ),
        ),
        onChanged: onSearchChanged,
      ),
    );

    final filterButton = Material(
      color: AppColors.canvas,
      borderRadius: BorderRadius.circular(isCompact ? 8 : 9),
      child: InkWell(
        key: const Key('inventory_filter_button'),
        onTap: onOpenFilterModal,
        borderRadius: BorderRadius.circular(isCompact ? 8 : 9),
        child: Container(
          width: isCompact ? 30 : 32,
          height: isCompact ? 30 : 32,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(isCompact ? 8 : 9),
            border: Border.all(
              color: hasAnyFilter
                  ? AppColors.inkPrimary
                  : AppColors.hairlineBorder,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                Icons.tune_rounded,
                size: 16,
                color: hasAnyFilter
                    ? AppColors.inkPrimary
                    : AppColors.inkSecondary,
              ),
              if (hasAnyFilter)
                Positioned(
                  top: 5,
                  right: 5,
                  child: Container(
                    key: const Key('inventory_filter_active_dot'),
                    width: 6,
                    height: 6,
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
    );

    final statusOnlyChips = <Widget>[
      buildStatusChip('Semua ($totalUnits)', null),
      buildStatusChip(
        '${isCompact ? 'Siap Sewa' : 'Tersedia'} ($readyUnits)',
        'ready',
      ),
      buildStatusChip(
        '${isCompact ? 'Sedang Sewa' : 'Disewa'} ($rentedUnits)',
        'rented',
      ),
      buildStatusChip('Perawatan ($maintenanceUnits)', 'maintenance'),
    ];
    final statusChipChildren = <Widget>[...statusOnlyChips, filterButton];

    if (isCompact) {
      return Container(
        key: const Key('inventory_mobile_filter_toolbar'),
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.hairlineBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            searchField,
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < statusOnlyChips.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          statusOnlyChips[i],
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                filterButton,
              ],
            ),
            if (categories.isNotEmpty) ...[
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    buildCatPill('Semua', null),
                    for (final cat in categories)
                      if (int.tryParse('${cat['id'] ?? ''}') != null &&
                          (cat['name']?.toString().trim().isNotEmpty ?? false))
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: buildCatPill(
                            cat['name'].toString().trim(),
                            int.parse('${cat['id']}'),
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      key: const Key('inventory_tablet_filter_toolbar'),
      margin: const EdgeInsets.fromLTRB(28, 6, 28, 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: 200,
                  maxWidth: 340,
                ),
                child: searchField,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: statusChipChildren,
              ),
            ],
          ),
          if (categories.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Text(
                    'Kategori:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ),
                buildCatPill('Semua', null),
                for (final cat in categories)
                  if (int.tryParse('${cat['id'] ?? ''}') != null &&
                      (cat['name']?.toString().trim().isNotEmpty ?? false))
                    buildCatPill(
                      cat['name'].toString().trim(),
                      int.parse('${cat['id']}'),
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
