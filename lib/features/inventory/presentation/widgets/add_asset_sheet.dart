import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../shared/widgets/branch_target_dropdown.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../home/providers/dashboard_provider.dart';
import '../../providers/asset_provider.dart';
import 'inventory_sheet_helpers.dart';
import 'model_picker_bottom_sheet.dart';

class AddAssetSheet extends ConsumerStatefulWidget {
  final int? initialModelId;
  final VoidCallback onSuccess;

  const AddAssetSheet({super.key, this.initialModelId, required this.onSuccess});

  @override
  ConsumerState<AddAssetSheet> createState() => _AddAssetSheetState();
}

class _AddAssetSheetState extends ConsumerState<AddAssetSheet> {
  final _formKey = GlobalKey<FormState>();
  int? _selectedBranchId;
  int? _selectedModelId;
  final _assetCodeController = TextEditingController();
  final _serialNumberController = TextEditingController();
  final _imei1Controller = TextEditingController();
  final _batteryHealthController = TextEditingController();
  final _notesController = TextEditingController();
  String _grade = 'A';
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _selectedModelId = widget.initialModelId;
    _assetCodeController.text =
        'AST-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
  }

  @override
  void dispose() {
    _assetCodeController.dispose();
    _serialNumberController.dispose();
    _imei1Controller.dispose();
    _batteryHealthController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final modelsAsync = ref.watch(allCatalogModelsProvider);
    final bizState = ref.watch(businessProvider);
    final branches = bizState.activeBranches;
    final needsBranchPicker = bizState.isConsolidated && branches.isNotEmpty;
    final models = modelsAsync.asData?.value ?? [];
    final selectedModel = models
        .where((m) => m['id'] == _selectedModelId)
        .firstOrNull;
    final bool hasSerial =
        selectedModel == null || selectedModel['has_serial_number'] != false;
    final bizCategories = bizState.activeBusinessCategories;
    final isImeiApplicable =
        checkImeiRelevant(selectedModel, bizCategories) ||
        _imei1Controller.text.trim().isNotEmpty;
    final isBatteryApplicable =
        checkBatteryRelevant(selectedModel, bizCategories) ||
        _batteryHealthController.text.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
        left: 20,
        right: 20,
        top: 10,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              buildAiryModalHeader(
                context,
                title: 'Registrasi Unit Baru',
              ),
              const SizedBox(height: 16),
              if (_errorMessage != null) ...[
                Container(
                  key: const Key('add_asset_error_banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: AppColors.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (needsBranchPicker) ...[
                BranchTargetDropdown(
                  dropdownKey: const Key('add_asset_branch_dropdown'),
                  label: 'Cabang Tujuan *',
                  hintText: 'Pilih Cabang Tujuan...',
                  branches: branches,
                  selectedBranchId: _selectedBranchId,
                  onChanged: (val) => setState(() {
                    _selectedBranchId = val;
                    _errorMessage = null;
                  }),
                  validator: (val) => val == null
                      ? 'Pilih cabang tujuan terlebih dahulu.'
                      : null,
                ),
                const SizedBox(height: 14),
              ],
              // Searchable Model Selector
              const Text(
                'Jenis / Model Barang',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              modelsAsync.when(
                data: (models) {
                  return FormField<int>(
                    key: ValueKey(_selectedModelId),
                    initialValue: _selectedModelId,
                    validator: (val) =>
                        val == null ? 'Pilih tipe model terlebih dahulu' : null,
                    builder: (field) {
                      final hasSelection = selectedModel != null;
                      final modelTitle =
                          selectedModel?['name']?.toString() ?? '-';
                      final modelBrand =
                          selectedModel?['brand']?.toString().trim() ?? '';
                      final rawCat = selectedModel?['category'];
                      final modelCategory = rawCat is Map
                          ? (rawCat['name']?.toString().trim() ?? '')
                          : '';
                      final modelRate = hasSelection
                          ? extractModelPrimaryRate(selectedModel)
                          : null;
                      final modelImage = extractModelImageUrl(selectedModel);

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            key: const Key('register_unit_model_selector'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () async {
                              final pickedId =
                                  await showModalBottomSheet<int>(
                                context: context,
                                isScrollControlled: true,
                                useSafeArea: true,
                                backgroundColor: Colors.white,
                                shape: const RoundedRectangleBorder(
                                  borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(20),
                                  ),
                                ),
                                builder: (ctx) => ModelPickerBottomSheet(
                                  models: models,
                                  selectedModelId: _selectedModelId,
                                  canCreateModel: bizState.canRegisterUnits,
                                  onModelCreated: () {
                                    ref.invalidate(allCatalogModelsProvider);
                                    widget.onSuccess();
                                  },
                                ),
                              );
                              if (pickedId != null && mounted) {
                                setState(() => _selectedModelId = pickedId);
                                field.didChange(pickedId);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: field.hasError
                                      ? AppColors.danger
                                      : const Color(0xFFE2E8F0),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  if (hasSelection) ...[
                                    buildModelThumbnailWidget(
                                      modelTitle,
                                      modelImage,
                                      size: 40,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            modelTitle,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 14,
                                              color: Color(0xFF0F172A),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            [
                                              if (modelBrand.isNotEmpty)
                                                modelBrand,
                                              if (modelCategory.isNotEmpty)
                                                modelCategory,
                                              ?modelRate,
                                            ].join(' • '),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF64748B),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ] else
                                    const Expanded(
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 3,
                                        ),
                                        child: Text(
                                          'Pilih atau cari jenis / model barang...',
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),
                                      ),
                                    ),
                                  const SizedBox(width: 8),
                                  const Icon(
                                    Icons.search_rounded,
                                    size: 18,
                                    color: Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 20,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (field.hasError) ...[
                            const SizedBox(height: 6),
                            Padding(
                              padding: const EdgeInsets.only(left: 12),
                              child: Text(
                                field.errorText!,
                                style: const TextStyle(
                                  color: AppColors.danger,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  );
                },
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text(
                  'Gagal memuat model: $e',
                  style: const TextStyle(color: AppColors.danger),
                ),
              ),
              if (selectedModel != null) ...[
                const SizedBox(height: 10),
                buildInheritedLateFeeChip(
                  model: selectedModel,
                  business: bizState.activeBusiness,
                ),
              ],
              const SizedBox(height: 14),
              // Asset Code
              const Text(
                'Kode Unit / Barcode',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _assetCodeController,
                decoration: airyAssetInputDecoration(),
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Kode unit wajib diisi'
                    : null,
              ),
              const SizedBox(height: 14),
              // Serial Number (Adaptive)
              const Text(
                'Nomor Seri / Identitas Unit (Opsional)',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _serialNumberController,
                decoration: airyAssetInputDecoration(
                  hintText: 'Contoh: No. Seri, Plat Nomor, atau Kode Stiker',
                ),
                validator: hasSerial
                    ? (val) => (val == null || val.trim().isEmpty)
                          ? 'Serial number wajib diisi'
                          : null
                    : null,
              ),
              // IMEI 1 (Adaptive)
              if (isImeiApplicable) ...[
                const SizedBox(height: 14),
                const Text(
                  'IMEI 1 (Opsional untuk Smartphone)',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _imei1Controller,
                  decoration: airyAssetInputDecoration(hintText: '15 digit IMEI'),
                ),
              ],
              const SizedBox(height: 14),
              // Grade & Battery (Adaptive)
              if (isBatteryApplicable) ...[
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Kondisi Fisik',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<String>(
                            initialValue: _grade,
                            isExpanded: true,
                            decoration: airyAssetInputDecoration(),
                            items: ['A', 'B', 'C']
                                .map(
                                  (g) => DropdownMenuItem(
                                    value: g,
                                    child: Text(
                                      'Grade $g',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (val) =>
                                setState(() => _grade = val ?? 'A'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Battery Health (%)',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _batteryHealthController,
                            keyboardType: TextInputType.number,
                            decoration: airyAssetInputDecoration(hintText: 'Misal: 100'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ] else ...[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Kondisi Fisik',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: _grade,
                      decoration: airyAssetInputDecoration(),
                      items: ['A', 'B', 'C']
                          .map(
                            (g) => DropdownMenuItem(
                              value: g,
                              child: Text('Grade $g'),
                            ),
                          )
                          .toList(),
                      onChanged: (val) => setState(() => _grade = val ?? 'A'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              // Notes
              const Text(
                'Catatan Tambahan',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _notesController,
                maxLines: 2,
                decoration: airyAssetInputDecoration(
                  hintText: 'Kondisi fisik, kelengkapan, nomor segel...',
                ),
              ),
              const SizedBox(height: 20),
              // Submit Button
              SizedBox(
                width: double.infinity,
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
                  onPressed: _isLoading
                      ? null
                      : () async {
                          if (!_formKey.currentState!.validate()) return;
                          setState(() {
                            _isLoading = true;
                            _errorMessage = null;
                          });
                          final messenger = ScaffoldMessenger.of(context);
                          final nav = Navigator.of(context);

                          final container = ProviderScope.containerOf(
                            context,
                            listen: false,
                          );
                          try {
                            final repo = container.read(assetRepositoryProvider);
                            final sn = _serialNumberController.text.trim();
                            final imei = _imei1Controller.text.trim();
                            final bh = _batteryHealthController.text.trim();

                            final effectiveBranchId = needsBranchPicker
                                ? _selectedBranchId
                                : bizState.activeBranchId;

                            if (bizState.isConsolidated &&
                                effectiveBranchId == null) {
                              setState(() {
                                _isLoading = false;
                                _errorMessage =
                                    'Pilih cabang tujuan terlebih dahulu.';
                              });
                              return;
                            }

                            final payload = <String, dynamic>{
                              'model_id': _selectedModelId,
                              'asset_code': _assetCodeController.text.trim(),
                              if (sn.isNotEmpty) 'serial_number': sn,
                              if (imei.isNotEmpty) 'imei_1': imei,
                              'status': 'ready',
                              'condition_grade': _grade,
                              if (bh.isNotEmpty)
                                'battery_health': int.tryParse(bh),
                              if (_notesController.text.trim().isNotEmpty)
                                'notes': _notesController.text.trim(),
                              if (effectiveBranchId != null) ...{
                                'branch_id': effectiveBranchId,
                                'affiliate_id': effectiveBranchId,
                              },
                            };

                            final created = await repo.createAsset(payload);
                            final isPending = created['status']
                                    ?.toString()
                                    .toLowerCase() ==
                                'pending_approval';
                            container.invalidate(dashboardKpiProvider);
                            if (mounted) {
                              nav.pop();
                              widget.onSuccess();
                            }
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  isPending
                                      ? 'Unit berhasil diajukan dan menunggu persetujuan Owner.'
                                      : 'Unit inventaris berhasil didaftarkan!',
                                ),
                              ),
                            );
                          } catch (e) {
                            if (mounted) {
                              final msg = ApiClient.extractErrorMessage(
                                e,
                                fallback: 'Gagal mendaftar unit.',
                              );
                              setState(() {
                                _isLoading = false;
                                _errorMessage = msg;
                              });
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(msg),
                                  backgroundColor: AppColors.danger,
                                ),
                              );
                            }
                          }
                        },
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Simpan & Daftarkan Unit',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

// ==========================================
// KEYBOARD-SAFE SEARCHABLE MODEL PICKER SHEET
// ==========================================
