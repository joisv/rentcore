import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../trash/presentation/trash_screen.dart';
import '../../providers/asset_provider.dart';
import 'inventory_sheet_helpers.dart';

class EditAssetSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> asset;
  final VoidCallback onSuccess;

  const EditAssetSheet({super.key, required this.asset, required this.onSuccess});

  @override
  ConsumerState<EditAssetSheet> createState() => _EditAssetSheetState();
}

class _EditAssetSheetState extends ConsumerState<EditAssetSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _assetCodeController;
  late final TextEditingController _serialNumberController;
  late final TextEditingController _imei1Controller;
  late final TextEditingController _batteryHealthController;
  late final TextEditingController _notesController;
  late String _status;
  late String _grade;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _assetCodeController = TextEditingController(
      text: widget.asset['asset_code']?.toString() ?? '',
    );
    _serialNumberController = TextEditingController(
      text: widget.asset['serial_number']?.toString() ?? '',
    );
    _imei1Controller = TextEditingController(
      text: widget.asset['imei_1']?.toString() ?? '',
    );
    _batteryHealthController = TextEditingController(
      text: widget.asset['battery_health']?.toString() ?? '',
    );
    _notesController = TextEditingController(
      text: widget.asset['notes']?.toString() ?? '',
    );
    _status = widget.asset['status']?.toString() ?? 'ready';
    _grade = widget.asset['condition_grade']?.toString() ?? 'A';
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
    final rawModel = widget.asset['model'];
    final model = rawModel is Map ? Map<String, dynamic>.from(rawModel) : null;
    final modelName = model?['name']?.toString() ?? 'Item Rental';
    final originalStatus = widget.asset['status']?.toString() ?? 'ready';
    final isLocked =
        originalStatus != 'ready' && originalStatus != 'maintenance';
    final bool hasSerial = model == null || model['has_serial_number'] != false;
    final bizState = ref.watch(businessProvider);
    final bizCategories = bizState.activeBusinessCategories;
    final isImeiApplicable =
        checkImeiRelevant(model, bizCategories) ||
        _imei1Controller.text.trim().isNotEmpty;
    final isBatteryApplicable =
        checkBatteryRelevant(model, bizCategories) ||
        _batteryHealthController.text.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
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
                title: 'Edit Unit Inventaris',
                subtitle: modelName,
              ),
              const SizedBox(height: 12),
              buildInheritedLateFeeChip(
                model: model,
                business: bizState.activeBusiness,
              ),
              const SizedBox(height: 14),
              // Status Dropdown
              const Text(
                'Status Operasional Unit',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _status,
                isExpanded: true,
                decoration: airyAssetInputDecoration(),
                items: isLocked
                    ? [
                        DropdownMenuItem(
                          value: _status,
                          child: Text(
                            _status == 'rented'
                                ? 'Sedang Sewa (Rented)'
                                : _status == 'in_transit'
                                    ? 'Dalam Mutasi / Transfer'
                                    : '$_status (Terkunci)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ]
                    : const [
                        DropdownMenuItem(
                          value: 'ready',
                          child: Text(
                            'Siap Sewa (Ready)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'maintenance',
                          child: Text(
                            'Dalam Perawatan (Maintenance)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                onChanged: isLocked
                    ? null
                    : (val) => setState(() => _status = val ?? 'ready'),
              ),
              if (_status == 'rented') ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.lock_rounded,
                        size: 20,
                        color: AppColors.warning,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sedang Disewa (Terkunci)',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Unit sedang aktif disewa pelanggan. Status operasional tidak dapat diubah manual.',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (_status == 'in_transit') ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.info.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.info.withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.local_shipping_outlined,
                        size: 20,
                        color: AppColors.info,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Dalam Mutasi (Terkunci)',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Unit sedang dalam perjalanan mutasi antar cabang. Status operasional tidak dapat diubah manual.',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              // Kode Unit
              const Text(
                'Kode Unit',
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
                  'IMEI 1',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _imei1Controller,
                  decoration: airyAssetInputDecoration(),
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
                'Catatan Perangkat',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _notesController,
                maxLines: 2,
                decoration: airyAssetInputDecoration(),
              ),
              const SizedBox(height: 20),
              // Save Button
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
                          setState(() => _isLoading = true);
                          final messenger = ScaffoldMessenger.of(context);
                          final nav = Navigator.of(context);

                          try {
                            final repo = ref.read(assetRepositoryProvider);
                            final assetId = widget.asset['id'] as int;
                            final sn = _serialNumberController.text.trim();
                            final imei = _imei1Controller.text.trim();
                            final bh = _batteryHealthController.text.trim();

                            final payload = <String, dynamic>{
                              'asset_code': _assetCodeController.text.trim(),
                              'serial_number': sn.isNotEmpty ? sn : null,
                              'imei_1': imei.isNotEmpty ? imei : null,
                              if (!isLocked) 'status': _status,
                              'condition_grade': _grade,
                              'battery_health': bh.isNotEmpty
                                  ? int.tryParse(bh)
                                  : null,
                              'notes': _notesController.text.trim(),
                            };

                            final rawAff =
                                widget.asset['affiliate'] ??
                                widget.asset['branch'];
                            await repo.updateAsset(
                              assetId,
                              payload,
                              branchId: parseEntityIntId(
                                widget.asset['affiliate_id'] ??
                                    widget.asset['branch_id'] ??
                                    (rawAff is Map ? rawAff['id'] : null),
                              ),
                            );
                            widget.onSuccess();
                            if (!mounted) return;
                            nav.pop();
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Perubahan data unit berhasil disimpan!',
                                ),
                              ),
                            );
                          } catch (e) {
                            if (mounted) {
                              setState(() => _isLoading = false);
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Gagal menyimpan: ${ApiClient.extractErrorMessage(e)}',
                                  ),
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
                          'Simpan Perubahan',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.warning,
                    side: const BorderSide(color: AppColors.warning),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text(
                    'Pindahkan ke Sampah',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  onPressed: _isLoading ? null : () => _confirmDelete(context),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context) {
    final assetCode = widget.asset['asset_code']?.toString() ?? '-';
    final assetId = widget.asset['id'] as int;

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.delete_outline_rounded,
              color: AppColors.warning,
              size: 24,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Pindahkan Unit ke Sampah?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'Pindahkan unit "$assetCode" ke Sampah?\n\n'
          'Item dapat dipulihkan kapan saja dari menu Sampah. Riwayat transaksi & laporan tetap aman.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text(
              'Batal',
              style: TextStyle(color: AppColors.inkMuted),
            ),
          ),
          ElevatedButton(
            key: const Key('confirm_delete_unit_sheet_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.warning,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              if (!mounted) return;
              setState(() => _isLoading = true);
              final messenger = ScaffoldMessenger.of(context);
              final nav = Navigator.of(context);
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );
              final rawAff =
                  widget.asset['affiliate'] ?? widget.asset['branch'];
              final unitBranchId = parseEntityIntId(
                widget.asset['affiliate_id'] ??
                    widget.asset['branch_id'] ??
                    (rawAff is Map ? rawAff['id'] : null),
              );

              try {
                final repo = container.read(assetRepositoryProvider);
                final res = await repo.deleteAsset(
                  assetId,
                  branchId: unitBranchId,
                );
                widget.onSuccess();
                if (!mounted) return;
                nav.pop();
                final msg =
                    res['message']?.toString() ??
                    'Unit inventaris dipindahkan ke Sampah.';
                showTrashedUndoSnackBar(
                  messenger: messenger,
                  container: container,
                  message: msg,
                  type: 'assets',
                  id: assetId,
                  branchId: unitBranchId,
                  onRestored: widget.onSuccess,
                );
              } catch (e) {
                if (mounted) {
                  setState(() => _isLoading = false);
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        'Gagal memindahkan unit: ${ApiClient.extractErrorMessage(e)}',
                      ),
                      backgroundColor: AppColors.danger,
                    ),
                  );
                }
              }
            },
            child: const Text('Pindahkan ke Sampah'),
          ),
        ],
      ),
    );
  }
}
