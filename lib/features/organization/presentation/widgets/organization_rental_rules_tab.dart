import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../shared/widgets/airy_settings_widgets.dart';
import '../../../auth/providers/business_provider.dart';
import '../../providers/organization_provider.dart';

/// Tab 3 of ManageOrganizationScreen: identity limits, add-on quotas, and branch unit registration policy.
class OrganizationRentalRulesTab extends ConsumerStatefulWidget {
  final int businessId;
  final Map<String, dynamic>? initialRules;
  final bool isOwnerOrAdmin;
  final bool isOwner;

  const OrganizationRentalRulesTab({
    super.key,
    required this.businessId,
    required this.initialRules,
    required this.isOwnerOrAdmin,
    this.isOwner = false,
  });

  @override
  ConsumerState<OrganizationRentalRulesTab> createState() =>
      _OrganizationRentalRulesTabState();
}

class _OrganizationRentalRulesTabState
    extends ConsumerState<OrganizationRentalRulesTab> {
  static const List<int> _turnaroundBufferOptions = [0, 30, 60, 90, 120];

  late bool _idLimitEnabled;
  late TextEditingController _maxPrimaryController;
  late bool _addonsEnabled;
  late bool _unlimitedAddons;
  late TextEditingController _maxAddonsController;
  late String _branchUnitRegistrationPolicy;
  late int _turnaroundBufferMinutes;
  bool _isSaving = false;

  static int _normalizeTurnaroundBuffer(dynamic raw) {
    final parsed = raw is num
        ? raw.toInt()
        : int.tryParse(raw?.toString().trim() ?? '');
    if (parsed != null && _turnaroundBufferOptions.contains(parsed)) {
      return parsed;
    }
    return 60;
  }

  static String _normalizeUnitRegistrationPolicy(dynamic raw) {
    final val = (raw?.toString() ?? '').trim().toLowerCase();
    if (val == 'require_owner_approval' ||
        val == 'owner_only' ||
        val == 'self_service') {
      return val;
    }
    return 'self_service';
  }

  @override
  void initState() {
    super.initState();
    final rules = widget.initialRules ?? {};
    _idLimitEnabled = rules['id_document_limit_enabled'] ?? true;
    _maxPrimaryController = TextEditingController(
      text: (rules['max_primary_devices_per_id'] ?? 1).toString(),
    );
    _addonsEnabled = rules['addons_enabled'] ?? true;
    _unlimitedAddons = rules['max_addons_per_rental'] == null;
    _maxAddonsController = TextEditingController(
      text: (rules['max_addons_per_rental'] ?? 5).toString(),
    );
    _branchUnitRegistrationPolicy = _normalizeUnitRegistrationPolicy(
      rules['branch_unit_registration_policy'],
    );
    _turnaroundBufferMinutes = _normalizeTurnaroundBuffer(
      rules['turnaround_buffer_minutes'],
    );
  }

  @override
  void didUpdateWidget(covariant OrganizationRentalRulesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialRules != oldWidget.initialRules &&
        widget.initialRules != null) {
      final rules = widget.initialRules!;
      setState(() {
        _idLimitEnabled = rules['id_document_limit_enabled'] ?? true;
        _maxPrimaryController.text =
            (rules['max_primary_devices_per_id'] ?? 1).toString();
        _addonsEnabled = rules['addons_enabled'] ?? true;
        _unlimitedAddons = rules['max_addons_per_rental'] == null;
        _maxAddonsController.text =
            (rules['max_addons_per_rental'] ?? 5).toString();
        _branchUnitRegistrationPolicy = _normalizeUnitRegistrationPolicy(
          rules['branch_unit_registration_policy'],
        );
        _turnaroundBufferMinutes = _normalizeTurnaroundBuffer(
          rules['turnaround_buffer_minutes'],
        );
      });
    }
  }

  @override
  void dispose() {
    _maxPrimaryController.dispose();
    _maxAddonsController.dispose();
    super.dispose();
  }

  Future<void> _saveRules() async {
    final maxPrimary = int.tryParse(_maxPrimaryController.text.trim()) ?? 1;
    final maxAddons = int.tryParse(_maxAddonsController.text.trim()) ?? 5;

    setState(() => _isSaving = true);
    final messenger = ScaffoldMessenger.of(context);

    final payload = <String, dynamic>{
      'id_document_limit_enabled': _idLimitEnabled,
      'max_primary_devices_per_id': maxPrimary,
      'addons_enabled': _addonsEnabled,
      'allow_unlimited_addons': _unlimitedAddons,
      'turnaround_buffer_minutes': _turnaroundBufferMinutes,
      if (!_unlimitedAddons) 'max_addons_per_rental': maxAddons,
      if (widget.isOwner)
        'branch_unit_registration_policy': _branchUnitRegistrationPolicy,
    };

    final success = await ref
        .read(organizationProvider.notifier)
        .updateRentalRules(payload);

    if (mounted) {
      setState(() => _isSaving = false);
      if (success) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Kebijakan sewa dan add-on berhasil disimpan!'),
            backgroundColor: AppColors.success,
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Gagal menyimpan kebijakan: ${ref.read(organizationProvider).error ?? 'Terjadi kesalahan'}',
            ),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bizState = ref.watch(businessProvider);
    final orgBranches = ref.watch(organizationProvider.select((s) => s.branches));
    final orgActiveBranchCount = orgBranches
        .where((b) => b is Map && b['is_active'] != false)
        .length;
    final hasMultiBranches =
        orgActiveBranchCount > 1 || bizState.hasMultipleBranches;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AirySettingsColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AirySettingsColors.border),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          color: AirySettingsColors.obsidian,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Kelola aturan batas sewa per dokumen identitas (KTP/SIM) dan fitur aksesoris add-on agar operasional toko tetap aman dan terkontrol.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.45,
                              color: AirySettingsColors.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                airyHairlineDivider(),

                // Section 1: Identity Document Rental Limit
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Batas Dokumen Identitas (KTP / SIM)',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: AirySettingsColors.obsidian,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Kontrol berapa banyak perangkat utama yang boleh disewa oleh 1 identitas pelanggan.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AirySettingsColors.inkSecondary,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Batasi Sewa per Dokumen Identitas',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                    color: AirySettingsColors.obsidian,
                                  ),
                                ),
                                SizedBox(height: 3),
                                Text(
                                  'Mencegah 1 pelanggan menyewa unit utama melebihi kuota sebelum sewa sebelumnya dikembalikan.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AirySettingsColors.inkSecondary,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          airySwitch(
                            value: _idLimitEnabled,
                            onChanged: widget.isOwnerOrAdmin
                                ? (val) => setState(() => _idLimitEnabled = val)
                                : null,
                          ),
                        ],
                      ),
                      if (_idLimitEnabled) ...[
                        const SizedBox(height: 16),
                        airyHairlineDivider(),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Maksimal Unit Utama per Identitas',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13.5,
                                      color: AirySettingsColors.obsidian,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Default: 1 unit utama (Kamera, Kendaraan, Tenda, Konsol, Gadget)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AirySettingsColors.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            SizedBox(
                              width: 80,
                              child: TextFormField(
                                controller: _maxPrimaryController,
                                enabled: widget.isOwnerOrAdmin,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AirySettingsColors.obsidian,
                                ),
                                decoration: airyInputDecoration(
                                  enabled: widget.isOwnerOrAdmin,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AirySettingsColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AirySettingsColors.border,
                            ),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 16,
                                color: AirySettingsColors.inkMuted,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Add-on (power bank, charger) TIDAK dihitung sebagai perangkat utama.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AirySettingsColors.inkMuted,
                                    fontWeight: FontWeight.w500,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                airyHairlineDivider(),

                // Section 2: Add-on Accessories Feature
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Fitur Add-on & Aksesoris Sewa',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: AirySettingsColors.obsidian,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Atur ketersediaan dan kuota sewa aksesoris tambahan (Power Bank, Charger, Tripod, dll).',
                        style: TextStyle(
                          fontSize: 12,
                          color: AirySettingsColors.inkSecondary,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Aktifkan Fitur Add-on / Aksesoris',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                    color: AirySettingsColors.obsidian,
                                  ),
                                ),
                                SizedBox(height: 3),
                                Text(
                                  'Izinkan kasir menambahkan item add-on bersama unit utama saat membuat transaksi sewa.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AirySettingsColors.inkSecondary,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          airySwitch(
                            value: _addonsEnabled,
                            onChanged: widget.isOwnerOrAdmin
                                ? (val) => setState(() => _addonsEnabled = val)
                                : null,
                          ),
                        ],
                      ),
                      if (_addonsEnabled) ...[
                        const SizedBox(height: 16),
                        airyHairlineDivider(),
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Tanpa Batas Unit Add-on (Unlimited)',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                              color: AirySettingsColors.obsidian,
                            ),
                          ),
                          subtitle: const Text(
                            'Pelanggan dapat menyewa add-on sebanyak stok fisik yang tersedia.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AirySettingsColors.inkSecondary,
                            ),
                          ),
                          value: _unlimitedAddons,
                          activeColor: AirySettingsColors.obsidian,
                          onChanged: widget.isOwnerOrAdmin
                              ? (val) => setState(
                                  () => _unlimitedAddons = val ?? false,
                                )
                              : null,
                        ),
                        if (!_unlimitedAddons) ...[
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Maksimal Unit Add-on per Sewa',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13.5,
                                        color: AirySettingsColors.obsidian,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Batas kuota total add-on dalam 1 struk sewa',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AirySettingsColors.inkSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              SizedBox(
                                width: 80,
                                child: TextFormField(
                                  controller: _maxAddonsController,
                                  enabled: widget.isOwnerOrAdmin,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AirySettingsColors.obsidian,
                                  ),
                                  decoration: airyInputDecoration(
                                    enabled: widget.isOwnerOrAdmin,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),

                // Section 3: Branch Unit Registration Policy (only for multi-branch stores)
                if (hasMultiBranches) ...[
                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: Color(0xFFF1F5F9),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Kebijakan Registrasi Unit Cabang',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Atur kewenangan staf cabang saat menambahkan unit fisik baru ke daftar aset.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _buildUnitRegistrationPolicyOption(
                          value: 'self_service',
                          title: 'Bebas Daftarkan Sendiri',
                          subtitle:
                              'Cabang dapat langsung menambahkan unit fisik baru ke stok siap sewa.',
                        ),
                        const SizedBox(height: 10),
                        _buildUnitRegistrationPolicyOption(
                          value: 'require_owner_approval',
                          title: 'Wajib Persetujuan Owner',
                          subtitle:
                              'Unit yang didaftarkan cabang masuk antrean persetujuan sebelum bisa disewakan.',
                        ),
                        const SizedBox(height: 10),
                        _buildUnitRegistrationPolicyOption(
                          value: 'owner_only',
                          title: 'Hanya Owner',
                          subtitle:
                              'Cabang tidak dapat membuat atau mendaftarkan unit baru.',
                        ),
                      ],
                    ),
                  ),
                ],

                const Divider(
                  height: 1,
                  thickness: 1,
                  color: Color(0xFFF1F5F9),
                ),

                // Section 4: Turnaround Buffer Between Bookings
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Jeda Antar-Booking (Menit)',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Waktu jeda minimum antara pengembalian dan jadwal sewa berikutnya untuk pembersihan, pengecekan, atau pengisian daya unit.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _turnaroundBufferOptions.map((mins) {
                          final isSelected = _turnaroundBufferMinutes == mins;
                          return ChoiceChip(
                            key: Key('turnaround_buffer_chip_$mins'),
                            label: Text('$mins menit'),
                            selected: isSelected,
                            showCheckmark: false,
                            selectedColor: AirySettingsColors.obsidian,
                            backgroundColor: AirySettingsColors.surfaceSubtle,
                            side: BorderSide(
                              color: isSelected
                                  ? AirySettingsColors.obsidian
                                  : AirySettingsColors.border,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: isSelected
                                  ? Colors.white
                                  : AirySettingsColors.obsidian,
                            ),
                            onSelected: widget.isOwnerOrAdmin
                                ? (_) => setState(
                                      () => _turnaroundBufferMinutes = mins,
                                    )
                                : null,
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.isOwnerOrAdmin)
          airyStickyFooter(
            child: airyPrimaryCta(
              label: 'Simpan Kebijakan Rental',
              loadingLabel: 'Menyimpan Kebijakan...',
              isLoading: _isSaving,
              icon: Icons.check_circle_outline_rounded,
              onPressed: _isSaving ? null : _saveRules,
            ),
          ),
      ],
    );
  }

  Widget _buildUnitRegistrationPolicyOption({
    required String value,
    required String title,
    required String subtitle,
  }) {
    final isSelected = _branchUnitRegistrationPolicy == value;
    final canEdit = widget.isOwner;

    return InkWell(
      key: Key('unit_reg_policy_option_$value'),
      borderRadius: BorderRadius.circular(12),
      onTap: canEdit
          ? () => setState(() => _branchUnitRegistrationPolicy = value)
          : null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF0F172A)
                : const Color(0xFFE2E8F0),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 18,
              height: 18,
              margin: const EdgeInsets.only(top: 2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? const Color(0xFF0F172A) : Colors.white,
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFCBD5E1),
                  width: 1.5,
                ),
              ),
              child: isSelected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 12,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: canEdit
                          ? const Color(0xFF0F172A)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
