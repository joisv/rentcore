import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/responsive_layout.dart';
import '../../../../shared/widgets/collateral_picker_section.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../organization/presentation/collateral_settings_screen.dart';

class DirectRentalStep2CustomerSection extends ConsumerWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController nameController;
  final TextEditingController phoneController;
  final TextEditingController addressController;
  final TextEditingController collateralNoteController;
  final TextEditingController collateralDepositController;
  final bool isSearchingCustomer;
  final VoidCallback onSearchCustomer;
  final String Function(BusinessState bizState) resolveEffectiveCollateralTypeId;
  final List<String> safeSlots;
  final String selectedSafeSlot;
  final bool isScheduledBooking;
  final ValueChanged<String> onCollateralTypeSelected;
  final ValueChanged<String?> onVaultSlotChanged;
  final Map<String, dynamic>? foundCustomer;
  final String? customerLookupMessage;

  const DirectRentalStep2CustomerSection({
    super.key,
    required this.formKey,
    required this.nameController,
    required this.phoneController,
    required this.addressController,
    required this.collateralNoteController,
    required this.collateralDepositController,
    required this.isSearchingCustomer,
    required this.onSearchCustomer,
    required this.resolveEffectiveCollateralTypeId,
    required this.safeSlots,
    required this.selectedSafeSlot,
    required this.isScheduledBooking,
    required this.onCollateralTypeSelected,
    required this.onVaultSlotChanged,
    required this.foundCustomer,
    required this.customerLookupMessage,
  });

  InputDecoration _unifiedFieldDecoration({
    String? hintText,
    Widget? prefixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(
        fontSize: 13.5,
        color: Color(0xFF94A3B8),
      ),
      prefixIcon: prefixIcon,
      isDense: true,
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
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
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.danger, width: 1.5),
      ),
    );
  }

  Widget _buildLabeledField({required String label, required Widget child}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }

  Widget _buildCollateralDisabledBanner(
    BuildContext context,
    WidgetRef ref,
    BusinessState bizState,
  ) {
    final canManageSettings =
        bizState.isCurrentUserOwner || bizState.currentUserRole == 'admin';

    return Container(
      key: const Key('step2_collateral_disabled_banner'),
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: AppColors.hairlineBorder, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.shield_outlined,
              size: 18,
              color: AppColors.inkMuted,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Jaminan & deposit belum aktif',
                  style: AppTextStyles.pageHeader.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkPrimary,
                    letterSpacing: -0.1,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  canManageSettings
                      ? 'Aktifkan jaminan dokumen atau deposit tunai di Pengaturan agar tampil saat transaksi.'
                      : 'Hubungi Owner atau Admin untuk mengaktifkan pencatatan jaminan atau deposit tunai.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.inkSecondary,
                    height: 1.4,
                  ),
                ),
                if (canManageSettings) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    key: const Key('step2_open_collateral_settings_button'),
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              const CollateralSettingsScreen(isReadOnly: false),
                        ),
                      );
                      if (!context.mounted) return;
                      await ref
                          .read(businessProvider.notifier)
                          .refreshSilently();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.accent,
                      backgroundColor: AppColors.accentSoft,
                      side: const BorderSide(
                        color: AppColors.accentBorder,
                        width: 1,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.badge),
                      ),
                    ),
                    icon: const Icon(Icons.settings_outlined, size: 15),
                    label: const Text(
                      'Buka Pengaturan',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bizState = ref.watch(businessProvider);
    final isWide = context.isWide;
    final isTablet = context.isTablet;

    final nameField = _buildLabeledField(
      label: 'Nama Penyewa *',
      child: TextFormField(
        key: const Key('step2_name_field'),
        controller: nameController,
        style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
        decoration: _unifiedFieldDecoration(
          hintText: 'Masukkan nama lengkap penyewa',
          prefixIcon: const Icon(
            Icons.person_outline_rounded,
            size: 20,
            color: Color(0xFF64748B),
          ),
        ),
        validator: (v) {
          if (v == null || v.trim().length < 3) {
            return 'Nama penyewa minimal 3 karakter';
          }
          return null;
        },
      ),
    );

    final phoneField = _buildLabeledField(
      label: 'Nomor WhatsApp *',
      child: TextFormField(
        key: const Key('step2_phone_field'),
        controller: phoneController,
        keyboardType: TextInputType.phone,
        style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
        decoration: _unifiedFieldDecoration(
          hintText: 'Contoh: 081234567890',
          prefixIcon: const Icon(
            Icons.phone_outlined,
            size: 20,
            color: Color(0xFF64748B),
          ),
        ),
        validator: (v) {
          if (v == null || v.trim().length < 8) {
            return 'Nomor WhatsApp wajib diisi minimal 8 digit';
          }
          return null;
        },
      ),
    );

    return Padding(
      padding: EdgeInsets.only(top: isWide ? 0 : 4),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    isWide ? 'Data Penyewa' : 'DATA PENYEWA',
                    style: isWide
                        ? const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: AppColors.inkPrimary,
                          )
                        : const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                            color: AppColors.inkMuted,
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  key: const Key('step2_search_customer_action'),
                  onTap: isSearchingCustomer ? null : onSearchCustomer,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: isSearchingCustomer
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF0F172A),
                            ),
                          )
                        : Text(
                            'Cari Pelanggan',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: isWide
                                  ? AppColors.accentPressed
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (isTablet)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: nameField),
                  const SizedBox(width: 12),
                  Expanded(child: phoneField),
                ],
              )
            else ...[
              nameField,
              const SizedBox(height: 14),
              phoneField,
            ],
            const SizedBox(height: 14),
            _buildLabeledField(
              label: 'Alamat (KTP/SIM) *',
              child: TextFormField(
                key: const Key('step2_address_field'),
                controller: addressController,
                maxLines: 3,
                minLines: 2,
                style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
                decoration: _unifiedFieldDecoration(
                  hintText: 'Jalan, nomor rumah, RT/RW, kelurahan, kecamatan, kota',
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(top: 2, bottom: 18),
                    child: Icon(
                      Icons.home_outlined,
                      size: 20,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.trim().length < 5) {
                    return 'Alamat (KTP/SIM) wajib diisi lengkap';
                  }
                  return null;
                },
              ),
            ),
            if (bizState.isCollateralEnabled)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: CollateralPickerSection(
                  activeTypes: bizState.activeCollateralTypes,
                  requireCollateral: bizState.requireCollateral,
                  selectedTypeId: resolveEffectiveCollateralTypeId(bizState),
                  useVaultDropdown: true,
                  vaultSlots: safeSlots,
                  selectedVaultSlot: safeSlots.contains(selectedSafeSlot)
                      ? selectedSafeSlot
                      : safeSlots.first,
                  vaultDropdownKey: const Key('step2_collateral_dropdown'),
                  isOptionalDetail: isScheduledBooking,
                  vaultOrNoteController: collateralNoteController,
                  depositController: collateralDepositController,
                  onTypeSelected: onCollateralTypeSelected,
                  onVaultSlotChanged: onVaultSlotChanged,
                ),
              )
            else
              _buildCollateralDisabledBanner(context, ref, bizState),
            if (foundCustomer != null && foundCustomer!['is_blacklisted'] == true)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.block_rounded, color: Color(0xFFDC2626), size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'DAFTAR HITAM (BLACKLIST)',
                            style: TextStyle(
                              color: Color(0xFFDC2626),
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            'Alasan: ${foundCustomer!['blacklist_reason'] ?? 'Pelanggan bermasalah'}',
                            style: const TextStyle(
                              color: Color(0xFFDC2626),
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else if (foundCustomer != null)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: AppColors.successLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_rounded, color: Color(0xFF047857), size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pelanggan Terdaftar • ${foundCustomer!['bookings_count'] ?? 0}x Sewa',
                        style: const TextStyle(
                          color: Color(0xFF047857),
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              )
            else if (customerLookupMessage != null)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  customerLookupMessage!,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
