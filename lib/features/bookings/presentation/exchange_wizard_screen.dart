import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/services/thermal_printer_service.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/idempotency_helper.dart';
import '../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../auth/providers/business_provider.dart';
import '../../cashier/utils/shift_recovery_helper.dart';
import '../../payments/models/payment_context.dart';
import '../../payments/presentation/payment_page.dart';
import '../../printer/providers/printer_provider.dart';
import '../providers/booking_provider.dart';
import '../utils/duration_adjustment_calculator.dart';
import 'rental_queue_actions.dart';

class ExchangeWizardScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic> booking;

  const ExchangeWizardScreen({super.key, required this.booking});

  @override
  ConsumerState<ExchangeWizardScreen> createState() => _ExchangeWizardScreenState();
}

class _ExchangeWizardScreenState extends ConsumerState<ExchangeWizardScreen> {
  static const Color _kCanvasColor = Color(0xFFFFFFFF);
  static const Color _kSurfaceColor = Color(0xFFF8FAFC);
  static const Color _kBorderColor = Color(0xFFE2E8F0);
  static const Color _kPrimaryInk = Color(0xFF0F172A);
  static const Color _kSecondaryInk = Color(0xFF64748B);
  static const Color _kDisabledColor = Color(0xFFCBD5E1);
  static const Color _kDangerColor = Color(0xFFDC2626);

  int _currentStep = 0; // 0: Diagnosa, 1: Pilih Unit, 2: Biaya & PIN, 3: Selesai

  // Step 1: Diagnostic State
  String _reportedCategory = 'function_performance';
  final TextEditingController _complaintController = TextEditingController();
  final TextEditingController _diagnosisController = TextEditingController();
  String _oldConditionGrade = 'B';
  bool _icloudSignedOut = false;
  final String _oldDisposition = 'maintenance';

  // Step 2: Selected Replacement Device
  Map<String, dynamic>? _selectedCandidate;
  String _candidateFilter = 'all';

  // Step 3: Financial & Authorization State
  bool _feeWaived = false;
  final TextEditingController _waiverReasonController = TextEditingController();
  final TextEditingController _managerPinController = TextEditingController();

  // Execution State
  bool _isLoadingCandidates = true;
  String? _candidateLoadError;
  List<Map<String, dynamic>> _candidates = [];
  Map<String, dynamic>? _currentAssetInfo;
  bool _isSubmitting = false;
  Map<String, dynamic>? _exchangeResult;
  PaymentResult? _lastPaymentResult;
  String? _exchangeIdempotencyKey;
  String? _exchangeAttemptSignature;

  final Map<String, String> _categoryLabels = {
    'function_performance': 'Fungsi / Performa',
    'physical_body': 'Fisik / Bodi',
    'accessories_completeness': 'Kelengkapan / Aksesoris',
    'power_battery': 'Daya / Baterai',
    'wrong_type_size': 'Salah Tipe / Ukuran',
    'other': 'Lainnya',
  };

  bool _modelRequiresFrpCheck(Map? model) {
    if (model == null) return false;
    if (model['requires_frp_check'] == true ||
        model['has_icloud_check'] == true ||
        model['hasIcloudCheck'] == true) {
      return true;
    }
    final brand = (model['brand']?.toString() ?? '').toLowerCase();
    final name = (model['name']?.toString() ?? '').toLowerCase();
    if (brand == 'apple' ||
        brand == 'samsung' ||
        brand == 'google' ||
        brand == 'xiaomi' ||
        brand == 'oppo' ||
        brand == 'vivo') {
      return true;
    }
    if (name.contains('iphone') ||
        name.contains('ipad') ||
        name.contains('galaxy') ||
        name.contains('pixel')) {
      return true;
    }
    return false;
  }

  bool get _requiresFrpCheck {
    final items = (widget.booking['items'] as List?) ?? [];
    for (final it in items) {
      if (it is Map) {
        final model = it['asset']?['model'] as Map?;
        if (_modelRequiresFrpCheck(model)) return true;
      }
    }
    final activeAssetModel =
        (widget.booking['active_asset'] as Map?)?['model'] as Map?;
    if (_modelRequiresFrpCheck(activeAssetModel)) return true;
    return false;
  }

  Map<String, dynamic>? _resolveActiveItem() {
    final items = (widget.booking['items'] as List?) ?? [];
    for (final it in items) {
      if (it is Map && (it['status'] == 'active' || it['status'] == null)) {
        return it.cast<String, dynamic>();
      }
    }
    if (items.isNotEmpty && items.first is Map) {
      return (items.first as Map).cast<String, dynamic>();
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadAvailableReplacements();
  }

  @override
  void dispose() {
    _complaintController.dispose();
    _diagnosisController.dispose();
    _waiverReasonController.dispose();
    _managerPinController.dispose();
    super.dispose();
  }

  Future<void> _loadAvailableReplacements() async {
    setState(() {
      _isLoadingCandidates = true;
      _candidateLoadError = null;
    });

    try {
      final repo = ref.read(bookingRepositoryProvider);
      final bookingId = widget.booking['id'] ?? widget.booking['booking_id'];

      final activeItem = _resolveActiveItem();
      final activeAssetId = widget.booking['active_asset']?['id'] ??
          activeItem?['asset_id'] ??
          activeItem?['asset']?['id'];

      final data = await repo.fetchAvailableReplacements(
        bookingId,
        assetId: activeAssetId,
        branchId: _bookingBranchId,
      );

      if (mounted) {
        setState(() {
          _candidates = ((data['candidates'] as List?) ?? []).cast<Map<String, dynamic>>();
          _currentAssetInfo = data['current_asset'] as Map<String, dynamic>?;
          _isLoadingCandidates = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _candidateLoadError = ApiClient.extractErrorMessage(e);
          _isLoadingCandidates = false;
        });
      }
    }
  }

  double get _calculatedDifferential {
    if (_selectedCandidate == null) return 0.0;
    final diff = (_selectedCandidate!['price_differential'] as num?)?.toDouble() ?? 0.0;
    return diff > 0 ? diff : 0.0;
  }

  double get _payableDifferential {
    if (_feeWaived) return 0.0;
    return _calculatedDifferential;
  }

  int? get _bookingBranchId {
    final b = widget.booking;
    final raw = b['affiliate_id'] ??
        b['branch_id'] ??
        (b['affiliate'] as Map?)?['id'];
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  List<Map<String, dynamic>> get _filteredCandidates {
    return _candidates.where((c) {
      if (_candidateFilter == 'same_tier') return c['tier_category'] == 'same_tier';
      if (_candidateFilter == 'upgrade') return c['tier_category'] == 'upgrade';
      if (_candidateFilter == 'downgrade') return c['tier_category'] == 'downgrade';
      return true;
    }).toList();
  }

  bool get _isStep2NextDisabled {
    if (_isLoadingCandidates) return true;
    final availableReplacementUnits = _filteredCandidates;
    if (availableReplacementUnits.isEmpty || _selectedCandidate == null) {
      return true;
    }
    return !availableReplacementUnits.any(
      (c) => c['asset_id'] == _selectedCandidate?['asset_id'],
    );
  }

  String _resolveOldUnitName() {
    final activeItem = _resolveActiveItem();
    final activeAsset = (widget.booking['active_asset'] as Map?)?.cast<String, dynamic>() ??
        (activeItem?['asset'] as Map?)?.cast<String, dynamic>();
    final model = (activeAsset?['model'] as Map?)?.cast<String, dynamic>();
    return (_currentAssetInfo?['model_name'] ??
            (model != null ? model['name'] : 'Unit Sewa'))
        .toString();
  }

  String _resolveOldAssetCode() {
    final activeItem = _resolveActiveItem();
    final activeAsset = (widget.booking['active_asset'] as Map?)?.cast<String, dynamic>() ??
        (activeItem?['asset'] as Map?)?.cast<String, dynamic>();
    return (_currentAssetInfo?['asset_code'] ??
            (activeAsset != null
                ? (activeAsset['asset_code'] ?? activeAsset['code'])
                : '-'))
        .toString();
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;
    final customer = (booking['customer'] as Map?) ?? {};
    final bookingCode = (booking['booking_code'] ?? 'Sewa').toString();

    return Scaffold(
      backgroundColor: _kCanvasColor,
      appBar: RentCoreAppBar(
        backgroundColor: _kCanvasColor,
        showBottomBorder: false,
        titleWidget: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Tukar Unit',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: _kPrimaryInk,
              ),
            ),
            Text(
              bookingCode,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: _kSecondaryInk,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: _kPrimaryInk),
            tooltip: 'Muat Ulang Stok',
            onPressed: _loadAvailableReplacements,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Stepper Header
            _buildStepperHeader(),

            // Content Area
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Info Card: Customer & Current Active Unit (Hidden on Step 4 to avoid duplicating old unit)
                    if (_currentStep < 3) ...[
                      _buildCurrentUnitHeader(customer),
                      const SizedBox(height: 16),
                    ],

                    // Active Step Content
                    if (_currentStep == 0) _buildStep1Diagnostic(),
                    if (_currentStep == 1) _buildStep2SelectCandidate(),
                    if (_currentStep == 2) _buildStep3FinancialAndAuth(),
                    if (_currentStep == 3) _buildStep4HandoverAndReceipt(),
                  ],
                ),
              ),
            ),

            // Bottom Navigation Bar
            if (_currentStep < 3) _buildBottomNavigationBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildStepperHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        color: _kCanvasColor,
        border: Border(bottom: BorderSide(color: _kBorderColor, width: 1)),
      ),
      child: Row(
        children: [
          _buildStepPill(0, '1. Diagnosa'),
          const SizedBox(width: 6),
          _buildStepDivider(),
          const SizedBox(width: 6),
          _buildStepPill(1, '2. Unit Baru'),
          const SizedBox(width: 6),
          _buildStepDivider(),
          const SizedBox(width: 6),
          _buildStepPill(2, '3. Biaya'),
          const SizedBox(width: 6),
          _buildStepDivider(),
          const SizedBox(width: 6),
          _buildStepPill(3, '4. Struk'),
        ],
      ),
    );
  }

  Widget _buildStepPill(int stepIndex, String title) {
    final isActive = _currentStep == stepIndex;
    final isDone = _currentStep > stepIndex;

    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: isActive
              ? _kPrimaryInk
              : isDone
                  ? _kSurfaceColor
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text(
          title,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isActive || isDone ? FontWeight.w700 : FontWeight.w500,
            color: isActive
                ? Colors.white
                : isDone
                    ? _kPrimaryInk
                    : _kSecondaryInk,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  Widget _buildStepDivider() {
    return Container(
      width: 10,
      height: 1,
      color: _kBorderColor,
    );
  }

  Widget _buildCurrentUnitHeader(Map customer) {
    final endAt = widget.booking['end_at'] != null ? DateTime.tryParse(widget.booking['end_at']) : null;
    final unitName = _resolveOldUnitName();
    final assetCode = _resolveOldAssetCode();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _kSurfaceColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _kBorderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.dangerLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.report_problem_outlined, size: 20, color: _kDangerColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Unit Bermasalah',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _kDangerColor),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$unitName ($assetCode)',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _kPrimaryInk),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, thickness: 1, color: _kBorderColor),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${customer['name'] ?? 'Pelanggan'} • ${DateFormatter.formatRelative(endAt)}',
                  style: const TextStyle(fontSize: 12, color: _kSecondaryInk, fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // STEP 1: Diagnosa & Intake
  // ==========================================
  Widget _buildStep1Diagnostic() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Pilih Kendala',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _kPrimaryInk),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _categoryLabels.entries.map((e) {
            final isSelected = _reportedCategory == e.key;
            return ChoiceChip(
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              showCheckmark: false,
              checkmarkColor: Colors.white,
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isSelected) ...[
                    const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      e.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              selected: isSelected,
              onSelected: (_) => setState(() => _reportedCategory = e.key),
              selectedColor: _kPrimaryInk,
              backgroundColor: _kSurfaceColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: isSelected ? _kPrimaryInk : _kBorderColor, width: 1),
              ),
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : _kPrimaryInk,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 12,
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),

        // Customer Complaint Input
        const Text(
          'Keluhan Pelanggan',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _kPrimaryInk),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _complaintController,
          maxLines: 2,
          decoration: InputDecoration(
            hintText: 'Contoh: Jelaskan kendala barang atau alasan penukaran unit...',
            fillColor: _kSurfaceColor,
            filled: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _kBorderColor, width: 1),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _kBorderColor, width: 1),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Staff Diagnostic Notes
        const Text(
          'Catatan Fisik (Opsional)',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _kPrimaryInk),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _diagnosisController,
          maxLines: 2,
          decoration: InputDecoration(
            hintText: 'Hasil pemeriksaan fisik staf (opsional)...',
            fillColor: _kSurfaceColor,
            filled: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _kBorderColor, width: 1),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _kBorderColor, width: 1),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Old Unit Physical Grade & Disposition
        Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          decoration: BoxDecoration(
            color: _kSurfaceColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _kBorderColor, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Kondisi Fisik Saat Diterima',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _kPrimaryInk),
              ),
              const SizedBox(height: 10),
              Row(
                children: ['A', 'B', 'C'].map((grade) {
                  final isSel = _oldConditionGrade == grade;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        showCheckmark: false,
                        checkmarkColor: Colors.white,
                        label: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (isSel) ...[
                                const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                                const SizedBox(width: 4),
                              ],
                              Flexible(
                                child: Text(
                                  'Grade $grade',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isSel ? Colors.white : _kPrimaryInk,
                                    fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        selected: isSel,
                        onSelected: (_) => setState(() => _oldConditionGrade = grade),
                        selectedColor: _kPrimaryInk,
                        backgroundColor: _kCanvasColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: BorderSide(color: isSel ? _kPrimaryInk : _kBorderColor, width: 1),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.build_circle_outlined, size: 14, color: AppColors.warning),
                          SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Disposisi: Karantina / Servis',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.warning),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // CRITICAL SECURITY GUARD: iCloud / FRP Sign-Out Toggle
        if (_requiresFrpCheck)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _icloudSignedOut ? _kSurfaceColor : AppColors.dangerLight.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _icloudSignedOut ? _kBorderColor : _kDangerColor, width: 1),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _icloudSignedOut ? Icons.check_circle_rounded : Icons.lock_person_rounded,
                  color: _icloudSignedOut ? AppColors.success : _kDangerColor,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Pemeriksaan Akun iCloud / FRP (Wajib)',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _kPrimaryInk),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Pastikan pelanggan telah melakukan Sign Out / Hapus Akun Apple ID / Google FRP dari unit lama sebelum unit pengganti diserahkan.',
                        style: TextStyle(fontSize: 12, color: _kSecondaryInk),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: Colors.transparent,
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Akun sudah dikeluarkan (Sign Out)',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _kPrimaryInk),
                          ),
                          value: _icloudSignedOut,
                          onChanged: (val) => setState(() => _icloudSignedOut = val),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ==========================================
  // STEP 2: Pilih Unit Pengganti
  // ==========================================
  Widget _buildStep2SelectCandidate() {
    if (_isLoadingCandidates) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: Column(
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 14),
              Text('Memeriksa stok unit siap sewa di cabang...'),
            ],
          ),
        ),
      );
    }

    if (_candidateLoadError != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.dangerLight,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text('Gagal memuat unit pengganti: $_candidateLoadError'),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: _loadAvailableReplacements,
              child: const Text('Coba Lagi'),
            ),
          ],
        ),
      );
    }

    final filtered = _filteredCandidates;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Pilih Unit Pengganti',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _kPrimaryInk),
        ),
        const SizedBox(height: 12),

        // Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildCandidateFilterChip('Semua (${_candidates.length})', 'all'),
              const SizedBox(width: 8),
              _buildCandidateFilterChip(
                'Tipe Setara (Rp 0)',
                'same_tier',
              ),
              const SizedBox(width: 8),
              _buildCandidateFilterChip(
                'Upgrade (+Biaya)',
                'upgrade',
              ),
              const SizedBox(width: 8),
              _buildCandidateFilterChip(
                'Downgrade',
                'downgrade',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _kSurfaceColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _kBorderColor, width: 1),
            ),
            child: const Column(
              children: [
                Icon(Icons.inventory_2_outlined, size: 40, color: _kSecondaryInk),
                SizedBox(height: 10),
                Text(
                  'Tidak ada unit siap sewa untuk kategori filter ini.',
                  style: TextStyle(fontWeight: FontWeight.w600, color: _kPrimaryInk),
                ),
                SizedBox(height: 4),
                Text(
                  'Coba pilih filter lain atau lakukan mutasi stok antar-cabang.',
                  style: TextStyle(fontSize: 12, color: _kSecondaryInk),
                ),
              ],
            ),
          )
        else
          RadioGroup<int>(
            groupValue: _selectedCandidate?['asset_id'] as int?,
            onChanged: (selectedId) {
              if (selectedId == null) return;
              final picked = filtered
                  .where((item) => item['asset_id'] == selectedId)
                  .firstOrNull;
              if (picked != null) {
                _selectCandidate(picked);
              }
            },
            child: ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              itemBuilder: (context, index) {
                final c = filtered[index];
                final isSelected = _selectedCandidate?['asset_id'] == c['asset_id'];
                final model = c['model'] ?? {};
                final diff = (c['price_differential'] as num?)?.toDouble() ?? 0.0;
                final tierCat = c['tier_category'] ?? 'same_tier';

                return GestureDetector(
                  onTap: () => _selectCandidate(c),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isSelected ? _kSurfaceColor : _kCanvasColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected ? _kPrimaryInk : _kBorderColor,
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Radio<int>(
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          value: c['asset_id'] as int,
                          activeColor: _kPrimaryInk,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      model['name'] ?? 'Unit',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                        color: _kPrimaryInk,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _buildTierBadge(tierCat, diff),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      '${c['asset_code'] ?? '-'} • Grade ${c['condition_grade'] ?? 'A'}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: _kSecondaryInk,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    CurrencyFormatter.format(c['calculated_rate']),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: _kPrimaryInk,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildCandidateFilterChip(String label, String value) {
    final isSel = _candidateFilter == value;
    return ChoiceChip(
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      showCheckmark: false,
      checkmarkColor: Colors.white,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isSel) ...[
            const Icon(Icons.check_rounded, size: 14, color: Colors.white),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      selected: isSel,
      onSelected: (_) {
        setState(() {
          _candidateFilter = value;
          if (_selectedCandidate != null) {
            final stillVisible = _filteredCandidates.any(
              (c) => c['asset_id'] == _selectedCandidate?['asset_id'],
            );
            if (!stillVisible) {
              _clearWaiverState();
              _selectedCandidate = null;
            }
          }
        });
      },
      selectedColor: _kPrimaryInk,
      backgroundColor: _kSurfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: isSel ? _kPrimaryInk : _kBorderColor, width: 1),
      ),
      labelStyle: TextStyle(
        color: isSel ? Colors.white : _kPrimaryInk,
        fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
        fontSize: 12,
      ),
    );
  }

  Widget _buildTierBadge(String tierCat, double diff) {
    if (tierCat == 'same_tier' || diff == 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.successLight,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Text(
          'Setara (Rp 0)',
          style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w700, fontSize: 11),
        ),
      );
    }
    if (tierCat == 'upgrade') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.infoLight,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          'Upgrade (+${CurrencyFormatter.format(diff)})',
          style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.w700, fontSize: 11),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'Downgrade (${CurrencyFormatter.format(diff)})',
        style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700, fontSize: 11),
      ),
    );
  }

  // ==========================================
  // STEP 3: Rincian Biaya & Otorisasi
  // ==========================================
  Widget _buildStep3FinancialAndAuth() {
    final currentItemRate = (_currentAssetInfo?['unit_price'] as num?)?.toDouble() ?? 0.0;
    final replacementRate = (_selectedCandidate?['calculated_rate'] as num?)?.toDouble() ?? 0.0;
    final diff = _calculatedDifferential;
    final payable = _payableDifferential;
    final carriedUnpaidBalance = calculateBookingRemainingBalance(widget.booking);

    final oldUnitName = _resolveOldUnitName();
    final oldAssetCode = _resolveOldAssetCode();
    final newModel = (_selectedCandidate?['model'] as Map?)?.cast<String, dynamic>() ?? {};
    final newUnitName = (newModel['name'] ?? _selectedCandidate?['model_name'] ?? 'Unit Pengganti').toString();
    final newAssetCode = (_selectedCandidate?['asset_code'] ?? _selectedCandidate?['code'] ?? '-').toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Before-vs-After Unit Swap Summary Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _kSurfaceColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _kBorderColor, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Unit Lama',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kSecondaryInk,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      '$oldUnitName • $oldAssetCode',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _kPrimaryInk,
                      ),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, thickness: 1, color: _kBorderColor),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Unit Pengganti',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kSecondaryInk,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      '$newUnitName • $newAssetCode',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.success,
                      ),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        const Text(
          'Rincian Biaya Penggantian Unit',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _kPrimaryInk),
        ),
        const SizedBox(height: 12),

        // Financial Breakdown Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _kSurfaceColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _kBorderColor, width: 1),
          ),
          child: Column(
            children: [
              _buildBillingRow('Tarif Unit Lama', CurrencyFormatter.format(currentItemRate)),
              const SizedBox(height: 8),
              _buildBillingRow(
                'Tarif Unit Baru',
                CurrencyFormatter.format(replacementRate),
              ),
              if (diff > 0 && _feeWaived) ...[
                const SizedBox(height: 8),
                _buildBillingRow('Pembebasan Biaya', '-${CurrencyFormatter.format(diff)}', textColor: AppColors.success),
              ],
              const SizedBox(height: 10),
              const Divider(height: 1, thickness: 1, color: _kBorderColor),
              const SizedBox(height: 10),
              _buildBillingRow(
                'Total Biaya Tukar',
                payable > 0 ? CurrencyFormatter.format(payable) : 'Rp 0 (Setara)',
                isBold: true,
                textColor: payable > 0 ? _kPrimaryInk : AppColors.success,
              ),
              if (carriedUnpaidBalance > 0) ...[
                const SizedBox(height: 10),
                Container(
                  key: const Key('exchange_carried_balance_row'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildBillingRow(
                        'Sisa Tagihan Awal (Dibawa)',
                        CurrencyFormatter.format(carriedUnpaidBalance),
                        isBold: true,
                        textColor: const Color(0xFFB45309),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        payable > 0
                            ? 'Sisa tagihan awal tetap terbawa; saat ini hanya selisih upgrade ${CurrencyFormatter.format(payable)} yang ditagihkan.'
                            : 'Sisa tagihan awal tetap terbawa pada booking ini dan tidak ada tambahan biaya untuk tukar unit setara/lebih murah.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF92400E),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Courtesy Fee Waiver Checkbox
        if (diff > 0) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _kSurfaceColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _kBorderColor, width: 1),
            ),
            child: Material(
              color: Colors.transparent,
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Bebaskan Biaya Selisih (Kompensasi / Kebijakan Toko)',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _kPrimaryInk),
                ),
                subtitle: const Text(
                  'Memerlukan otorisasi PIN Manager Toko.',
                  style: TextStyle(fontSize: 11, color: _kSecondaryInk),
                ),
                value: _feeWaived,
                onChanged: (val) => setState(() => _feeWaived = val ?? false),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],

        // Manager PIN Input if fee waived
        if (diff > 0 && _feeWaived) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.warningLight.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.warning),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.shield_outlined, size: 18, color: AppColors.warning),
                    SizedBox(width: 8),
                    Text(
                      'Otorisasi Manager Diperlukan',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: _kPrimaryInk),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _waiverReasonController,
                  decoration: InputDecoration(
                    labelText: 'Alasan Pembebasan Biaya',
                    hintText: 'Contoh: Kompensasi stok unit sama habis...',
                    fillColor: _kCanvasColor,
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _managerPinController,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'PIN Manager Override',
                    hintText: 'Masukkan 6 digit PIN Manager',
                    fillColor: _kCanvasColor,
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }

  Widget _buildBillingRow(String label, String value, {bool isBold = false, Color? textColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: textColor ?? _kPrimaryInk,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
            color: textColor ?? _kPrimaryInk,
          ),
        ),
      ],
    );
  }

  // ==========================================
  // STEP 4: Konfirmasi & Struk
  // ==========================================
  Widget _buildStep4HandoverAndReceipt() {
    final receiptData = _exchangeResult?['receipt_data'] as Map<String, dynamic>?;
    final paidDifferential =
        (receiptData?['price_differential'] as num?)?.toDouble() ??
            (_lastPaymentResult?.amountPaid ?? 0.0);
    final paymentMethodLabel =
        receiptData?['payment_method']?.toString() ??
            _lastPaymentResult?.paymentMethodName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Success Header
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.successLight,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Column(
            children: [
              Icon(Icons.check_circle_rounded, size: 48, color: AppColors.success),
              SizedBox(height: 10),
              Text(
                'Tukar Unit Berhasil',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: _kPrimaryInk),
              ),
              SizedBox(height: 4),
              Text(
                'Unit lama dialihkan ke servis.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: _kSecondaryInk),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Handover Transition Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _kSurfaceColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _kBorderColor, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Rincian Penukaran Unit:',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: _kPrimaryInk),
              ),
              const SizedBox(height: 12),
              _buildHandoverRow('Unit Lama', receiptData?['old_asset_name'] ?? '-', 'Masuk Karantina', _kDangerColor),
              const SizedBox(height: 10),
              _buildHandoverRow('Unit Baru', receiptData?['new_asset_name'] ?? '-', 'Aktif Disewa', AppColors.success),
              const SizedBox(height: 10),
              _buildHandoverRow('Batas Sewa Tetap', receiptData?['end_at'] ?? '-', 'Jadwal Normal', AppColors.info),
              if (paidDifferential > 0 || paymentMethodLabel != null) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1, thickness: 1, color: _kBorderColor),
                ),
                _buildBillingRow(
                  'Total Biaya Tukar',
                  paidDifferential > 0
                      ? CurrencyFormatter.format(paidDifferential)
                      : 'Rp 0 (Setara)',
                  isBold: true,
                ),
                if (paymentMethodLabel != null && paymentMethodLabel.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _buildBillingRow('Metode Pembayaran', paymentMethodLabel),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Print Thermal Receipt Button
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: _kPrimaryInk,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          icon: const Icon(Icons.print_rounded, color: Colors.white),
          label: const Text(
            'Cetak Struk Penggantian Unit',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          onPressed: () => _printExchangeReceipt(receiptData),
        ),
        const SizedBox(height: 12),

        // Finish & Return to Bookings Button
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: _kPrimaryInk,
            side: const BorderSide(color: _kBorderColor, width: 1),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onPressed: () {
            ref.invalidate(bookingsListProvider);
            Navigator.pop(context, _exchangeResult ?? true);
          },
          child: const Text('Selesai & Kembali ke Antrean Sewa'),
        ),
      ],
    );
  }

  Widget _buildHandoverRow(String label, String value, String tag, Color tagColor) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: _kSecondaryInk)),
              Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _kPrimaryInk)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: tagColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            tag,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tagColor),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // Bottom Action Bar
  // ==========================================
  Widget _buildBottomNavigationBar() {
    final bool isNextDisabled = _isSubmitting ||
        (_currentStep == 1 && _isStep2NextDisabled);
    final bool isStep3Surcharge = _currentStep == 2 && _payableDifferential > 0;
    final String primaryCtaLabel = _currentStep == 2
        ? (isStep3Surcharge ? 'Lanjut ke Pembayaran' : 'Konfirmasi Tukar Unit')
        : 'Lanjut ➔';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: _kCanvasColor,
        border: Border(top: BorderSide(color: _kBorderColor, width: 1)),
      ),
      child: Row(
        children: [
          if (_currentStep > 0)
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: _kCanvasColor,
                  foregroundColor: _kPrimaryInk,
                  side: const BorderSide(color: _kBorderColor, width: 1),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => setState(() => _currentStep--),
                child: const Text('Kembali'),
              ),
            ),
          if (_currentStep > 0) const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                disabledBackgroundColor: _kDisabledColor,
                disabledForegroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: isNextDisabled ? null : _handleNextStep,
              child: _isSubmitting
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : Text(
                      primaryCtaLabel,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  void _clearWaiverState() {
    _feeWaived = false;
    _waiverReasonController.clear();
    _managerPinController.clear();
  }

  void _selectCandidate(Map<String, dynamic> candidate) {
    setState(() {
      if (_selectedCandidate?['asset_id'] != candidate['asset_id']) {
        _clearWaiverState();
      }
      _selectedCandidate = candidate;
    });
  }

  bool get _isEffectiveFeeWaived => _calculatedDifferential > 0 && _feeWaived;

  Map<String, dynamic> _buildBaseExchangePayload() {
    final activeItem = _resolveActiveItem();
    final activeAssetId = widget.booking['active_asset']?['id'] ??
        activeItem?['asset_id'] ??
        activeItem?['asset']?['id'];
    final oldAssetId = _currentAssetInfo?['asset_id'] ?? activeAssetId;
    final effectiveWaived = _isEffectiveFeeWaived;

    return {
      'old_asset_id': oldAssetId,
      'new_asset_id': _selectedCandidate!['asset_id'],
      'reported_issue_category': _reportedCategory,
      'customer_complaint': _complaintController.text.trim(),
      'staff_diagnosis': _diagnosisController.text.trim().isNotEmpty
          ? _diagnosisController.text.trim()
          : null,
      'old_unit_condition_grade': _oldConditionGrade,
      'icloud_signout_verified': _icloudSignedOut,
      'old_asset_disposition': _oldDisposition,
      'fee_waived': effectiveWaived,
      'waiver_reason':
          effectiveWaived ? _waiverReasonController.text.trim() : null,
      'manager_pin': effectiveWaived ? _managerPinController.text.trim() : null,
    };
  }

  void _handleNextStep() {
    if (_currentStep == 0) {
      if (_complaintController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Harap masukkan deskripsi keluhan pelanggan.')),
        );
        return;
      }
      if (_requiresFrpCheck && !_icloudSignedOut) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Akun iCloud / FRP wajib dipastikan sudah Sign Out sebelum lanjut.')),
        );
        return;
      }
      setState(() => _currentStep = 1);
    } else if (_currentStep == 1) {
      if (_selectedCandidate == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Harap pilih salah satu unit pengganti terlebih dahulu.')),
        );
        return;
      }
      setState(() => _currentStep = 2);
    } else if (_currentStep == 2) {
      if (_payableDifferential > 0) {
        _launchPaymentScreenForExchange();
      } else {
        _executeExchangeSubmission();
      }
    }
  }

  Future<void> _launchPaymentScreenForExchange() async {
    if (_isSubmitting) return;
    final payable = _payableDifferential;
    if (payable <= 0) {
      await _executeExchangeSubmission();
      return;
    }

    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _isSubmitting = true);
    final oldUnitName = _resolveOldUnitName();
    final oldAssetCode = _resolveOldAssetCode();
    final newModel = (_selectedCandidate?['model'] as Map?)?.cast<String, dynamic>() ?? {};
    final newUnitName = (newModel['name'] ?? _selectedCandidate?['model_name'] ?? 'Unit Pengganti').toString();
    final newAssetCode = (_selectedCandidate?['asset_code'] ?? _selectedCandidate?['code'] ?? '-').toString();

    final basePayload = _buildBaseExchangePayload();
    final attemptKey = _resolveExchangeIdempotencyKey(basePayload);
    final paymentContext = PaymentContext.exchange(
      booking: widget.booking,
      additionalCost: payable,
      oldUnitSummary: '$oldUnitName • $oldAssetCode',
      newUnitSummary: '$newUnitName • $newAssetCode',
      exchangePayload: basePayload,
      idempotencyKey: attemptKey,
    );

    try {
      final result = await Navigator.push<PaymentResult>(
        context,
        MaterialPageRoute(
          builder: (_) => PaymentPage(
            paymentContext: paymentContext,
          ),
        ),
      );

      if (result == null || !result.isSuccess) {
        return;
      }

      _clearExchangeIdempotencyKey();
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        container,
      );
      if (!mounted) return;

      setState(() {
        _lastPaymentResult = result;
        _exchangeResult = result.responseData;
        _currentStep = 3;
      });
    } finally {
      if (mounted && _isSubmitting) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  String _resolveExchangeIdempotencyKey(Map<String, dynamic> payload) {
    final signature = jsonEncode(payload);
    if (_exchangeIdempotencyKey == null ||
        _exchangeAttemptSignature != signature) {
      _exchangeAttemptSignature = signature;
      _exchangeIdempotencyKey = IdempotencyHelper.generateUuidV4();
    }
    return _exchangeIdempotencyKey!;
  }

  void _clearExchangeIdempotencyKey() {
    _exchangeIdempotencyKey = null;
    _exchangeAttemptSignature = null;
  }

  Future<void> _executeExchangeSubmission() async {
    if (_isSubmitting) return;
    if (_isEffectiveFeeWaived && _managerPinController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Harap masukkan PIN Manager untuk pembebasan biaya.')),
      );
      return;
    }

    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _isSubmitting = true);

    try {
      final repo = ref.read(bookingRepositoryProvider);
      final bookingId = widget.booking['id'] ?? widget.booking['booking_id'];
      final payload = _buildBaseExchangePayload();
      final attemptKey = _resolveExchangeIdempotencyKey(payload);

      final result = await runWithShiftRecovery<Map<String, dynamic>>(
        context: context,
        ref: ref,
        container: container,
        branchId: _bookingBranchId,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isSubmitting = !isModalOpen);
        },
        action: () => repo.exchangeRentalUnit(
          bookingId,
          payload,
          idempotencyKey: attemptKey,
          branchId: _bookingBranchId,
        ),
      );
      _clearExchangeIdempotencyKey();
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        container,
      );

      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _exchangeResult = result;
          _currentStep = 3;
        });
      }
    } on ShiftRecoveryCancelledException {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.danger,
            content: Text(
              'Gagal melakukan tukar unit: ${ApiClient.extractErrorMessage(e)}',
            ),
          ),
        );
      }
    }
  }

  void _printExchangeReceipt(Map<String, dynamic>? receiptData) {
    if (receiptData == null) return;

    final printerState = ref.read(printerProvider);
    final bizState = ref.read(businessProvider);
    final settings = printerState.settings;
    final shopName = bizState.resolvedStoreName;
    final rawBranch = (receiptData['branch_name']?.toString() ?? bizState.resolvedBranchName).trim();
    final resolvedBranch = rawBranch.isNotEmpty ? rawBranch : 'Cabang Utama';
    final branchAddress = (receiptData['branch_address']?.toString() ?? bizState.resolvedBranchAddress).trim();
    final branchPhone = (receiptData['branch_phone']?.toString() ?? bizState.resolvedBranchPhone).trim();

    final diff = (receiptData['price_differential'] as num?)?.toDouble() ?? 0.0;
    final receiptNumber = (receiptData['receipt_number'] ?? receiptData['booking_code'] ?? '-').toString();
    final bookingCode = receiptData['booking_code']?.toString();
    final oldUnitName = (receiptData['old_asset_name'] ?? 'Unit Lama').toString();
    final oldUnitSerial = (receiptData['old_asset_serial'] ?? receiptData['old_asset_code'])?.toString();
    final exchangeReason = receiptData['reported_issue']?.toString();
    final newUnitName = (receiptData['new_asset_name'] ?? 'Unit Pengganti').toString();
    final newUnitSerial = (receiptData['new_asset_serial'] ?? receiptData['new_asset_code'])?.toString();
    final cashReceived =
        (receiptData['cash_received'] as num?)?.toDouble() ??
        ((_lastPaymentResult?.cashReceived ?? 0) > 0
            ? _lastPaymentResult!.cashReceived
            : diff);
    final cashChange =
        (receiptData['cash_change'] as num?)?.toDouble() ??
        (_lastPaymentResult?.cashChange ?? 0.0);

    final receiptDoc = ReceiptDocumentData(
      storeName: shopName.isNotEmpty ? shopName : 'Toko Rental',
      storeAddress: branchAddress,
      storePhone: branchPhone,
      branchName: resolvedBranch,
      title: 'BUKTI PENGGANTIAN UNIT',
      transactionCode: receiptNumber,
      bookingCode: bookingCode,
      printedAt: DateFormatter.formatFull(DateTime.now()),
      cashierName: (receiptData['cashier_name'] ?? 'Kasir').toString(),
      customerName: (receiptData['customer_name'] ?? 'Pelanggan').toString(),
      customerPhone: (receiptData['customer_phone'] ?? '').toString(),
      rentalPeriodLabel: receiptData['end_at'] != null ? 'Batas Sewa: ${receiptData['end_at']}' : '',
      items: [
        ReceiptDocumentItem(
          name: 'Unit Lama: $oldUnitName',
          variantOrCode: oldUnitSerial,
          durationLabel: exchangeReason != null && exchangeReason.isNotEmpty ? 'Kendala: $exchangeReason' : null,
          unitPrice: 0,
          totalPrice: 0,
        ),
        ReceiptDocumentItem(
          name: 'Unit Baru: $newUnitName',
          variantOrCode: newUnitSerial,
          unitPrice: diff,
          totalPrice: diff,
        ),
      ],
      subtotal: diff,
      totalAmount: diff,
      paidAmount: cashReceived,
      changeAmount: cashChange,
      paymentMethodLabel: (receiptData['payment_method'] ??
              _lastPaymentResult?.paymentMethodName ??
              (diff > 0 ? 'Tunai' : 'Tanpa Biaya (Setara)'))
          .toString(),
      qrData: bookingCode ?? receiptNumber,
    ).applySettings(settings, business: bizState);

    showDialog(
      context: context,
      builder: (_) => ThermalReceiptPreviewDialog.fromDocument(
        title: 'Bukti Penggantian Unit',
        document: receiptDoc,
      ),
    );
  }
}
