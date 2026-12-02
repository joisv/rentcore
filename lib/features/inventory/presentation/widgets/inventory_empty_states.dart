import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../shared/widgets/business_selector_sheet.dart';

class InventorySearchEmptyState extends StatelessWidget {
  final String searchQuery;
  final Future<void> Function() onRefresh;
  final VoidCallback onClearSearch;

  const InventorySearchEmptyState({
    super.key,
    required this.searchQuery,
    required this.onRefresh,
    required this.onClearSearch,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(
                Icons.search_off_rounded,
                size: 26,
                color: Color(0xFF64748B),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Tidak Ada Aset Ditemukan',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 17,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tidak ada model atau unit fisik yang cocok dengan pencarian "$searchQuery".',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF64748B),
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: SizedBox(
              height: 44,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.clear_rounded, size: 16),
                label: const Text(
                  'Reset Pencarian',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                onPressed: onClearSearch,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class InventoryFilterEmptyState extends StatelessWidget {
  final Future<void> Function() onRefresh;
  final VoidCallback onResetFilters;

  const InventoryFilterEmptyState({
    super.key,
    required this.onRefresh,
    required this.onResetFilters,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(
                Icons.filter_alt_off_outlined,
                size: 26,
                color: Color(0xFF64748B),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Tidak Ada Aset Sesuai Filter',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 17,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tidak ditemukan model atau unit inventaris dengan status atau kategori yang dipilih.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF64748B),
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: SizedBox(
              height: 44,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.clear_rounded, size: 16),
                label: const Text(
                  'Reset Semua Filter',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                onPressed: onResetFilters,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class InventoryNoBusinessView extends StatelessWidget {
  const InventoryNoBusinessView({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.storefront_outlined,
              size: 48,
              color: Color(0xFF64748B),
            ),
            const SizedBox(height: 16),
            const Text(
              'Belum Ada Bisnis Rental',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 18,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Silakan pilih atau daftarkan bisnis rental Anda untuk mengelola inventaris.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => BusinessSelectorSheet.show(context),
              child: const Text('Pilih Bisnis Rental'),
            ),
          ],
        ),
      ),
    );
  }
}

class InventoryOnboardingEmptyState extends StatelessWidget {
  final bool hasModels;
  final bool canRegisterUnits;
  final VoidCallback onCreateModel;
  final VoidCallback? onRegisterUnit;
  final VoidCallback onOpenBulkImport;
  final Future<void> Function() onRefresh;
  final GlobalKey? stepsStripSpotlightKey;
  final GlobalKey? addModelSpotlightKey;
  final GlobalKey? importSpotlightKey;

  const InventoryOnboardingEmptyState({
    super.key,
    this.hasModels = false,
    this.canRegisterUnits = true,
    required this.onCreateModel,
    this.onRegisterUnit,
    required this.onOpenBulkImport,
    required this.onRefresh,
    this.stepsStripSpotlightKey,
    this.addModelSpotlightKey,
    this.importSpotlightKey,
  });

  @override
  Widget build(BuildContext context) {
    final bool canRegisterUnit = hasModels && onRegisterUnit != null;
    final String primaryLabel = canRegisterUnit
        ? '+ Tambah Unit Fisik'
        : '+ Buat Jenis / Model Barang';
    final VoidCallback primaryAction =
        canRegisterUnit ? onRegisterUnit! : onCreateModel;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                                width: 1,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.inventory_2_outlined,
                              size: 24,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Belum Ada Barang Sewa',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 20,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Buat jenis barang & tarif sewa terlebih dahulu, atau pindahkan daftar stok dari WhatsApp / Excel.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 18),
                        KeyedSubtree(
                          key: stepsStripSpotlightKey,
                          child: Container(
                            key: const Key('inventory_empty_steps_strip'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                                width: 1,
                              ),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    '1. Model & Tarif',
                                    key: Key('inventory_empty_step_1_title'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF475569),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10),
                                  child: Text(
                                    '→',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    '2. Unit Fisik',
                                    key: Key('inventory_empty_step_2_title'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF475569),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        if (canRegisterUnits) ...[
                          SizedBox(
                            key: addModelSpotlightKey,
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton(
                              key: const Key('inventory_empty_primary_cta'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 0,
                              ),
                              onPressed: primaryAction,
                              child: Text(
                                primaryLabel,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            key: importSpotlightKey,
                            width: double.infinity,
                            height: 48,
                            child: OutlinedButton.icon(
                              key: const Key(
                                'inventory_empty_whatsapp_import_cta',
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: const Color(0xFFFFFFFF),
                                foregroundColor: const Color(0xFF0F172A),
                                elevation: 0,
                                side: const BorderSide(
                                  color: Color(0xFFE2E8F0),
                                  width: 1,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: onOpenBulkImport,
                              icon: const Icon(
                                Icons.upload_file_outlined,
                                size: 18,
                                color: Color(0xFF0F172A),
                              ),
                              label: const Text(
                                'Impor dari WhatsApp / Excel',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Salin daftar dari catatan WA atau file Excel untuk input massal dalam 30 detik.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                              height: 1.4,
                            ),
                          ),
                        ] else
                          Container(
                            key: const Key('inventory_owner_only_notice'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                                width: 1,
                              ),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.lock_outline_rounded,
                                  size: 16,
                                  color: Color(0xFF64748B),
                                ),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Pendaftaran model dan unit baru hanya dapat dilakukan oleh Owner.',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: Color(0xFF64748B),
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
