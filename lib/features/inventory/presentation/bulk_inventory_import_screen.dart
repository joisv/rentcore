import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/idempotency_helper.dart';
import '../../../core/utils/inventory_file_parser.dart';
import '../../../core/utils/inventory_text_parser.dart';
import '../../../shared/widgets/branch_target_dropdown.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../auth/providers/business_provider.dart';
import '../../home/providers/dashboard_provider.dart';
import '../data/asset_repository.dart';
import '../providers/asset_provider.dart';

typedef PickImportFileCallback =
    Future<({String fileName, Uint8List bytes})?> Function();

typedef PickModelImageCallback = Future<Uint8List?> Function();

List<BulkImportDraftItem> _parseSpreadsheetInIsolate(
  ({Uint8List bytes, String fileName}) args,
) => InventoryFileParser.parseBytes(bytes: args.bytes, fileName: args.fileName);

class BulkInventoryImportScreen extends ConsumerStatefulWidget {
  final VoidCallback? onSuccess;
  final PickImportFileCallback? onPickFileOverride;
  final PickModelImageCallback? onPickModelImageOverride;

  const BulkInventoryImportScreen({
    super.key,
    this.onSuccess,
    this.onPickFileOverride,
    this.onPickModelImageOverride,
  });

  @override
  ConsumerState<BulkInventoryImportScreen> createState() =>
      _BulkInventoryImportScreenState();
}

class _BulkInventoryImportScreenState
    extends ConsumerState<BulkInventoryImportScreen> {
  static const String sampleWhatsAppText =
      'Kamera Sony A7 III - 6j: 100rb, 12j: 175rb, 24j: 250rb - 3 unit\n'
      'PlayStation 5 - 12j: 90rb, 24j: 150rb - PS5-01, PS5-02\n'
      'Lensa Sigma 35mm - 100rb - 2 unit';

  int _activeTabIndex = 0; // 0 = Tempel Teks WA, 1 = File Excel / CSV
  final TextEditingController _waTextController = TextEditingController();

  final List<_EditableDraftRow> _draftRows = [];
  final Map<String, TextEditingController> _groupModelControllers = {};
  final Map<String, TextEditingController> _groupRateControllers = {};
  final Map<String, TextEditingController> _unitCodeControllers = {};
  final Map<String, Uint8List> _groupPhotoBytes = {};
  final Map<String, String> _groupPhotoDataUris = {};

  String? _detectedClipboardText;
  bool _showClipboardBanner = false;
  String? _selectedFileName;
  bool _isParsingFile = false;
  bool _isDownloadingTemplate = false;
  bool _isSubmitting = false;
  int? _selectedBranchId;
  String? _branchValidationError;
  int _groupSeed = 0;
  String? _bulkImportIdempotencyKey;
  String? _bulkImportSignature;

  @override
  void initState() {
    super.initState();
    _inspectClipboardOnOpen();
  }

  Future<void> _inspectClipboardOnOpen() async {
    try {
      if (_waTextController.text.trim().isNotEmpty) return;
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (!mounted) return;
      if (text.isNotEmpty && text.contains('\n')) {
        setState(() {
          _detectedClipboardText = text;
          _showClipboardBanner = true;
        });
      }
    } catch (_) {
      // Ignore clipboard access errors on restricted platforms
    }
  }

  void _pasteAndProcessDetectedClipboard() {
    final text = _detectedClipboardText;
    if (text == null || text.trim().isEmpty) return;
    setState(() {
      _waTextController.text = text;
      _showClipboardBanner = false;
    });
    _processWhatsAppText();
  }

  @override
  void dispose() {
    _waTextController.dispose();
    _disposeDraftControllers();
    super.dispose();
  }

  void _disposeDraftControllers() {
    for (final c in _groupModelControllers.values) {
      c.dispose();
    }
    for (final c in _groupRateControllers.values) {
      c.dispose();
    }
    for (final c in _unitCodeControllers.values) {
      c.dispose();
    }
    _groupModelControllers.clear();
    _groupRateControllers.clear();
    _unitCodeControllers.clear();
    _groupPhotoBytes.clear();
    _groupPhotoDataUris.clear();
  }

  void _populateDraftItems(List<BulkImportDraftItem> parsedItems) {
    _disposeDraftControllers();
    _draftRows.clear();

    final groupKeysByNormModel = <String, String>{};

    for (final item in parsedItems) {
      final normModel = item.modelName.trim().toLowerCase();
      final groupKey = groupKeysByNormModel.putIfAbsent(normModel, () {
        _groupSeed++;
        return 'grp_$_groupSeed';
      });

      _draftRows.add(_EditableDraftRow(groupKey: groupKey, item: item));

      _groupModelControllers.putIfAbsent(
        groupKey,
        () => TextEditingController(text: item.modelName),
      );
      _groupRateControllers.putIfAbsent(
        groupKey,
        () => TextEditingController(
          text: CurrencyFormatter.formatNumber(
            item.dailyRate <= 0 ? 0 : item.dailyRate.round(),
          ),
        ),
      );
      _unitCodeControllers[item.id] = TextEditingController(
        text: item.unitCode ?? '',
      );
    }

    setState(() {});
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Clipboard kosong. Salin daftar unit terlebih dahulu.'),
          backgroundColor: Color(0xFF0F172A),
        ),
      );
      return;
    }
    setState(() {
      _waTextController.text = text;
      _showClipboardBanner = false;
    });
  }

  Future<void> _processWhatsAppText() async {
    final raw = _waTextController.text.trim();
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Masukkan atau tempel daftar teks terlebih dahulu.'),
          backgroundColor: Color(0xFF0F172A),
        ),
      );
      return;
    }

    final parsed = raw.length >= 4096
        ? await compute(InventoryTextParser.parse, raw)
        : InventoryTextParser.parse(raw);
    if (!mounted) return;
    if (parsed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tidak ditemukan baris unit yang valid. Periksa format daftar Anda.',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    _populateDraftItems(parsed);
  }

  Future<void> _pickSpreadsheetFile() async {
    if (_isParsingFile) return;
    setState(() => _isParsingFile = true);
    final messenger = ScaffoldMessenger.of(context);

    try {
      ({String fileName, Uint8List bytes})? picked;
      if (widget.onPickFileOverride != null) {
        picked = await widget.onPickFileOverride!();
      } else {
        final pickedFile = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const <String>['csv', 'xlsx'],
        );
        if (pickedFile != null) {
          final fileLength = await pickedFile.length();
          if (fileLength != null &&
              fileLength > InventoryFileParser.maxImportFileBytes) {
            throw const FormatException(
              'Ukuran file impor melebihi batas maksimum 10 MB.',
            );
          }
          final bytes = await pickedFile.readAsBytes();
          picked = (fileName: pickedFile.name, bytes: bytes);
        }
      }

      if (!mounted) return;
      if (picked == null) {
        setState(() => _isParsingFile = false);
        return;
      }
      if (picked.bytes.length > InventoryFileParser.maxImportFileBytes) {
        throw const FormatException(
          'Ukuran file impor melebihi batas maksimum 10 MB.',
        );
      }

      final parsed = picked.bytes.length >= 16 * 1024
          ? await compute(_parseSpreadsheetInIsolate, (
              bytes: picked.bytes,
              fileName: picked.fileName,
            ))
          : InventoryFileParser.parseBytes(
              bytes: picked.bytes,
              fileName: picked.fileName,
            );

      if (!mounted) return;
      setState(() {
        _selectedFileName = picked!.fileName;
        _isParsingFile = false;
      });

      if (parsed.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'File tidak berisi baris unit yang valid. Pastikan kolom Nama Model dan Tarif Harian terisi.',
            ),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }

      _populateDraftItems(parsed);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isParsingFile = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal membaca file: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _pickGroupModelPhoto(String groupKey) async {
    try {
      Uint8List? bytes;
      if (widget.onPickModelImageOverride != null) {
        bytes = await widget.onPickModelImageOverride!();
      } else {
        final picker = ImagePicker();
        final pickedFile = await picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 82,
        );
        if (pickedFile != null) {
          bytes = await pickedFile.readAsBytes();
        }
      }

      if (bytes == null || bytes.isEmpty || !mounted) return;

      final dataUri = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      setState(() {
        _groupPhotoBytes[groupKey] = bytes!;
        _groupPhotoDataUris[groupKey] = dataUri;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memilih foto model: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _downloadTemplate() async {
    if (_isDownloadingTemplate) return;
    setState(() => _isDownloadingTemplate = true);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final repo = ref.read(assetRepositoryProvider);
      String csvContent;
      try {
        csvContent = await repo.downloadInventoryImportTemplateCsv();
      } catch (_) {
        csvContent = AssetRepository.defaultInventoryImportTemplateCsv;
      }

      String? savedPath;
      if (!kIsWeb) {
        try {
          final dir = await getTemporaryDirectory();
          final file = File(
            '${dir.path}/template_impor_inventaris_sewakasir.csv',
          );
          await file.writeAsString(csvContent);
          savedPath = file.path;
        } catch (_) {
          savedPath = null;
        }
      }

      await Clipboard.setData(ClipboardData(text: csvContent));

      if (!mounted) return;
      setState(() => _isDownloadingTemplate = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            savedPath != null
                ? 'Template CSV berhasil diunduh ($savedPath) & disalin ke clipboard.'
                : 'Template CSV berhasil diunduh & disalin ke clipboard.',
          ),
          backgroundColor: const Color(0xFF0F172A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDownloadingTemplate = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Gagal mengunduh template CSV.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  void _updateGroupModelName(String groupKey, String newName) {
    setState(() {
      for (var i = 0; i < _draftRows.length; i++) {
        if (_draftRows[i].groupKey == groupKey) {
          _draftRows[i] = _draftRows[i].copyWith(
            item: _draftRows[i].item.copyWith(modelName: newName),
          );
        }
      }
    });
  }

  void _updateGroupDailyRate(String groupKey, String rawRate) {
    final parsed = InventoryTextParser.parseCurrencyValue(rawRate) ??
        double.tryParse(rawRate.replaceAll(RegExp(r'[^0-9.]'), '')) ??
        0.0;
    setState(() {
      for (var i = 0; i < _draftRows.length; i++) {
        if (_draftRows[i].groupKey == groupKey) {
          final currentTiers = List<BulkImportTier>.from(
            _draftRows[i].item.effectiveTiers,
          );
          final idx24 = currentTiers.indexWhere((t) => t.durationHours == 24);
          if (idx24 >= 0) {
            currentTiers[idx24] = currentTiers[idx24].copyWith(price: parsed);
          } else if (currentTiers.isNotEmpty) {
            currentTiers[currentTiers.length - 1] =
                currentTiers.last.copyWith(price: parsed);
          }
          _draftRows[i] = _draftRows[i].copyWith(
            item: _draftRows[i].item.copyWith(
                  dailyRate: parsed,
                  tiers: currentTiers,
                ),
          );
        }
      }
    });
  }

  void _toggleGroupAddon(String groupKey, bool isAddon) {
    setState(() {
      for (var i = 0; i < _draftRows.length; i++) {
        if (_draftRows[i].groupKey == groupKey) {
          _draftRows[i] = _draftRows[i].copyWith(
            item: _draftRows[i].item.copyWith(isAddon: isAddon),
          );
        }
      }
    });
  }

  void _incrementGroupUnitCount(String groupKey) {
    final groupItems =
        _draftRows.where((r) => r.groupKey == groupKey).toList();
    if (groupItems.isEmpty) return;
    final template = groupItems.last.item;
    final newItem = template.copyWith(
      id: InventoryTextParser.nextDraftId(),
      clearUnitCode: true,
      clearSerialNumber: true,
    );
    setState(() {
      _unitCodeControllers[newItem.id] = TextEditingController();
      final lastIndex =
          _draftRows.lastIndexWhere((r) => r.groupKey == groupKey);
      _draftRows.insert(
        lastIndex + 1,
        _EditableDraftRow(groupKey: groupKey, item: newItem),
      );
    });
  }

  void _decrementGroupUnitCount(String groupKey) {
    final lastIndex = _draftRows.lastIndexWhere((r) => r.groupKey == groupKey);
    if (lastIndex < 0) return;
    final itemId = _draftRows[lastIndex].item.id;
    _deleteRow(itemId);
  }

  void _removeGroupTier(String groupKey, int tierIndex) {
    setState(() {
      for (var i = 0; i < _draftRows.length; i++) {
        if (_draftRows[i].groupKey == groupKey) {
          final currentTiers = List<BulkImportTier>.from(
            _draftRows[i].item.effectiveTiers,
          );
          if (currentTiers.length <= 1 ||
              tierIndex < 0 ||
              tierIndex >= currentTiers.length) {
            continue;
          }
          currentTiers.removeAt(tierIndex);
          final newPrimaryRate =
              InventoryTextParser.resolvePrimaryDailyRate(currentTiers);
          _draftRows[i] = _draftRows[i].copyWith(
            item: _draftRows[i].item.copyWith(
                  dailyRate: newPrimaryRate,
                  tiers: currentTiers,
                ),
          );
          _groupRateControllers[groupKey]?.text =
              CurrencyFormatter.formatNumber(
                newPrimaryRate <= 0 ? 0 : newPrimaryRate.round(),
              );
        }
      }
    });
  }

  void _updateRowUnitCode(String itemId, String newCode) {
    setState(() {
      for (var i = 0; i < _draftRows.length; i++) {
        if (_draftRows[i].item.id == itemId) {
          final trimmed = newCode.trim();
          _draftRows[i] = _draftRows[i].copyWith(
            item: _draftRows[i].item.copyWith(
              unitCode: trimmed.isEmpty ? null : trimmed.toUpperCase(),
              clearUnitCode: trimmed.isEmpty,
            ),
          );
          break;
        }
      }
    });
  }

  void _setRowInitialStatus(String itemId, String newStatus) {
    setState(() {
      for (var i = 0; i < _draftRows.length; i++) {
        if (_draftRows[i].item.id == itemId) {
          _draftRows[i] = _draftRows[i].copyWith(
            item: _draftRows[i].item.copyWith(initialStatus: newStatus),
          );
          break;
        }
      }
    });
  }

  void _toggleRowInitialStatus(String itemId) {
    for (var i = 0; i < _draftRows.length; i++) {
      if (_draftRows[i].item.id == itemId) {
        final current = _draftRows[i].item.initialStatus;
        _setRowInitialStatus(itemId, current == 'rented' ? 'ready' : 'rented');
        break;
      }
    }
  }

  void _deleteRow(String itemId) {
    setState(() {
      _draftRows.removeWhere((r) => r.item.id == itemId);
      _unitCodeControllers.remove(itemId)?.dispose();
    });
  }

  int get _uniqueModelCount {
    return _draftRows
        .map((r) => r.item.modelName.trim().toLowerCase())
        .where((name) => name.isNotEmpty)
        .toSet()
        .length;
  }

  int get _totalUnitCount => _draftRows.length;

  Future<void> _submitBulkImport() async {
    if (_draftRows.isEmpty || _isSubmitting) return;

    final bizState = ref.read(businessProvider);
    final needsBranchPicker =
        bizState.isConsolidated && bizState.activeBranches.isNotEmpty;
    final effectiveBranchId = needsBranchPicker
        ? _selectedBranchId
        : bizState.activeBranchId;

    if (needsBranchPicker && effectiveBranchId == null) {
      setState(
        () => _branchValidationError = 'Pilih cabang tujuan impor terlebih dahulu.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih cabang tujuan impor terlebih dahulu.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final hasEmptyModel = _draftRows.any(
      (r) => r.item.modelName.trim().isEmpty,
    );
    if (hasEmptyModel) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nama model tidak boleh kosong.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _branchValidationError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);

    try {
      final repo = ref.read(assetRepositoryProvider);
      final seenPhotoGroups = <String>{};
      final payloadItems = _draftRows.map((r) {
        final json = r.item.toApiJson();
        final groupPhoto = _groupPhotoDataUris[r.groupKey];
        if (groupPhoto != null && groupPhoto.isNotEmpty) {
          if (seenPhotoGroups.add(r.groupKey)) {
            json['image_base64'] = groupPhoto;
          } else {
            json.remove('image_base64');
          }
        } else if (json.containsKey('image_base64')) {
          if (!seenPhotoGroups.add(r.groupKey)) {
            json.remove('image_base64');
          }
        }
        return json;
      }).toList();

      final payloadSignature =
          '${effectiveBranchId ?? ''}|${jsonEncode(payloadItems)}';
      if (_bulkImportIdempotencyKey == null ||
          _bulkImportSignature != payloadSignature) {
        _bulkImportSignature = payloadSignature;
        _bulkImportIdempotencyKey = IdempotencyHelper.generateUuidV4();
      }
      final container = ProviderScope.containerOf(context, listen: false);
      final res = await repo.bulkImportInventory(
        items: payloadItems,
        branchId: effectiveBranchId,
        idempotencyKey: _bulkImportIdempotencyKey,
      );
      _bulkImportIdempotencyKey = null;
      _bulkImportSignature = null;

      final dataMap = res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : res;
      final status =
          (res['status'] ?? dataMap['status'])?.toString().toLowerCase() ??
          'ready';
      final createdUnits =
          (res['created_units_count'] ?? dataMap['created_units_count']) ??
          payloadItems.length;
      final createdModels =
          (res['created_models_count'] ?? dataMap['created_models_count']) ?? 0;

      container.invalidate(inventoryListProvider);
      container.invalidate(productsProvider);
      container.invalidate(categoriesProvider);
      container.invalidate(catalogModelsProvider);
      container.invalidate(allCatalogModelsProvider);
      container.invalidate(dashboardKpiProvider);
      widget.onSuccess?.call();

      if (!mounted) return;
      nav.pop(res);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            status == 'pending_approval'
                ? '$createdUnits unit berhasil diajukan dan menunggu persetujuan Owner.'
                : 'Berhasil mengimpor $createdUnits unit dan $createdModels model baru.',
          ),
          backgroundColor: const Color(0xFF0F172A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Gagal mengimpor daftar inventaris.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final modelCount = _uniqueModelCount;
    final unitCount = _totalUnitCount;
    final isImportWide = context.isImportWide;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: isImportWide ? 68 : kToolbarHeight,
        leading: isImportWide
            ? Center(
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.canvas,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.hairlineBorder),
                  ),
                  child: IconButton(
                    key: const Key('bulk_import_back_button'),
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 16,
                      color: Color(0xFF0F172A),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              )
            : IconButton(
                key: const Key('bulk_import_back_button'),
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: Color(0xFF0F172A),
                ),
                onPressed: () => Navigator.of(context).pop(),
              ),
        titleSpacing: isImportWide ? 10 : 4,
        title: isImportWide
            ? const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Impor Unit & Model',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 20,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.35,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Tempel daftar dari WhatsApp atau unggah file Excel/CSV untuk menambahkan banyak unit sekaligus',
                    key: Key('bulk_import_tablet_subtitle'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ],
              )
            : const Text(
                'Impor Unit & Model',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.3,
                ),
              ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _buildImportScrollBody(
              modelCount: modelCount,
              unitCount: unitCount,
            ),
          ),
          if (!isImportWide)
            _buildStickyBottomBar(modelCount: modelCount, unitCount: unitCount),
        ],
      ),
    );
  }

  Widget _buildSegmentedTabSwitcher() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.hairlineBorder, width: 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildSegmentPill(
              key: const Key('bulk_import_tab_wa'),
              label: 'Teks WhatsApp',
              icon: Icons.chat_bubble_outline_rounded,
              selected: _activeTabIndex == 0,
              onTap: () => setState(() => _activeTabIndex = 0),
            ),
          ),
          const SizedBox(width: 3),
          Expanded(
            child: _buildSegmentPill(
              key: const Key('bulk_import_tab_file'),
              label: 'File Excel / CSV',
              icon: Icons.table_chart_outlined,
              selected: _activeTabIndex == 1,
              onTap: () => setState(() => _activeTabIndex = 1),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentPill({
    required Key key,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.canvas : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: selected
                ? Border.all(color: AppColors.hairlineBorder, width: 1)
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? AppColors.inkPrimary : AppColors.inkMuted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? AppColors.inkPrimary : AppColors.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _fillSampleWhatsAppText() {
    setState(() {
      _waTextController.text = sampleWhatsAppText;
      _showClipboardBanner = false;
    });
  }

  Widget _buildClipboardAutoDetectBanner() {
    final snippet = (_detectedClipboardText ?? '')
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(2)
        .join(' • ');

    return Container(
      key: const Key('bulk_import_clipboard_banner'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
            ),
            child: const Icon(
              Icons.content_paste_go_rounded,
              size: 16,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Daftar terdeteksi di Clipboard',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  snippet,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 32,
            child: ElevatedButton(
              key: const Key('bulk_import_clipboard_paste_process_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: _pasteAndProcessDetectedClipboard,
              child: const Text(
                'Tempel & Proses',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          IconButton(
            key: const Key('bulk_import_clipboard_dismiss_button'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: Color(0xFF64748B),
            ),
            onPressed: () => setState(() => _showClipboardBanner = false),
          ),
        ],
      ),
    );
  }

  Widget _buildWhatsAppPasteSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_showClipboardBanner && _detectedClipboardText != null)
          _buildClipboardAutoDetectBanner(),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Daftar Unit / Price List',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              key: const Key('bulk_import_fill_sample_button'),
              onTap: _fillSampleWhatsAppText,
              borderRadius: BorderRadius.circular(7),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  'Isi Contoh',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accentPressed,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              key: const Key('bulk_import_paste_clipboard_button'),
              onTap: _pasteFromClipboard,
              borderRadius: BorderRadius.circular(7),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.content_paste_rounded,
                      size: 13,
                      color: AppColors.inkSecondary,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Tempel',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('bulk_import_wa_text_field'),
          controller: _waTextController,
          minLines: context.isImportWide ? 7 : 4,
          maxLines: context.isImportWide ? 10 : 6,
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.inkPrimary,
            height: 1.5,
          ),
          decoration: InputDecoration(
            hintMaxLines: 3,
            hintText:
                'Contoh:\n'
                'Kamera Sony A7 III - 6j: 100rb, 12j: 175rb, 24j: 250rb - 3 unit\n'
                'Lensa Sigma 35mm - 100rb - 2 unit',
            hintStyle: const TextStyle(
              fontSize: 13,
              color: Color(0xFF94A3B8),
              height: 1.5,
            ),
            filled: true,
            fillColor: AppColors.surface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: AppColors.hairlineBorder,
                width: 1,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: AppColors.hairlineBorder,
                width: 1,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: AppColors.accent,
                width: 1.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Format: Nama Produk - Tarif (6j / 12j / 24j) - Jumlah/Kode Unit',
          key: Key('bulk_import_format_guide_strip'),
          style: TextStyle(
            fontSize: 11.5,
            color: AppColors.inkMuted,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 42,
          child: OutlinedButton(
            key: const Key('bulk_import_process_text_button'),
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColors.canvas,
              foregroundColor: AppColors.inkPrimary,
              elevation: 0,
              side: const BorderSide(color: AppColors.hairlineBorder, width: 1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _processWhatsAppText,
            child: const Text(
              'Proses Daftar',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpreadsheetFileSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('bulk_import_file_dropzone'),
            onTap: _pickSpreadsheetFile,
            borderRadius: BorderRadius.circular(12),
            child: CustomPaint(
              painter: _DashedBorderPainter(
                color: const Color(0xFFCBD5E1),
                borderRadius: 12,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 28,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFE2E8F0),
                          width: 1,
                        ),
                      ),
                      child: const Icon(
                        Icons.upload_file_outlined,
                        size: 22,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _selectedFileName ?? 'Pilih File Excel (.xlsx) atau CSV (.csv)',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Ketuk untuk memilih file spreadsheet inventaris Anda (maks. 200 unit per impor).',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.inkMuted,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.center,
          child: TextButton.icon(
            key: const Key('bulk_import_download_template_button'),
            onPressed: _isDownloadingTemplate ? null : _downloadTemplate,
            icon: const Icon(
              Icons.download_rounded,
              size: 16,
              color: Color(0xFF0F172A),
            ),
            label: Text(
              _isDownloadingTemplate
                  ? 'Mengunduh Template...'
                  : 'Unduh Template CSV/Excel',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewSectionHeader(int modelCount, int unitCount) {
    return Row(
      children: [
        const Expanded(
          child: Text(
            'Pratinjau & Edit Daftar Impor',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
              letterSpacing: -0.2,
            ),
          ),
        ),
        Text(
          '$modelCount Model • $unitCount Unit',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.inkMuted,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildImportScrollBody({
    required int modelCount,
    required int unitCount,
  }) {
    final orderedGroupKeys = <String>[];
    final rowsByGroup = <String, List<({_EditableDraftRow row, int globalIndex})>>{};

    for (var i = 0; i < _draftRows.length; i++) {
      final row = _draftRows[i];
      if (!rowsByGroup.containsKey(row.groupKey)) {
        orderedGroupKeys.add(row.groupKey);
        rowsByGroup[row.groupKey] = [];
      }
      rowsByGroup[row.groupKey]!.add((row: row, globalIndex: i));
    }

    final hasPreview = orderedGroupKeys.isNotEmpty;
    final itemCount = 1 + (hasPreview ? 1 + orderedGroupKeys.length : 0);

    final bizState = ref.watch(businessProvider);
    final branches = bizState.activeBranches;
    final needsBranchPicker = bizState.isConsolidated && branches.isNotEmpty;

    Widget buildSourceInputColumn() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (needsBranchPicker) ...[
            BranchTargetDropdown(
              dropdownKey: const Key('bulk_import_branch_dropdown'),
              label: 'Cabang Tujuan Impor *',
              hintText: 'Pilih Cabang Tujuan Impor...',
              branches: branches,
              selectedBranchId: _selectedBranchId,
              errorText: _branchValidationError,
              onChanged: (val) => setState(() {
                _selectedBranchId = val;
                _branchValidationError = null;
              }),
            ),
            const SizedBox(height: 14),
          ],
          _buildSegmentedTabSwitcher(),
          const SizedBox(height: 16),
          if (_activeTabIndex == 0)
            _buildWhatsAppPasteSection()
          else
            _buildSpreadsheetFileSection(),
        ],
      );
    }

    if (context.isImportWide) {
      final previewItemCount = hasPreview ? orderedGroupKeys.length : 1;
      return Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 0),
        child: ResponsiveContentBox(
          maxWidth: 1180,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 90,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.hairlineBorder),
                    ),
                    child: buildSourceInputColumn(),
                  ),
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                flex: 115,
                child: ListView.builder(
                  padding: const EdgeInsets.only(bottom: 32),
                  itemCount: 1 + previewItemCount + 1,
                  itemBuilder: (context, idx) {
                    if (idx == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _buildPreviewSectionHeader(modelCount, unitCount),
                      );
                    }
                    if (idx == 1 + previewItemCount) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: _buildTabletSubmitCard(
                          modelCount: modelCount,
                          unitCount: unitCount,
                        ),
                      );
                    }
                    if (!hasPreview) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 32,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.hairlineBorder),
                        ),
                        child: const Text(
                          'Pratinjau model & unit yang diproses akan muncul di sini.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      );
                    }
                    final gIndex = idx - 1;
                    final gKey = orderedGroupKeys[gIndex];
                    return _buildGroupPreviewCard(
                      gIndex: gIndex,
                      groupKey: gKey,
                      groupEntries: rowsByGroup[gKey]!,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        context.isTablet ? 28 : 20,
        16,
        context.isTablet ? 28 : 20,
        32,
      ),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (index == 0) {
          return buildSourceInputColumn();
        }
        if (index == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 22),
              _buildPreviewSectionHeader(modelCount, unitCount),
              const SizedBox(height: 12),
            ],
          );
        }
        final gIndex = index - 2;
        final groupKey = orderedGroupKeys[gIndex];
        return _buildGroupPreviewCard(
          gIndex: gIndex,
          groupKey: groupKey,
          groupEntries: rowsByGroup[groupKey]!,
        );
      },
    );
  }

  Widget _buildGroupPreviewCard({
    required int gIndex,
    required String groupKey,
    required List<({_EditableDraftRow row, int globalIndex})> groupEntries,
  }) {
    final firstItem = groupEntries.first.row.item;
    final modelController = _groupModelControllers[groupKey]!;
    final rateController = _groupRateControllers[groupKey]!;
    final photoBytes = _groupPhotoBytes[groupKey];
    final tiers = firstItem.effectiveTiers;
    final resolvedImageUrl = ApiConstants.resolveMediaUrl(firstItem.imageUrl);

    return Container(
      key: Key('bulk_import_group_card_$gIndex'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairlineBorder, width: 1),
      ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Row 1 — Model Identity (36x36 Photo Thumbnail + Soft Nama Model Input + Compact Add-on Pill)
              Row(
                children: [
                  Tooltip(
                    message: 'Pilih Foto Model',
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('bulk_import_model_photo_picker_$gIndex'),
                        onTap: () => _pickGroupModelPhoto(groupKey),
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: AppColors.hairlineBorder,
                              width: 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: photoBytes != null
                              ? Image.memory(
                                  photoBytes,
                                  width: 36,
                                  height: 36,
                                  fit: BoxFit.cover,
                                )
                              : (resolvedImageUrl != null
                                  ? Image.network(
                                      resolvedImageUrl,
                                      width: 36,
                                      height: 36,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.add_a_photo_outlined,
                                        size: 17,
                                        color: AppColors.inkMuted,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.add_a_photo_outlined,
                                      size: 17,
                                      color: AppColors.inkMuted,
                                    )),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        key: Key('bulk_import_model_field_$gIndex'),
                        controller: modelController,
                        onChanged: (val) =>
                            _updateGroupModelName(groupKey, val),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkPrimary,
                        ),
                        decoration: _softSurfaceInputDecoration(
                          hintText: 'Nama model barang',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    key: Key('bulk_import_addon_toggle_$gIndex'),
                    onTap: () =>
                        _toggleGroupAddon(groupKey, !firstItem.isAddon),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: firstItem.isAddon
                            ? AppColors.inkPrimary
                            : AppColors.canvas,
                        borderRadius: BorderRadius.circular(8),
                        border: firstItem.isAddon
                            ? null
                            : Border.all(
                                color: AppColors.hairlineBorder,
                                width: 1,
                              ),
                      ),
                      child: Text(
                        'Add-on',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: firstItem.isAddon
                              ? Colors.white
                              : AppColors.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Row 2 — Formatted Rate & Unit Stepper
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        key: Key('bulk_import_rate_field_$gIndex'),
                        controller: rateController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          _ThousandSeparatorInputFormatter(),
                        ],
                        onChanged: (val) =>
                            _updateGroupDailyRate(groupKey, val),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkPrimary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: _softSurfaceInputDecoration(
                          hintText: 'Tarif / Hari',
                          prefixText: 'Rp ',
                          suffixText: '/ hari',
                          bordered: true,
                          borderRadius: 9,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: AppColors.hairlineBorder,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          key: Key('bulk_import_qty_dec_$gIndex'),
                          onTap: () => _decrementGroupUnitCount(groupKey),
                          borderRadius: BorderRadius.circular(8),
                          child: const SizedBox(
                            width: 30,
                            height: 36,
                            child: Icon(
                              Icons.remove_rounded,
                              size: 15,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Text(
                            '${groupEntries.length} Unit',
                            key: Key('bulk_import_qty_value_$gIndex'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkPrimary,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        InkWell(
                          key: Key('bulk_import_qty_inc_$gIndex'),
                          onTap: () => _incrementGroupUnitCount(groupKey),
                          borderRadius: BorderRadius.circular(8),
                          child: const SizedBox(
                            width: 30,
                            height: 36,
                            child: Icon(
                              Icons.add_rounded,
                              size: 15,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Conditional multi-rate chips (hidden for a single default 24h tier)
              if (tiers.length > 1 || tiers.first.durationHours != 24) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var tIndex = 0; tIndex < tiers.length; tIndex++)
                      Container(
                        key: Key(
                          'bulk_import_tier_chip_${gIndex}_$tIndex',
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: AppColors.hairlineBorder,
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${tiers[tIndex].label} • ${CurrencyFormatter.format(tiers[tIndex].price)}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkSecondary,
                                fontFeatures: [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              key: Key(
                                'bulk_import_tier_remove_${gIndex}_$tIndex',
                              ),
                              onTap: () => _removeGroupTier(groupKey, tIndex),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 11,
                                color: AppColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],

              const SizedBox(height: 10),
              const Divider(height: 1, thickness: 1, color: AppColors.borderSubtle),
              const SizedBox(height: 4),

              // Physical Unit Rows
              for (var i = 0; i < groupEntries.length; i++)
                _buildUnitPreviewRow(
                  row: groupEntries[i].row,
                  globalIndex: groupEntries[i].globalIndex,
                  isLast: i == groupEntries.length - 1,
                ),
            ],
          ),
        );
  }

  Widget _buildUnitPreviewRow({
    required _EditableDraftRow row,
    required int globalIndex,
    required bool isLast,
  }) {
    final item = row.item;
    final codeController = _unitCodeControllers[item.id]!;
    final isRented = item.initialStatus == 'rented';

    return Container(
      padding: EdgeInsets.only(top: 5, bottom: isLast ? 0 : 5),
      decoration: isLast
          ? null
          : const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppColors.borderSubtle, width: 1),
              ),
            ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 32,
              child: TextField(
                key: Key('bulk_import_unit_code_field_$globalIndex'),
                controller: codeController,
                onChanged: (val) => _updateRowUnitCode(item.id, val),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: _softSurfaceInputDecoration(
                  hintText: 'Kode unit / plat (opsional)',
                  borderRadius: 7,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _buildUnitInitialStatusPillToggle(
            itemId: item.id,
            globalIndex: globalIndex,
            isRented: isRented,
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 28,
            height: 28,
            child: IconButton(
              key: Key('bulk_import_delete_row_$globalIndex'),
              tooltip: 'Hapus Baris',
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              onPressed: () => _deleteRow(item.id),
              icon: const Icon(
                Icons.close_rounded,
                size: 16,
                color: Color(0xFF94A3B8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnitInitialStatusPillToggle({
    required String itemId,
    required int globalIndex,
    required bool isRented,
  }) {
    return Container(
      key: Key('bulk_import_unit_status_toggle_$globalIndex'),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key(
            isRented
                ? 'bulk_import_unit_status_ready_$globalIndex'
                : 'bulk_import_unit_status_rented_$globalIndex',
          ),
          onTap: () => _toggleRowInitialStatus(itemId),
          borderRadius: BorderRadius.circular(7),
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isRented
                  ? AppColors.warningLight
                  : AppColors.successLight,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              isRented ? 'Disewa' : 'Siap Sewa',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isRented
                    ? const Color(0xFF92400E)
                    : const Color(0xFF065F46),
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _softSurfaceInputDecoration({
    required String hintText,
    String? prefixText,
    String? suffixText,
    bool bordered = false,
    double borderRadius = 8,
  }) {
    final radius = BorderRadius.circular(borderRadius);
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(
        fontSize: 12.5,
        color: Color(0xFF94A3B8),
        fontWeight: FontWeight.w400,
      ),
      prefixText: prefixText,
      prefixStyle: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppColors.inkMuted,
      ),
      suffixText: suffixText,
      suffixStyle: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: AppColors.inkMuted,
      ),
      isDense: true,
      filled: bordered,
      fillColor: bordered ? AppColors.canvas : Colors.transparent,
      contentPadding: EdgeInsets.symmetric(
        horizontal: bordered ? 10 : 6,
        vertical: bordered ? 8 : 6,
      ),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: bordered ? AppColors.hairlineBorder : Colors.transparent,
          width: 1,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: bordered ? AppColors.hairlineBorder : Colors.transparent,
          width: 1,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: bordered ? AppColors.inkPrimary : AppColors.hairlineBorder,
          width: bordered ? 1.2 : 1,
        ),
      ),
    );
  }

  Widget _buildTabletSubmitCard({
    required int modelCount,
    required int unitCount,
  }) {
    final canSubmit = unitCount > 0 && !_isSubmitting;

    return Container(
      key: const Key('bulk_import_tablet_submit_card'),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$modelCount Model • $unitCount Unit Siap Diimpor',
              key: const Key('bulk_import_summary_text'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.inkSecondary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 14),
          SizedBox(
            height: 42,
            child: ElevatedButton(
              key: const Key('bulk_import_submit_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.inkPrimary,
                disabledBackgroundColor: const Color(0xFFCBD5E1),
                foregroundColor: Colors.white,
                disabledForegroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: canSubmit ? _submitBulkImport : null,
              child: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Impor Sekarang',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStickyBottomBar({
    required int modelCount,
    required int unitCount,
  }) {
    final canSubmit = unitCount > 0 && !_isSubmitting;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.canvas,
        border: Border(
          top: BorderSide(color: AppColors.hairlineBorder, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '$modelCount Model • $unitCount Unit Siap Diimpor',
                key: const Key('bulk_import_summary_text'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  key: const Key('bulk_import_submit_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.inkPrimary,
                    disabledBackgroundColor: const Color(0xFFCBD5E1),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: canSubmit ? _submitBulkImport : null,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Impor Sekarang',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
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

class _EditableDraftRow {
  final String groupKey;
  final BulkImportDraftItem item;

  const _EditableDraftRow({
    required this.groupKey,
    required this.item,
  });

  _EditableDraftRow copyWith({
    String? groupKey,
    BulkImportDraftItem? item,
  }) {
    return _EditableDraftRow(
      groupKey: groupKey ?? this.groupKey,
      item: item ?? this.item,
    );
  }
}

class _ThousandSeparatorInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digitsOnly = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    final parsed = int.tryParse(digitsOnly) ?? 0;
    final formatted = CurrencyFormatter.formatNumber(parsed);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double borderRadius;

  const _DashedBorderPainter({
    required this.color,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(borderRadius),
    );
    final path = Path()..addRRect(rrect);

    const dashWidth = 6.0;
    const dashSpace = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.borderRadius != borderRadius;
  }
}
