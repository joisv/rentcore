import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../providers/asset_provider.dart';
import 'inventory_sheet_helpers.dart';

class FilterAsetBottomSheet extends ConsumerWidget {
  const FilterAsetBottomSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusFilter = ref.watch(selectedAssetStatusFilterProvider);
    final categoryFilter = ref.watch(selectedAssetCategoryFilterProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final hasActiveFilter = statusFilter != null || categoryFilter != null;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: buildAiryModalHeader(
                context,
                title: 'Filter Aset',
                trailingAction: hasActiveFilter
                    ? TextButton(
                        key: const Key('inventory_filter_reset_text_button'),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF64748B),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          ref
                              .read(selectedAssetCategoryFilterProvider.notifier)
                              .setFilter(null);
                          ref
                              .read(selectedAssetStatusFilterProvider.notifier)
                              .setFilter(null);
                        },
                        child: const Text(
                          'Reset',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      )
                    : null,
              ),
            ),
            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Status Unit',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildPill(
                          selected: statusFilter == null,
                          label: 'Semua Status',
                          onTap: () => ref
                              .read(selectedAssetStatusFilterProvider.notifier)
                              .setFilter(null),
                        ),
                        _buildPill(
                          selected: statusFilter == 'ready',
                          label: 'Siap Sewa',
                          onTap: () => ref
                              .read(selectedAssetStatusFilterProvider.notifier)
                              .setFilter('ready'),
                        ),
                        _buildPill(
                          selected: statusFilter == 'rented',
                          label: 'Sedang Sewa',
                          onTap: () => ref
                              .read(selectedAssetStatusFilterProvider.notifier)
                              .setFilter('rented'),
                        ),
                        _buildPill(
                          selected: statusFilter == 'maintenance',
                          label: 'Perawatan',
                          onTap: () => ref
                              .read(selectedAssetStatusFilterProvider.notifier)
                              .setFilter('maintenance'),
                        ),
                        _buildPill(
                          selected: statusFilter == 'in_transit',
                          label: 'Dalam Mutasi',
                          onTap: () => ref
                              .read(selectedAssetStatusFilterProvider.notifier)
                              .setFilter('in_transit'),
                        ),
                        _buildPill(
                          selected: statusFilter == 'pending_approval',
                          label: 'Menunggu Persetujuan',
                          onTap: () => ref
                              .read(selectedAssetStatusFilterProvider.notifier)
                              .setFilter('pending_approval'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFF1F5F9),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Kategori',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 10),
                    categoriesAsync.when(
                      data: (categories) => Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _buildPill(
                            selected: categoryFilter == null,
                            label: 'Semua Kategori',
                            onTap: () => ref
                                .read(
                                  selectedAssetCategoryFilterProvider.notifier,
                                )
                                .setFilter(null),
                          ),
                          ...categories.map((cat) {
                            final catId = cat['id'] as int?;
                            final catName = cat['name']?.toString() ?? '';
                            return _buildPill(
                              selected: categoryFilter == catId,
                              label: catName,
                              onTap: () => ref
                                  .read(
                                    selectedAssetCategoryFilterProvider.notifier,
                                  )
                                  .setFilter(catId),
                            );
                          }),
                        ],
                      ),
                      loading: () => const Padding(
                        padding: EdgeInsets.all(12),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                      error: (_, _) => const Text(
                        'Gagal memuat kategori',
                        style: TextStyle(fontSize: 12, color: AppColors.danger),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Color(0xFFF1F5F9), width: 1),
                ),
              ),
              child: SizedBox(
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F172A),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Terapkan Filter',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPill({
    required bool selected,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFE2E8F0),
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : const Color(0xFF475569),
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              fontSize: 12.5,
            ),
          ),
        ),
      ),
    );
  }
}
