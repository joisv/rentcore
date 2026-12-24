import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/skeleton_loading.dart';
import '../../../../shared/widgets/airy_settings_widgets.dart';
import '../../../auth/providers/business_provider.dart';
import '../../providers/organization_provider.dart';

/// Shared retryable error state for organization management tabs.
class OrganizationTabErrorView extends ConsumerWidget {
  final String error;

  const OrganizationTabErrorView({super.key, required this.error});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: AppColors.danger,
            ),
            const SizedBox(height: 12),
            Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => ref.read(organizationProvider.notifier).refresh(),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tab 1 of ManageOrganizationScreen: branch listing & edit trigger.
class OrganizationBranchesTab extends ConsumerWidget {
  final OrganizationState orgState;
  final void Function(BuildContext context, Map<String, dynamic> branch)
  onEditBranch;

  const OrganizationBranchesTab({
    super.key,
    required this.orgState,
    required this.onEditBranch,
  });

  static String _formatBranchTitle(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final isAllUpper =
        trimmed == trimmed.toUpperCase() && trimmed != trimmed.toLowerCase();
    return trimmed
        .split(RegExp(r'\s+'))
        .map((word) {
          if (word.isEmpty) return word;
          if (isAllUpper) {
            return word[0].toUpperCase() + word.substring(1).toLowerCase();
          }
          return word[0].toUpperCase() + word.substring(1);
        })
        .join(' ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (orgState.isLoading && orgState.branches.isEmpty) {
      return const PhysicalUnitsTabSkeleton(count: 5);
    }

    if (orgState.error != null && orgState.branches.isEmpty) {
      return OrganizationTabErrorView(error: orgState.error!);
    }

    if (orgState.branches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AirySettingsColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AirySettingsColors.border),
                ),
                child: const Icon(
                  Icons.store_mall_directory_outlined,
                  size: 28,
                  color: AirySettingsColors.inkSecondary,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Belum Ada Cabang Terdaftar',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AirySettingsColors.obsidian,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Tambahkan cabang atau outlet fisik untuk mulai mendistribusikan inventaris gadget.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AirySettingsColors.inkSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: AirySettingsColors.obsidian,
      onRefresh: () => ref.read(organizationProvider.notifier).refresh(),
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: orgState.branches.length,
        separatorBuilder: (_, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: airyHairlineDivider(),
        ),
        itemBuilder: (context, index) {
          final branch = orgState.branches[index] as Map<String, dynamic>;
          final isCentral = branch['is_central'] == true;
          final code = (branch['code'] ?? '').toString();
          final displayName = _formatBranchTitle(
            (branch['name'] ?? '').toString(),
          );
          final city = branch['city'];
          final address = branch['address'];
          final phone = branch['phone'];

          final hasCity = city != null && city.toString().trim().isNotEmpty;
          final hasAddress =
              address != null && address.toString().trim().isNotEmpty;
          final hasPhone = phone != null && phone.toString().trim().isNotEmpty;

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AirySettingsColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AirySettingsColors.border),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.storefront_outlined,
                    color: AirySettingsColors.obsidian,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                                color: AirySettingsColors.obsidian,
                              ),
                            ),
                          ),
                          if (code.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AirySettingsColors.pillSurface,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                code,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AirySettingsColors.obsidian,
                                ),
                              ),
                            ),
                          ],
                          if (isCentral) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AirySettingsColors.pillSurface,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'Pusat',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AirySettingsColors.obsidian,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (hasCity || hasAddress || hasPhone) ...[
                        const SizedBox(height: 5),
                        if (hasCity)
                          Text(
                            city.toString(),
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AirySettingsColors.inkSecondary,
                            ),
                          ),
                        if (hasAddress) ...[
                          if (hasCity) const SizedBox(height: 2),
                          Text(
                            address.toString(),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AirySettingsColors.inkSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                        if (hasPhone) ...[
                          const SizedBox(height: 2),
                          Text(
                            phone.toString(),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AirySettingsColors.inkSecondary,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                if (orgState.isOwnerOrAdmin) ...[
                  const SizedBox(width: 10),
                  InkWell(
                    key: Key('edit_branch_${branch['id']}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onEditBranch(context, branch),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AirySettingsColors.canvas,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AirySettingsColors.border),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: AirySettingsColors.obsidian,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Modal bottom sheet for creating or editing a branch / outlet.
class AddBranchBottomSheet extends ConsumerStatefulWidget {
  final int businessId;
  final Map<String, dynamic>? branchToEdit;

  const AddBranchBottomSheet({
    super.key,
    required this.businessId,
    this.branchToEdit,
  });

  @override
  ConsumerState<AddBranchBottomSheet> createState() =>
      _AddBranchBottomSheetState();
}

class _AddBranchBottomSheetState extends ConsumerState<AddBranchBottomSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();
  final _cityController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  String? _errorMessage;
  bool _enableShiftEnforcement = true;

  bool get _isEditing => widget.branchToEdit != null;

  bool _shouldShowShiftPolicyToggle(
    BusinessState bizState,
    OrganizationState orgState,
  ) {
    if (_isEditing) return false;
    if (!bizState.isCurrentUserOwner) return false;
    if (bizState.shiftEnforcementEnabled) return false;
    final orgActiveCount = orgState.branches
        .where((b) => b is Map && b['is_active'] != false)
        .length;
    final currentCount = orgActiveCount > bizState.activeBranchCount
        ? orgActiveCount
        : bizState.activeBranchCount;
    return currentCount + 1 >= 2;
  }

  @override
  void initState() {
    super.initState();
    final b = widget.branchToEdit;
    if (b != null) {
      _nameController.text = b['name']?.toString() ?? '';
      _codeController.text = b['code']?.toString() ?? '';
      _cityController.text = b['city']?.toString() ?? '';
      _addressController.text = b['address']?.toString() ?? '';
      _phoneController.text = b['phone']?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _cityController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _errorMessage = null);

    final notifier = ref.read(organizationProvider.notifier);
    final name = _nameController.text.trim();
    final code = _codeController.text.trim().toUpperCase();
    final city = _cityController.text.trim();
    final address = _addressController.text.trim();
    final phone = _phoneController.text.trim();

    final bool success;
    if (_isEditing) {
      final branchId = parseEntityIntId(widget.branchToEdit?['id']) ?? 0;
      success = await notifier.updateBranch(
        businessId: widget.businessId,
        branchId: branchId,
        name: name,
        code: code,
        city: city.isNotEmpty ? city : null,
        address: address.isNotEmpty ? address : null,
        phone: phone.isNotEmpty ? phone : null,
      );
    } else {
      final showShiftToggle = _shouldShowShiftPolicyToggle(
        ref.read(businessProvider),
        ref.read(organizationProvider),
      );
      success = await notifier.createBranch(
        businessId: widget.businessId,
        name: name,
        code: code,
        city: city.isNotEmpty ? city : null,
        address: address.isNotEmpty ? address : null,
        phone: phone.isNotEmpty ? phone : null,
        shiftEnforcementEnabled: showShiftToggle
            ? _enableShiftEnforcement
            : null,
      );
    }

    if (mounted) {
      if (success) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEditing
                  ? 'Data cabang berhasil diperbarui!'
                  : 'Cabang baru berhasil ditambahkan!',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      } else {
        final err =
            ref.read(organizationProvider).error ??
            (_isEditing
                ? 'Gagal memperbarui cabang.'
                : 'Gagal menambahkan cabang.');
        setState(() => _errorMessage = err);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final orgState = ref.watch(organizationProvider);
    final bizState = ref.watch(businessProvider);
    final isSubmitting = orgState.isSubmitting;
    final showShiftToggle = _shouldShowShiftPolicyToggle(bizState, orgState);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 28,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _isEditing
                    ? 'Edit Informasi Cabang'
                    : 'Tambah Cabang / Outlet Baru',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.danger,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Nama Cabang *',
                  hintText: 'Contoh: Cabang Canggu',
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Nama cabang wajib diisi';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _codeController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Kode Cabang (Singkatan 2-10 Karakter) *',
                  hintText: 'Contoh: CGU',
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Kode cabang wajib diisi';
                  }
                  if (val.trim().length < 2 || val.trim().length > 10) {
                    return 'Kode harus terdiri dari 2 hingga 10 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _cityController,
                decoration: const InputDecoration(
                  labelText: 'Kota / Wilayah',
                  hintText: 'Contoh: Badung, Bali',
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _addressController,
                decoration: const InputDecoration(
                  labelText: 'Alamat Lengkap',
                  hintText: 'Contoh: Jl. Pantai Batu Bolong No. 12',
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'No. Telepon / WhatsApp Cabang',
                  hintText: 'Contoh: 081234567890',
                ),
              ),
              if (showShiftToggle) ...[
                const SizedBox(height: 16),
                Material(
                  key: const Key('add_branch_shift_enforcement_card'),
                  color: AppColors.canvas,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: AppColors.hairlineBorder),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: CheckboxListTile(
                    key: const Key('add_branch_shift_enforcement_toggle'),
                    value: _enableShiftEnforcement,
                    activeColor: AppColors.accent,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    title: const Text(
                      'Aktifkan Wajib Buka Shift untuk kontrol kas antar cabang',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    subtitle: const Padding(
                      padding: EdgeInsets.only(top: 3),
                      child: Text(
                        'Kasir tetap bisa buka shift 1-ketuk dari layar transaksi.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.inkMuted,
                          height: 1.35,
                        ),
                      ),
                    ),
                    onChanged: isSubmitting
                        ? null
                        : (val) => setState(
                            () => _enableShiftEnforcement = val ?? true,
                          ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.obsidian,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: isSubmitting ? null : _submit,
                child: isSubmitting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        _isEditing ? 'Simpan Perubahan' : 'Simpan Cabang Baru',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
