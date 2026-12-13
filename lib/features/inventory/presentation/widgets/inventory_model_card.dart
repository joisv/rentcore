import 'package:flutter/material.dart';

import '../../../auth/providers/business_provider.dart';
import '../../../cashier/presentation/widgets/report_shared_widgets.dart';
import '../../../../core/constants/app_colors.dart';
import 'inventory_sheet_helpers.dart';

class InventoryModelAssetGroup {
  final String groupKey;
  final Map<String, dynamic> model;
  final List<Map<String, dynamic>> allUnits;
  final List<Map<String, dynamic>> visibleUnits;
  final int readyCount;
  final int totalCount;

  const InventoryModelAssetGroup({
    required this.groupKey,
    required this.model,
    required this.allUnits,
    required this.visibleUnits,
    required this.readyCount,
    required this.totalCount,
  });
}

class InventoryModelCard extends StatelessWidget {
  final BusinessState bizState;
  final InventoryModelAssetGroup group;
  final bool isExpanded;
  final bool forceExpandAll;
  final VoidCallback onToggleExpand;
  final ValueChanged<Map<String, dynamic>> onEditProduct;
  final ValueChanged<Map<String, dynamic>>? onDeleteProduct;
  final ValueChanged<int?> onAddUnit;
  final ValueChanged<int?>? onLoadUnits;
  final bool isLoadingUnits;
  final ValueChanged<Map<String, dynamic>> onEditUnit;
  final ValueChanged<Map<String, dynamic>> onDeleteUnit;
  final ValueChanged<Map<String, dynamic>> onApproveUnit;
  final ValueChanged<Map<String, dynamic>> onRejectUnit;

  const InventoryModelCard({
    super.key,
    required this.bizState,
    required this.group,
    required this.isExpanded,
    required this.forceExpandAll,
    required this.onToggleExpand,
    required this.onEditProduct,
    this.onDeleteProduct,
    required this.onAddUnit,
    this.onLoadUnits,
    this.isLoadingUnits = false,
    required this.onEditUnit,
    required this.onDeleteUnit,
    required this.onApproveUnit,
    required this.onRejectUnit,
  });

  static String _toTitleCase(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.split(RegExp(r'\s+')).map((word) {
      if (word.isEmpty) return word;
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    }).join(' ');
  }

  static String _formatSpecification(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';

    if (RegExp(r'mah\s*gb$', caseSensitive: false).hasMatch(s)) {
      s = s.replaceAll(RegExp(r'gb$', caseSensitive: false), '').trim();
    }

    final mahMatch = RegExp(
      r'^(\d+)\s*mah$',
      caseSensitive: false,
    ).firstMatch(s);
    if (mahMatch != null) {
      final numVal = int.tryParse(mahMatch.group(1)!) ?? 0;
      final formattedNum = numVal >= 1000
          ? numVal.toString().replaceAllMapped(
              RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
              (m) => '${m[1]}.',
            )
          : numVal.toString();
      return '$formattedNum mAh';
    }

    final tbMatch = RegExp(r'^(\d+)\s*tb$', caseSensitive: false).firstMatch(s);
    if (tbMatch != null) {
      return '${tbMatch.group(1)} TB';
    }

    final gbMatch = RegExp(r'^(\d+)\s*gb$', caseSensitive: false).firstMatch(s);
    if (gbMatch != null) {
      return '${gbMatch.group(1)} GB';
    }

    final numOnly = int.tryParse(s);
    if (numOnly != null) {
      if (numOnly >= 1000) {
        final formattedNum = numOnly.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        );
        return '$formattedNum mAh';
      } else {
        return '$numOnly GB';
      }
    }

    return _toTitleCase(s);
  }

  static String _buildModelMetadata(Map<String, dynamic> model) {
    final rawCat = model['category'];
    final category = rawCat is Map ? Map<String, dynamic>.from(rawCat) : null;
    final catName = category?['name']?.toString().trim() ?? '';
    final brand = model['brand']?.toString().trim() ?? '';
    final color = _toTitleCase(model['color']?.toString() ?? '');
    final formattedSpec = _formatSpecification(
      model['storage_capacity']?.toString() ?? '',
    );

    final colorSpecParts = <String>[
      if (color.isNotEmpty) color,
      if (formattedSpec.isNotEmpty) formattedSpec,
    ];
    final colorSpec = colorSpecParts.join(' / ');

    final segments = <String>[];
    final seen = <String>{};
    void addUnique(String value) {
      final cleaned = value.trim();
      if (cleaned.isEmpty) return;
      if (seen.add(cleaned.toLowerCase())) {
        segments.add(cleaned);
      }
    }

    addUnique(brand);
    if (catName.isNotEmpty) {
      addUnique(catName);
    } else if (brand.isEmpty) {
      addUnique('Gadget');
    }
    addUnique(colorSpec);

    return segments.join(' • ');
  }

  Widget _buildStockPill(int readyCount, int totalCount) {
    final hasReady = readyCount > 0;
    final bgColor = hasReady ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9);
    final textColor =
        hasReady ? const Color(0xFF047857) : const Color(0xFF64748B);
    final text = '$readyCount Siap Sewa • $totalCount Total';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: textColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _buildStatusPill(String status) {
    final (String label, Color bg, Color text, Color? borderColor) =
        switch (status.toLowerCase()) {
      'ready' || 'siap sewa' => (
        'Siap Sewa',
        const Color(0xFFECFDF5),
        const Color(0xFF047857),
        null,
      ),
      'pending_approval' || 'menunggu persetujuan' => (
        'Menunggu Persetujuan',
        const Color(0xFFFFFBEB),
        const Color(0xFFB45309),
        const Color(0xFFFDE68A),
      ),
      'rejected' || 'ditolak' => (
        'Ditolak',
        const Color(0xFFFEF2F2),
        const Color(0xFFDC2626),
        const Color(0xFFFECACA),
      ),
      'rented' || 'sedang sewa' => (
        'Sedang Sewa',
        const Color(0xFFEFF6FF),
        const Color(0xFF1D4ED8),
        null,
      ),
      'maintenance' || 'perawatan' => (
        'Perawatan',
        const Color(0xFFFFFBEB),
        const Color(0xFFB45309),
        null,
      ),
      'in_transit' || 'dalam mutasi' => (
        'Dalam Mutasi',
        const Color(0xFFFAF5FF),
        const Color(0xFF7E22CE),
        null,
      ),
      _ => (
        status,
        const Color(0xFFF1F5F9),
        const Color(0xFF475569),
        null,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: borderColor != null
            ? Border.all(color: borderColor, width: 1)
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: text,
        ),
      ),
    );
  }

  Widget _buildPhysicalUnitRow(Map<String, dynamic> unit) {
    final assetCode = unit['asset_code']?.toString() ?? '-';
    final rawSn = unit['serial_number']?.toString().trim() ?? '';
    final grade = unit['condition_grade']?.toString().trim() ?? '';
    final battery = unit['battery_health'] != null
        ? int.tryParse(unit['battery_health'].toString())
        : null;
    final status = unit['status']?.toString() ?? 'ready';
    final rawAff = unit['affiliate'] ?? unit['branch'];
    final rawBranch =
        rawAff is Map ? (rawAff['name']?.toString().trim() ?? '') : '';
    final bizBranches =
        (bizState.currentBusiness?['branches'] as List<dynamic>?) ?? const [];
    final showBranch = bizState.isConsolidated || bizBranches.length > 1;
    final formattedBranch = (showBranch && rawBranch.isNotEmpty)
        ? formatReportBranchName(rawBranch)
        : '';

    final specParts = <String>[
      if (rawSn.isNotEmpty) 'SN: $rawSn',
      if (grade.isNotEmpty) 'Grade $grade',
      if (battery != null && battery > 0) 'BH $battery%',
      if (formattedBranch.isNotEmpty) formattedBranch,
    ];

    final isPendingApproval = status.toLowerCase() == 'pending_approval';
    final showOwnerApprovalActions =
        isPendingApproval && bizState.isCurrentUserOwner;

    return InkWell(
      onTap: () => onEditUnit(unit),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        assetCode,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (specParts.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          specParts.join(' • '),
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
                const SizedBox(width: 8),
                _buildStatusPill(status),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Edit Unit',
                  child: InkWell(
                    key: Key('edit_unit_btn_${unit['id']}'),
                    onTap: () => onEditUnit(unit),
                    borderRadius: BorderRadius.circular(8),
                    child: const SizedBox(
                      width: 32,
                      height: 32,
                      child: Icon(
                        Icons.edit_outlined,
                        size: 17,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: 'Hapus Unit',
                  child: InkWell(
                    key: Key('delete_unit_btn_${unit['id']}'),
                    onTap: () => onDeleteUnit(unit),
                    borderRadius: BorderRadius.circular(8),
                    child: const SizedBox(
                      width: 32,
                      height: 32,
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: 17,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (showOwnerApprovalActions) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    height: 32,
                    child: ElevatedButton(
                      key: Key('approve_unit_btn_${unit['id']}'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => onApproveUnit(unit),
                      child: const Text(
                        'Setujui',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 32,
                    child: OutlinedButton(
                      key: Key('reject_unit_btn_${unit['id']}'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(
                          color: Color(0xFFE2E8F0),
                          width: 1,
                        ),
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => onRejectUnit(unit),
                      child: const Text(
                        'Tolak',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final product = group.model;
    final name = product['name']?.toString() ?? '-';
    final imageUrl = extractModelImageUrl(product);
    final rawTiers = product['pricing_tiers'] ?? product['pricingTiers'];
    final tiers = rawTiers is List
        ? rawTiers
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final dailyRateText = extractModelPrimaryRate(product, tiersOverride: tiers);
    final metadataText = _buildModelMetadata(product);
    final modelId = int.tryParse(product['id']?.toString() ?? '');
    final unloadedCount = group.totalCount > group.allUnits.length
        ? group.totalCount - group.allUnits.length
        : 0;
    final canManageCatalog =
        bizState.isCurrentUserOwner || bizState.currentUserRole == 'admin';
    // Models are business-level; only an id-less orphan group cannot be deleted.
    final canDeleteModel = modelId != null &&
        bizState.isCurrentUserOwner &&
        onDeleteProduct != null;

    final visibleUnits = group.visibleUnits;
    final bool effectiveExpanded = forceExpandAll || isExpanded;
    final bool hasCollapseToggle = !forceExpandAll && visibleUnits.length > 4;
    final displayedUnits = (!effectiveExpanded && hasCollapseToggle)
        ? visibleUnits.take(4).toList()
        : visibleUnits;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    buildModelThumbnailWidget(name, imageUrl, size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15.5,
                                    color: Color(0xFF0F172A),
                                    letterSpacing: -0.2,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (dailyRateText != null) ...[
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    dailyRateText,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: Color(0xFF0F172A),
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.end,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (metadataText.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              metadataText,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w400,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          const SizedBox(height: 8),
                          _buildStockPill(group.readyCount, group.totalCount),
                        ],
                      ),
                    ),
                    if (canManageCatalog)
                      PopupMenuButton<String>(
                        key: Key('model_menu_btn_${modelId ?? group.groupKey}'),
                        tooltip: 'Opsi Model',
                        padding: EdgeInsets.zero,
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          size: 20,
                          color: Color(0xFF64748B),
                        ),
                        onSelected: (value) {
                          if (value == 'edit') {
                            onEditProduct(product);
                          } else if (value == 'delete') {
                            onDeleteProduct?.call(product);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem<String>(
                            key: Key(
                              'edit_model_btn_${modelId ?? group.groupKey}',
                            ),
                            value: 'edit',
                            child: const Text('Edit Tarif'),
                          ),
                          if (canDeleteModel)
                            PopupMenuItem<String>(
                              key: Key('delete_model_btn_$modelId'),
                              value: 'delete',
                              child: const Text(
                                'Hapus Model',
                                style: TextStyle(color: Color(0xFFDC2626)),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
                if (bizState.canRegisterUnits) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      height: 34,
                      child: ElevatedButton(
                        key: Key('add_unit_btn_${modelId ?? group.groupKey}'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F172A),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        onPressed: () => onAddUnit(modelId),
                        child: const Text(
                          '+ Tambah Unit',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          if (displayedUnits.isEmpty)
            Container(
              color: const Color(0xFFF8FAFC),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    unloadedCount > 0
                        ? '$unloadedCount unit terdaftar — belum dimuat'
                        : 'Belum ada unit fisik terdaftar',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                  if (unloadedCount > 0 && modelId != null ||
                      bizState.canRegisterUnits) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (unloadedCount > 0 && modelId != null)
                          InkWell(
                            key: Key('load_units_btn_$modelId'),
                            onTap: isLoadingUnits
                                ? null
                                : () => onLoadUnits?.call(modelId),
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: isLoadingUnits
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(
                                      'Muat unit',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.accent,
                                      ),
                                    ),
                            ),
                          ),
                        if (bizState.canRegisterUnits)
                          InkWell(
                            onTap: () => onAddUnit(modelId),
                            borderRadius: BorderRadius.circular(6),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Text(
                                '+ Tambah Unit',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            )
          else ...[
            for (var i = 0; i < displayedUnits.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: Color(0xFFF1F5F9),
                ),
              _buildPhysicalUnitRow(displayedUnits[i]),
            ],
            if (hasCollapseToggle) ...[
              const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
              InkWell(
                key: Key('inventory_expand_units_${group.groupKey}'),
                onTap: onToggleExpand,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  child: Text(
                    effectiveExpanded
                        ? 'Tampilkan lebih sedikit'
                        : 'Lihat semua (${visibleUnits.length} unit)',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
