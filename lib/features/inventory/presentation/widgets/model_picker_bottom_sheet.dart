import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../add_product_sheet.dart';
import 'inventory_sheet_helpers.dart';

class ModelPickerBottomSheet extends StatefulWidget {
  final List<Map<String, dynamic>> models;
  final int? selectedModelId;
  final bool canCreateModel;
  final VoidCallback onModelCreated;

  const ModelPickerBottomSheet({
    super.key,
    required this.models,
    this.selectedModelId,
    this.canCreateModel = true,
    required this.onModelCreated,
  });

  @override
  State<ModelPickerBottomSheet> createState() =>
      _ModelPickerBottomSheetState();
}

class _ModelPickerBottomSheetState extends State<ModelPickerBottomSheet> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreateModelSheet() async {
    final created = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (ctx) => AddProductSheet(onSuccess: widget.onModelCreated),
    );
    if (!mounted) return;
    final newId = (created?['id'] as num?)?.toInt();
    if (newId != null) {
      Navigator.pop(context, newId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filteredModels = q.isEmpty
        ? widget.models
        : widget.models.where((m) {
            final name = (m['name']?.toString() ?? '').toLowerCase();
            final brand = (m['brand']?.toString() ?? '').toLowerCase();
            final rawCat = m['category'];
            final category = rawCat is Map
                ? (rawCat['name']?.toString() ?? '').toLowerCase()
                : (m['category_name']?.toString() ?? '').toLowerCase();
            return name.contains(q) ||
                brand.contains(q) ||
                category.contains(q);
          }).toList();

    final sheetHeight = MediaQuery.sizeOf(context).height * 0.85;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return SizedBox(
      height: sheetHeight,
      child: Column(
        children: [
          // Pinned Top Drag Handle
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          // Pinned Top Title & Close Button
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Pilih Jenis / Model Barang',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('model_picker_close_button'),
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Color(0xFF64748B),
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          // Pinned Search Field (Never Covered by Keyboard)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              height: 44,
              child: TextField(
                key: const Key('model_picker_search_field'),
                controller: _searchController,
                autofocus: true,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF0F172A),
                ),
                onChanged: (val) => setState(() => _query = val),
                decoration: InputDecoration(
                  hintText: 'Cari nama model, merek, atau kategori...',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF94A3B8),
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: Color(0xFF64748B),
                  ),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          key: const Key('model_picker_search_clear'),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Color(0xFF64748B),
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFFE2E8F0),
                      width: 1,
                    ),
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
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          // Keyboard-Inset-Aware Scrollable Results List
          Expanded(
            child: filteredModels.isEmpty
                ? SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      20,
                      28,
                      20,
                      keyboardInset + 24,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.search_off_rounded,
                          size: 36,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _query.trim().isNotEmpty
                              ? 'Model "${_query.trim()}" tidak ditemukan.'
                              : 'Belum ada model katalog tersedia.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    key: const Key('model_picker_results_list'),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      20,
                      8,
                      20,
                      keyboardInset + 24,
                    ),
                    itemCount: filteredModels.length,
                    separatorBuilder: (_, _) => const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFF1F5F9),
                    ),
                    itemBuilder: (context, index) {
                      final m = filteredModels[index];
                      final id = (m['id'] as num?)?.toInt();
                      final name = m['name']?.toString() ?? '-';
                      final brand = m['brand']?.toString().trim() ?? '';
                      final rawCat = m['category'];
                      final category = rawCat is Map
                          ? (rawCat['name']?.toString().trim() ?? '')
                          : (m['category_name']?.toString().trim() ?? '');
                      final imageUrl = extractModelImageUrl(m);
                      final primaryRate = extractModelPrimaryRate(m);
                      final isSelected =
                          id != null && id == widget.selectedModelId;

                      final subtitleParts = <String>[
                        if (brand.isNotEmpty) brand,
                        if (category.isNotEmpty) category,
                        if (primaryRate != null && primaryRate.isNotEmpty)
                          primaryRate,
                      ];

                      return InkWell(
                        key: Key('model_picker_row_${id ?? index}'),
                        onTap: id == null
                            ? null
                            : () => Navigator.pop(context, id),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFF8FAFC)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              buildModelThumbnailWidget(
                                name,
                                imageUrl,
                                size: 40,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14.5,
                                        color: Color(0xFF0F172A),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (subtitleParts.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        subtitleParts.join(' • '),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF64748B),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (isSelected) ...[
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.check_rounded,
                                  size: 20,
                                  color: Color(0xFF0F172A),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (widget.canCreateModel && keyboardInset == 0)
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
                ),
                child: OutlinedButton(
                  key: const Key('model_picker_add_new_button'),
                  onPressed: _openCreateModelSheet,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0F172A),
                    side: const BorderSide(
                      color: Color(0xFFE2E8F0),
                      width: 1.2,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '+ Tambah Model Baru',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ==========================================
// EDIT ASSET SHEET (UPDATE EXISTING UNIT)
// ==========================================
