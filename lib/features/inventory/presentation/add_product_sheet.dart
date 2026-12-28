import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/branch_target_dropdown.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../auth/providers/business_provider.dart';
import '../providers/asset_provider.dart';

class AddProductSheet extends ConsumerStatefulWidget {
  final VoidCallback onSuccess;
  final Map<String, dynamic>? initialProduct;
  final bool isFullPage;

  const AddProductSheet({
    super.key,
    required this.onSuccess,
    this.initialProduct,
    this.isFullPage = false,
  });

  /// Opens Tambah/Edit Model & Tarif Sewa as a standalone full page on tablet
  /// and a full-height modal bottom sheet on mobile.
  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required VoidCallback onSuccess,
    Map<String, dynamic>? initialProduct,
  }) {
    if (context.isTablet) {
      return Navigator.of(context, rootNavigator: true)
          .push<Map<String, dynamic>>(
        MaterialPageRoute<Map<String, dynamic>>(
          builder: (_) => AddProductSheet(
            onSuccess: onSuccess,
            initialProduct: initialProduct,
            isFullPage: true,
          ),
        ),
      );
    }
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (_) => AddProductSheet(
        onSuccess: onSuccess,
        initialProduct: initialProduct,
      ),
    );
  }

  @override
  ConsumerState<AddProductSheet> createState() => _AddProductSheetState();
}

class _RateItem {
  String unit;
  final TextEditingController valueController;
  final TextEditingController priceController;

  _RateItem({
    this.unit = 'day',
    String value = '1',
    String price = '',
  })  : valueController = TextEditingController(text: value),
        priceController = TextEditingController(text: price);

  void dispose() {
    valueController.dispose();
    priceController.dispose();
  }
}

class _AddProductSheetState extends ConsumerState<AddProductSheet> {
  final _formKey = GlobalKey<FormState>();

  bool get _isEditing => widget.initialProduct != null;

  int? _selectedBranchId;
  int? _selectedCategoryId;
  final _brandController = TextEditingController();
  final _nameController = TextEditingController();
  final _colorController = TextEditingController();
  final _storageController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _accessoriesController = TextEditingController();
  final _hourlyLateFeeController = TextEditingController();
  bool _hasSerialNumber = true;
  bool _requiresFrpCheck = false;
  bool _isAddon = false;
  bool _isLoading = false;
  String? _submitError;

  XFile? _pickedImageFile;
  Uint8List? _pickedImageBytes;
  String? _existingImageUrl;
  bool _removeImage = false;

  final List<_RateItem> _rates = [];

  @override
  void initState() {
    super.initState();
    final p = widget.initialProduct;
    if (p != null) {
      _selectedCategoryId = p['category_id'] as int? ?? p['category']?['id'] as int?;
      _brandController.text = p['brand']?.toString() ?? '';
      _nameController.text = p['name']?.toString() ?? '';
      _colorController.text = p['color']?.toString() ?? '';
      _storageController.text = p['storage_capacity']?.toString() ?? '';
      _descriptionController.text = p['description']?.toString() ?? '';
      final rawHourlyLateFee = p['late_fee_per_hour'] ?? p['hourly_late_fee'];
      if (rawHourlyLateFee != null && rawHourlyLateFee.toString().trim().isNotEmpty) {
        final parsed = double.tryParse(rawHourlyLateFee.toString());
        _hourlyLateFeeController.text =
            parsed != null ? parsed.toInt().toString() : rawHourlyLateFee.toString();
      }
      _hasSerialNumber = p['has_serial_number'] != false;
      _requiresFrpCheck = p['requires_frp_check'] == true;
      _isAddon = p['is_addon'] == true || p['is_addon'] == 1;
      _existingImageUrl = ApiConstants.resolveMediaUrl(
        (p['image_url'] ??
                p['image'] ??
                p['photo_url'] ??
                p['thumbnail'] ??
                p['image_path'])
            ?.toString(),
      );

      final acc = p['standard_accessories'];
      if (acc is List) {
        _accessoriesController.text = acc.join(', ');
      } else if (acc != null) {
        _accessoriesController.text = acc.toString();
      }

      final tiers = p['pricing_tiers'] as List?;
      if (tiers != null && tiers.isNotEmpty) {
        for (final t in tiers) {
          if (t is Map<String, dynamic>) {
            final pr = t['price'];
            final rawPrice = pr?.toString().trim() ?? '';
            _rates.add(_RateItem(
              unit: t['duration_unit']?.toString() ?? 'day',
              value: (t['duration_value'] ?? 1).toString(),
              price: rawPrice.isNotEmpty
                  ? CurrencyFormatter.parse(pr).round().toString()
                  : '',
            ));
          }
        }
      }
    }

    if (_rates.isEmpty) {
      // Default initial rate: 1 Hari
      _rates.add(_RateItem(unit: 'day', value: '1', price: ''));
    }
  }

  @override
  void dispose() {
    _brandController.dispose();
    _nameController.dispose();
    _colorController.dispose();
    _storageController.dispose();
    _descriptionController.dispose();
    _accessoriesController.dispose();
    _hourlyLateFeeController.dispose();
    for (final r in _rates) {
      r.dispose();
    }
    super.dispose();
  }

  void _addRateRow() {
    setState(() {
      final nextValue = _rates.isEmpty ? '1' : (_rates.length == 1 ? '3' : (_rates.length == 2 ? '7' : '1'));
      final nextUnit = _rates.length >= 2 ? 'week' : 'day';
      _rates.add(_RateItem(unit: nextUnit, value: nextValue, price: ''));
    });
  }

  void _addPresetRate(String unit, int value) {
    final exists = _rates.any((r) => r.unit == unit && r.valueController.text.trim() == value.toString());
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Paket $value ${_formatUnitName(unit)} sudah ada di daftar!'),
          duration: const Duration(seconds: 1),
          backgroundColor: AppColors.obsidian,
        ),
      );
      return;
    }
    setState(() {
      _rates.add(_RateItem(
        unit: unit,
        value: value.toString(),
        price: '',
      ));
    });
  }

  String _formatUnitName(String unit) {
    switch (unit) {
      case 'hour':
        return 'Jam';
      case 'day':
        return 'Hari';
      case 'week':
        return 'Minggu';
      case 'month':
        return 'Bulan';
      default:
        return unit;
    }
  }

  Widget _buildPresetChip(String label, String unit, int value) {
    final isAlreadyAdded = _rates.any((r) => r.unit == unit && r.valueController.text.trim() == value.toString());
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        label: Text(
          isAlreadyAdded ? '$label (Ada)' : label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: isAlreadyAdded ? const Color(0xFF047857) : const Color(0xFF1E293B),
          ),
        ),
        backgroundColor: isAlreadyAdded ? const Color(0xFFECFDF5) : Colors.white,
        side: BorderSide(
          color: isAlreadyAdded ? const Color(0xFFA7F3D0) : const Color(0xFFCBD5E1),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        onPressed: isAlreadyAdded ? null : () => _addPresetRate(unit, value),
      ),
    );
  }

  void _removeRateRow(int index) {
    if (_rates.length > 1) {
      setState(() {
        _rates[index].dispose();
        _rates.removeAt(index);
      });
    }
  }

  void _showQuickAddCategoryDialog() {
    var catNameText = '';
    bool isSubmitting = false;
    String? localError;

    showDialog(
      context: context,
      barrierDismissible: !isSubmitting,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            title: const Text('Kategori Baru', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  autofocus: true,
                  enabled: !isSubmitting,
                  onChanged: (v) => catNameText = v,
                  decoration: InputDecoration(
                    hintText: 'Misal: Drone & Gimbal / Audio',
                    filled: true,
                    fillColor: AppColors.surfaceMuted,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                  ),
                ),
                if (localError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.danger),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            localError!,
                            style: const TextStyle(color: AppColors.danger, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.obsidian,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(88, 40),
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final name = catNameText.trim();
                        if (name.isEmpty) {
                          setDialogState(() => localError = 'Nama kategori wajib diisi.');
                          return;
                        }

                        setDialogState(() {
                          isSubmitting = true;
                          localError = null;
                        });

                        final messenger = ScaffoldMessenger.of(context);
                        final container = ProviderScope.containerOf(
                          context,
                          listen: false,
                        );
                        try {
                          final repo = container.read(assetRepositoryProvider);
                          final res = await repo.createCategory({'name': name});
                          final newId = int.tryParse(res['id']?.toString() ?? '');

                          final _ = await container.refresh(
                            categoriesProvider.future,
                          );

                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                          }

                          if (mounted && newId != null) {
                            setState(() {
                              _selectedCategoryId = newId;
                            });
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('Kategori "$name" berhasil ditambahkan!'),
                                backgroundColor: AppColors.success,
                              ),
                            );
                          }
                        } catch (e) {
                          String errorMsg = 'Gagal membuat kategori.';
                          if (e.toString().contains('403') || e.toString().contains('FORBIDDEN')) {
                            errorMsg = 'Hanya Owner bisnis atau Admin yang berwenang membuat kategori.';
                          } else if (e.toString().contains('422')) {
                            errorMsg = 'Nama kategori "$name" sudah digunakan.';
                          } else {
                            errorMsg = 'Gagal membuat kategori: $e';
                          }

                          if (ctx.mounted) {
                            setDialogState(() {
                              isSubmitting = false;
                              localError = errorMsg;
                            });
                          }
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );
  }

  bool _isStorageRelevant(List<dynamic> categories) {
    if (_storageController.text.trim().isNotEmpty) return true;
    if (_selectedCategoryId != null) {
      final cat = categories.where((c) => c['id'] == _selectedCategoryId).firstOrNull;
      if (cat != null) {
        final name = (cat['name'] ?? '').toString().toLowerCase();
        final slug = (cat['slug'] ?? '').toString().toLowerCase();
        final combined = '$name $slug';
        if (combined.contains('phone') ||
            combined.contains('tablet') ||
            combined.contains('ipad') ||
            combined.contains('laptop') ||
            combined.contains('komputer') ||
            combined.contains('pc') ||
            combined.contains('gadget')) {
          return true;
        }
        if (combined.contains('tenda') ||
            combined.contains('kursi') ||
            combined.contains('meja') ||
            combined.contains('mobil') ||
            combined.contains('motor') ||
            combined.contains('alat') ||
            combined.contains('perkakas') ||
            combined.contains('kamera') ||
            combined.contains('drone')) {
          return false;
        }
      }
    }
    final bizCats = ref.read(businessProvider).activeBusinessCategories;
    if (bizCats.isEmpty) return true;
    return bizCats.contains('electronics') || bizCats.contains('other');
  }

  bool _isFrpRelevant(List<dynamic> categories) {
    if (_requiresFrpCheck) return true;
    if (_selectedCategoryId != null) {
      final cat = categories.where((c) => c['id'] == _selectedCategoryId).firstOrNull;
      if (cat != null) {
        final name = (cat['name'] ?? '').toString().toLowerCase();
        final slug = (cat['slug'] ?? '').toString().toLowerCase();
        final combined = '$name $slug';
        if (combined.contains('phone') ||
            combined.contains('tablet') ||
            combined.contains('ipad') ||
            combined.contains('apple') ||
            combined.contains('iphone') ||
            combined.contains('android')) {
          return true;
        }
        if (combined.contains('tenda') ||
            combined.contains('kursi') ||
            combined.contains('meja') ||
            combined.contains('mobil') ||
            combined.contains('motor') ||
            combined.contains('alat') ||
            combined.contains('perkakas') ||
            combined.contains('kamera') ||
            combined.contains('lensa')) {
          return false;
        }
      }
    }
    final bizCats = ref.read(businessProvider).activeBusinessCategories;
    if (bizCats.isEmpty) return true;
    return bizCats.contains('electronics') || bizCats.contains('other');
  }

  Future<void> _submitProduct() async {
    if (!_formKey.currentState!.validate()) return;
    final bizState = ref.read(businessProvider);
    final needsBranchPicker =
        !_isEditing &&
        bizState.isConsolidated &&
        bizState.activeBranches.isNotEmpty;
    final effectiveBranchId = needsBranchPicker
        ? _selectedBranchId
        : bizState.activeBranchId;
    if (needsBranchPicker && effectiveBranchId == null) {
      setState(() => _submitError = 'Pilih cabang tujuan terlebih dahulu!');
      return;
    }
    if (_selectedCategoryId == null) {
      setState(() => _submitError = 'Pilih kategori produk terlebih dahulu!');
      return;
    }

    // Validate rate cards
    final formattedRates = <Map<String, dynamic>>[];
    for (int i = 0; i < _rates.length; i++) {
      final r = _rates[i];
      final val = int.tryParse(r.valueController.text.trim());
      final price = CurrencyFormatter.parse(r.priceController.text.trim());

      if (val == null || val <= 0) {
        setState(() => _submitError = 'Durasi pada paket #${i + 1} tidak valid!');
        return;
      }
      if (price <= 0) {
        setState(() => _submitError = 'Harga sewa pada paket #${i + 1} wajib diisi!');
        return;
      }

      formattedRates.add({
        'duration_unit': r.unit,
        'duration_value': val,
        'price': price,
      });
    }

    if (formattedRates.isEmpty) {
      setState(() => _submitError = 'Tambahkan minimal 1 paket tarif sewa!');
      return;
    }

    // Split accessories
    final accessories = _accessoriesController.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    setState(() {
      _isLoading = true;
      _submitError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    try {
      final repo = container.read(assetRepositoryProvider);
      Map<String, dynamic> resultModel;

      if (_pickedImageBytes != null || _removeImage) {
        final rawModelLateFee = _hourlyLateFeeController.text.trim();
        final double? parsedModelLateFee = rawModelLateFee.isNotEmpty
            ? CurrencyFormatter.parse(rawModelLateFee)
            : null;
        final formMap = <String, dynamic>{
          'branch_id': ?effectiveBranchId,
          'category_id': _selectedCategoryId,
          'brand': _brandController.text.trim(),
          'name': _nameController.text.trim(),
          if (_descriptionController.text.trim().isNotEmpty)
            'description': _descriptionController.text.trim(),
          if (_colorController.text.trim().isNotEmpty)
            'color': _colorController.text.trim(),
          if (_storageController.text.trim().isNotEmpty)
            'storage_capacity': _storageController.text.trim(),
          'has_serial_number': _hasSerialNumber ? 1 : 0,
          'requires_frp_check': _requiresFrpCheck ? 1 : 0,
          'is_addon': _isAddon ? 1 : 0,
          if (parsedModelLateFee != null) ...{
            'hourly_late_fee': parsedModelLateFee,
            'late_fee_per_hour': parsedModelLateFee,
          } else if (_isEditing) ...{
            'hourly_late_fee': '',
            'late_fee_per_hour': '',
          },
          if (_isEditing) '_method': 'PUT',
          if (_removeImage) 'remove_image': 1,
        };
        for (int i = 0; i < accessories.length; i++) {
          formMap['standard_accessories[$i]'] = accessories[i];
        }
        for (int i = 0; i < formattedRates.length; i++) {
          final r = formattedRates[i];
          formMap['rates[$i][duration_unit]'] = r['duration_unit'];
          formMap['rates[$i][duration_value]'] = r['duration_value'];
          formMap['rates[$i][price]'] = r['price'];
        }
        if (_pickedImageBytes != null && _pickedImageFile != null) {
          formMap['image'] = MultipartFile.fromBytes(
            _pickedImageBytes!,
            filename: _pickedImageFile!.name,
          );
        }
        final formData = FormData.fromMap(formMap);
        resultModel = _isEditing
            ? await repo.updateProductMultipart(
                widget.initialProduct!['id'] as int,
                formData,
              )
            : await repo.createProductMultipart(formData);
      } else {
        final rawModelLateFee = _hourlyLateFeeController.text.trim();
        final double? parsedModelLateFee = rawModelLateFee.isNotEmpty
            ? CurrencyFormatter.parse(rawModelLateFee)
            : null;
        final payload = <String, dynamic>{
          'branch_id': ?effectiveBranchId,
          'category_id': _selectedCategoryId,
          'brand': _brandController.text.trim(),
          'name': _nameController.text.trim(),
          if (_descriptionController.text.trim().isNotEmpty)
            'description': _descriptionController.text.trim(),
          if (_colorController.text.trim().isNotEmpty)
            'color': _colorController.text.trim(),
          if (_storageController.text.trim().isNotEmpty)
            'storage_capacity': _storageController.text.trim(),
          if (accessories.isNotEmpty || _isEditing)
            'standard_accessories': accessories,
          'has_serial_number': _hasSerialNumber,
          'requires_frp_check': _requiresFrpCheck,
          'is_addon': _isAddon,
          if (parsedModelLateFee != null || _isEditing) ...{
            'hourly_late_fee': parsedModelLateFee,
            'late_fee_per_hour': parsedModelLateFee,
          },
          'rates': formattedRates,
        };
        resultModel = _isEditing
            ? await repo.updateProduct(
                widget.initialProduct!['id'] as int,
                payload,
              )
            : await repo.createProduct(payload);
      }

      // Refresh catalog providers
      container.invalidate(categoriesProvider);
      container.invalidate(allCatalogModelsProvider);
      container.invalidate(catalogModelsProvider);
      container.invalidate(productsProvider);
      container.invalidate(inventoryListProvider);

      if (mounted) {
        widget.onSuccess();
        Navigator.pop(context, resultModel);
        messenger.showSnackBar(
          SnackBar(content: Text(_isEditing ? 'Katalog berhasil diperbarui!' : 'Produk baru berhasil didaftarkan!')),
        );
      }
    } catch (e) {
      if (mounted) {
        final message = ApiClient.extractErrorMessage(
          e,
          fallback:
              'Gagal ${_isEditing ? "memperbarui" : "mendaftarkan"} produk.',
        );
        setState(() {
          _isLoading = false;
          _submitError = message;
        });
      }
    }
  }

  Future<void> _pickModelImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      const maxBytes = 5 * 1024 * 1024; // 5MB (matches Laravel max:5120)
      if (bytes.length > maxBytes) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Ukuran foto melebihi batas 5MB. Pilih foto yang lebih kecil.'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }

      final ext = picked.name.split('.').last.toLowerCase();
      if (!['jpg', 'jpeg', 'png', 'webp', 'gif'].contains(ext)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Format file tidak didukung. Pilih gambar JPG, PNG, atau WEBP.'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }

      if (mounted) {
        setState(() {
          _pickedImageFile = picked;
          _pickedImageBytes = bytes;
          _removeImage = false;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memilih foto: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  void _showImageSourceSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: Color(0xFF0F172A)),
                title: const Text('Pilih dari Galeri', style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickModelImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined, color: Color(0xFF0F172A)),
                title: const Text('Ambil Foto dengan Kamera', style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickModelImage(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModelPhotoPicker() {
    final hasPicked = _pickedImageBytes != null;
    final hasExisting = !hasPicked &&
        !_removeImage &&
        _existingImageUrl != null &&
        _existingImageUrl!.trim().isNotEmpty;
    final hasPreview = hasPicked || hasExisting;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Foto Model Perangkat (Opsional)',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
        ),
        const SizedBox(height: 6),
        if (hasPreview)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: hasPicked
                      ? Image.memory(
                          _pickedImageBytes!,
                          width: 72,
                          height: 72,
                          fit: BoxFit.cover,
                        )
                      : Image.network(
                          _existingImageUrl!,
                          width: 72,
                          height: 72,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 72,
                            height: 72,
                            color: const Color(0xFFF1F5F9),
                            child: const Icon(Icons.broken_image_outlined, color: Color(0xFF94A3B8)),
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasPicked ? (_pickedImageFile?.name ?? 'Foto terpilih') : 'Foto model tersimpan',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            key: const Key('model_photo_change_button'),
                            onPressed: _showImageSourceSheet,
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              side: const BorderSide(color: Color(0xFFCBD5E1)),
                              foregroundColor: const Color(0xFF0F172A),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 14),
                            label: const Text('Ganti', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                          OutlinedButton.icon(
                            key: const Key('model_photo_remove_button'),
                            onPressed: () {
                              setState(() {
                                _pickedImageFile = null;
                                _pickedImageBytes = null;
                                _removeImage = true;
                              });
                            },
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              side: const BorderSide(color: Color(0xFFFECDD3)),
                              foregroundColor: const Color(0xFFE11D48),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.delete_outline_rounded, size: 14),
                            label: const Text('Hapus', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else ...[
          if (_removeImage &&
              _existingImageUrl != null &&
              _existingImageUrl!.trim().isNotEmpty)
            Container(
              key: const Key('model_photo_removed_notice'),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Foto akan dihapus setelah Anda menekan Simpan.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('model_photo_undo_remove_button'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF2563EB),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => setState(() => _removeImage = false),
                    child: const Text(
                      'Urungkan',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          InkWell(
            key: const Key('model_photo_picker_box'),
            onTap: _showImageSourceSheet,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_a_photo_outlined, size: 28, color: Color(0xFF475569)),
                  SizedBox(height: 8),
                  Text(
                    'Pilih atau Ambil Foto Model',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'JPG, PNG, WEBP • Maks. 5 MB',
                    style: TextStyle(
                      fontSize: 11,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  InputDecoration _inputDecoration({
    String? hintText,
    Widget? prefixIcon,
    BoxConstraints? prefixIconConstraints,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8), fontWeight: FontWeight.normal),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      prefixIcon: prefixIcon,
      prefixIconConstraints: prefixIconConstraints,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0), width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF0F172A), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFF43F5E), width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFF43F5E), width: 1.5),
      ),
    );
  }

  Widget _buildSectionCard({
    Key? key,
    required String kicker,
    Widget? trailing,
    required List<Widget> children,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.only(bottom: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  kicker,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: AppColors.inkMuted,
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }

  Widget _buildBrandField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Merk / Brand *',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E293B),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: _brandController,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1E293B),
          ),
          decoration: _inputDecoration(
            hintText: 'Misal: Sony, Apple, Bosch, Honda, Yamaha',
          ),
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null,
        ),
      ],
    );
  }

  Widget _buildColorField({String hint = 'Hitam / Silver / Merah / Hijau'}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Warna (Opsional)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF334155),
          ),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _colorController,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1E293B),
          ),
          decoration: _inputDecoration(hintText: hint),
        ),
      ],
    );
  }

  Widget _buildStorageField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Kapasitas / RAM (Opsional)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF334155),
          ),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _storageController,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1E293B),
          ),
          decoration: _inputDecoration(hintText: '512GB / 16GB RAM'),
        ),
      ],
    );
  }

  List<Widget> _buildIdentityFields({
    required bool isWide,
    required bool needsBranchPicker,
    required List<Map<String, dynamic>> branches,
    required AsyncValue<List<Map<String, dynamic>>> categoriesAsync,
    required bool isStorageApplicable,
  }) {
    return [
      if (needsBranchPicker) ...[
        BranchTargetDropdown(
          dropdownKey: const Key('add_product_branch_dropdown'),
          label: 'Cabang Tujuan *',
          hintText: 'Pilih Cabang Tujuan...',
          branches: branches,
          selectedBranchId: _selectedBranchId,
          onChanged: (val) => setState(() {
            _selectedBranchId = val;
            _submitError = null;
          }),
          validator: (val) =>
              val == null ? 'Pilih cabang tujuan terlebih dahulu.' : null,
        ),
        const SizedBox(height: 12),
      ],
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Expanded(
            child: Text(
              'Kategori Perangkat *',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
          InkWell(
            onTap: _showQuickAddCategoryDialog,
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: 15, color: Color(0xFF2563EB)),
                  SizedBox(width: 3),
                  Text(
                    'Kategori Baru',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      categoriesAsync.when(
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => Text(
          'Gagal memuat kategori: $e',
          style: const TextStyle(color: AppColors.danger, fontSize: 12),
        ),
        data: (cats) {
          return DropdownButtonFormField<int>(
            // ignore: deprecated_member_use
            value: cats.any((c) => c['id'] == _selectedCategoryId)
                ? _selectedCategoryId
                : null,
            isExpanded: true,
            decoration: _inputDecoration(),
            hint: const Text(
              'Pilih Kategori (Elektronik, Kamera, Alat, Kendaraan, Tenda...)',
              style: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
            ),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Color(0xFF64748B),
            ),
            items: cats.map((c) {
              return DropdownMenuItem<int>(
                value: c['id'] as int,
                child: Text(
                  c['name'] ?? '',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1E293B),
                  ),
                ),
              );
            }).toList(),
            onChanged: (val) {
              setState(() {
                _selectedCategoryId = val;
                if (val != null) {
                  final selected = cats.firstWhere(
                    (x) => x['id'] == val,
                    orElse: () => const <String, dynamic>{},
                  );
                  final slug = (selected['slug'] ?? '').toString().toLowerCase();
                  final name = (selected['name'] ?? '').toString().toLowerCase();
                  final combined = '$slug $name';
                  if (combined.contains('phone') ||
                      combined.contains('tablet') ||
                      combined.contains('ipad') ||
                      combined.contains('iphone')) {
                    _requiresFrpCheck = true;
                  } else if (!_isEditing) {
                    _requiresFrpCheck = false;
                  }
                }
              });
            },
            validator: (v) => v == null ? 'Kategori wajib dipilih' : null,
          );
        },
      ),
      const SizedBox(height: 12),
      if (isWide) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _buildBrandField()),
            const SizedBox(width: 12),
            Expanded(child: _buildColorField(hint: 'Hitam / Silver')),
          ],
        ),
        const SizedBox(height: 12),
        if (isStorageApplicable) ...[
          _buildStorageField(),
          const SizedBox(height: 12),
        ],
      ] else ...[
        _buildBrandField(),
        const SizedBox(height: 12),
      ],
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Jenis / Model Barang *',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E293B),
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: _nameController,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1E293B),
            ),
            decoration: _inputDecoration(
              hintText:
                  'Contoh: Kamera Sony A7 III, Motor Vario, atau Tenda Camping',
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Nama model wajib' : null,
          ),
        ],
      ),
      const SizedBox(height: 12),
      _buildModelPhotoPicker(),
      const SizedBox(height: 12),
      if (!isWide) ...[
        if (isStorageApplicable)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildColorField(hint: 'Hitam / Silver / Merah')),
              const SizedBox(width: 10),
              Expanded(child: _buildStorageField()),
            ],
          )
        else
          _buildColorField(),
        const SizedBox(height: 12),
      ],
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Deskripsi Singkat & Spesifikasi',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _descriptionController,
            maxLines: 2,
            style: const TextStyle(fontSize: 13, color: Color(0xFF1E293B)),
            decoration: _inputDecoration(
              hintText:
                  'Spesifikasi ringkas, dimensi, kapasitas beban, input/output...',
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Kelengkapan Standar Bawaan',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'Pisahkan dengan koma: Tas, Kabel, Helm, atau Kelengkapan Standar',
            style: TextStyle(
              fontSize: 11,
              color: Color(0xFF94A3B8),
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _accessoriesController,
            style: const TextStyle(fontSize: 13, color: Color(0xFF1E293B)),
            decoration: _inputDecoration(
              hintText: 'Contoh: Tas, Kabel, Helm, atau Kelengkapan Standar',
            ),
          ),
        ],
      ),
    ];
  }

  Widget _buildToggleCard({
    required bool isWide,
    required Widget title,
    required String description,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isWide ? AppColors.surface : Colors.white,
        borderRadius: BorderRadius.circular(isWide ? 12 : 10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: isWide
            ? null
            : const [
                BoxShadow(
                  color: Color(0x06000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                const SizedBox(height: 3),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF64748B),
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: isWide ? AppColors.accent : const Color(0xFF0F172A),
            inactiveThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xFFE2E8F0),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildProtectionToggles({
    required bool isWide,
    required bool isFrpApplicable,
  }) {
    return [
      _buildToggleCard(
        isWide: isWide,
        title: const Text(
          'Memiliki Serial Number Fisik (SN)',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        description:
            'Nonaktifkan jika barang disewakan tanpa identitas serial unik per unit (misal: kabel, tenda, perlengkapan panggung).',
        value: _hasSerialNumber,
        onChanged: (val) => setState(() => _hasSerialNumber = val),
      ),
      const SizedBox(height: 10),
      if (isFrpApplicable) ...[
        _buildToggleCard(
          isWide: isWide,
          title: Row(
            children: [
              const Flexible(
                child: Text(
                  'Wajib Cek Akun (iCloud / FRP)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'Penting',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
          description:
              'Wajibkan kasir verifikasi pelepasan akun iCloud/Google saat unit dikembalikan.',
          value: _requiresFrpCheck,
          onChanged: (val) => setState(() => _requiresFrpCheck = val),
        ),
        const SizedBox(height: 10),
      ],
      _buildToggleCard(
        isWide: isWide,
        title: const Text(
          'Tandai sebagai Aksesoris Tambahan',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        description:
            'Power bank, tripod, charger, dll. yang dapat disewa berdampingan dengan unit utama.',
        value: _isAddon,
        onChanged: (val) => setState(() => _isAddon = val),
      ),
    ];
  }

  List<Widget> _buildRatesAndLateFee({required bool isWide}) {
    return [
      if (!isWide) ...[
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.sell_outlined,
                size: 20,
                color: Color(0xFF0F172A),
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Paket Tarif Sewa *',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Tentukan harga sewa per jam, hari, minggu, atau bulan. Minimal 1 paket wajib aktif.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
      ] else ...[
        const Text(
          'Tentukan harga sewa per jam, hari, minggu, atau bulan. Minimal 1 paket wajib aktif.',
          style: TextStyle(fontSize: 11.5, color: AppColors.inkMuted),
        ),
        const SizedBox(height: 12),
      ],
      Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2, right: 2),
        child: Row(
          children: [
            const Expanded(
              flex: 6,
              child: Text(
                'Paket / Durasi',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF475569),
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              flex: 6,
              child: Text(
                'Harga Sewa (Rp)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF475569),
                ),
              ),
            ),
            if (_rates.length > 1) const SizedBox(width: 36),
          ],
        ),
      ),
      ..._rates.asMap().entries.map((entry) {
        final idx = entry.key;
        final rate = entry.value;

        return Padding(
          key: Key('rate_tier_row_$idx'),
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 6,
                child: Row(
                  children: [
                    SizedBox(
                      width: 52,
                      child: TextField(
                        key: Key('rate_tier_duration_$idx'),
                        controller: rate.valueController,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          color: Color(0xFF0F172A),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: InputDecoration(
                          hintText: '1',
                          hintStyle: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontWeight: FontWeight.normal,
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 12,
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
                              width: 1.5,
                            ),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: Key('rate_tier_unit_$idx'),
                        // ignore: deprecated_member_use
                        value: rate.unit,
                        isExpanded: true,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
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
                              width: 1.5,
                            ),
                          ),
                        ),
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: Color(0xFF64748B),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'day', child: Text('Hari')),
                          DropdownMenuItem(value: 'hour', child: Text('Jam')),
                          DropdownMenuItem(value: 'week', child: Text('Minggu')),
                          DropdownMenuItem(value: 'month', child: Text('Bulan')),
                        ],
                        onChanged: (val) {
                          if (val != null) setState(() => rate.unit = val);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 6,
                child: TextField(
                  key: Key('rate_tier_price_$idx'),
                  controller: rate.priceController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    prefixIcon: const Padding(
                      padding: EdgeInsets.only(left: 12, right: 6),
                      child: Text(
                        'Rp',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF64748B),
                          fontSize: 13,
                        ),
                      ),
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 0,
                      minHeight: 0,
                    ),
                    hintText: '200000',
                    hintStyle: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF94A3B8),
                      fontWeight: FontWeight.normal,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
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
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
              if (_rates.length > 1) ...[
                const SizedBox(width: 4),
                SizedBox(
                  width: 32,
                  height: 36,
                  child: IconButton(
                    key: Key('rate_tier_delete_$idx'),
                    tooltip: 'Hapus Paket',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => _removeRateRow(idx),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      }),
      const SizedBox(height: 4),
      if (!isWide) ...[
        const Text(
          'Pintasan Tambah Cepat Paket Populer:',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E293B),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildPresetChip('1 Hari', 'day', 1),
              _buildPresetChip('3 Hari', 'day', 3),
              _buildPresetChip('1 Minggu', 'week', 1),
              _buildPresetChip('1 Bulan', 'month', 1),
              _buildPresetChip('12 Jam', 'hour', 12),
              _buildPresetChip('6 Jam', 'hour', 6),
            ],
          ),
        ),
      ] else
        Wrap(
          spacing: 0,
          runSpacing: 6,
          children: [
            _buildPresetChip('1 Hari', 'day', 1),
            _buildPresetChip('3 Hari', 'day', 3),
            _buildPresetChip('1 Minggu', 'week', 1),
            _buildPresetChip('1 Bulan', 'month', 1),
            _buildPresetChip('12 Jam', 'hour', 12),
            _buildPresetChip('6 Jam', 'hour', 6),
          ],
        ),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor:
              isWide ? const Color(0xFF1D4ED8) : const Color(0xFF0F172A),
          backgroundColor: isWide ? AppColors.accentSoft : Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
          side: BorderSide(
            color: isWide ? AppColors.accentBorder : const Color(0xFF0F172A),
            width: isWide ? 1 : 1.5,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
        label: const Text(
          '+ Tambah Paket Tarif Baru (Kustom)',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        onPressed: _addRateRow,
      ),
      const SizedBox(height: 20),
      Builder(
        builder: (context) {
          final biz = ref.watch(businessProvider).activeBusiness;
          final defaultType = biz?['late_fee_default_type']?.toString() ?? 'fixed';
          final defaultBizRate = double.tryParse(
                (biz?['late_fee_default_rate'] ??
                        biz?['default_hourly_late_fee'])
                    ?.toString() ??
                    '',
              ) ??
              0.0;
          final storeDefaultSuffix = defaultBizRate > 0
              ? (defaultType == 'percent_daily'
                  ? ' (Default toko: ${defaultBizRate % 1 == 0 ? defaultBizRate.toInt() : defaultBizRate}% tarif harian/jam)'
                  : ' (Default toko: ${CurrencyFormatter.format(defaultBizRate)}/jam)')
              : '';
          final helperText =
              'Berlaku untuk semua paket sewa model ini. Kosongkan untuk memakai tarif default toko.$storeDefaultSuffix';

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Denda Keterlambatan / Jam',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Opsional',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('model_hourly_late_fee_input'),
                controller: _hourlyLateFeeController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: InputDecoration(
                  hintText: defaultBizRate > 0
                      ? defaultBizRate.toInt().toString()
                      : 'Misal: 25000',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF94A3B8),
                    fontWeight: FontWeight.normal,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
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
                      width: 1.5,
                    ),
                  ),
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(left: 14, right: 8),
                    child: Text(
                      'Rp',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                        fontSize: 13,
                      ),
                    ),
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 0,
                    minHeight: 0,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                helperText,
                key: const Key('model_hourly_late_fee_helper'),
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF64748B),
                  height: 1.35,
                ),
              ),
            ],
          );
        },
      ),
    ];
  }

  Widget _buildSubmitErrorBanner() {
    if (_submitError == null) return const SizedBox.shrink();
    return Container(
      key: const Key('add_product_inline_error_banner'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.dangerLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.35)),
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
              _submitError!,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.danger,
                height: 1.35,
              ),
            ),
          ),
          InkWell(
            onTap: () => setState(() => _submitError = null),
            child: const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton() {
    return SizedBox(
      height: 48,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
        onPressed: _isLoading ? null : _submitProduct,
        child: _isLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : Text(
                _isEditing
                    ? 'Simpan Perubahan Katalog'
                    : 'Simpan Produk & Tarif ke Katalog',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
      ),
    );
  }

  Widget _buildTabletSummaryCard(List<dynamic> cats) {
    final selectedCat = cats.whereType<Map>().where(
      (c) => c['id'] == _selectedCategoryId,
    ).firstOrNull;
    final categoryLabel = selectedCat?['name']?.toString().trim() ?? 'Kategori';

    return Container(
      key: const Key('add_product_tablet_summary_card'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([_nameController, _brandController]),
            builder: (context, _) {
              final modelName = _nameController.text.trim();
              final brandName = _brandController.text.trim();
              return Column(
                children: [
                  _buildSummaryRow(
                    'Model',
                    modelName.isNotEmpty ? modelName : 'Model Baru',
                  ),
                  const SizedBox(height: 12),
                  _buildSummaryRow(
                    'Kategori & Brand',
                    '$categoryLabel • ${brandName.isNotEmpty ? brandName : 'Umum'}',
                  ),
                  const SizedBox(height: 12),
                  _buildSummaryRow(
                    'Paket Tarif Aktif',
                    '${_rates.length} paket',
                    tabular: true,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          _buildSubmitErrorBanner(),
          _buildSubmitButton(),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool tabular = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.inkPrimary,
              fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final bizState = ref.watch(businessProvider);
    final branches = bizState.activeBranches;
    final needsBranchPicker =
        !_isEditing && bizState.isConsolidated && branches.isNotEmpty;
    final cats = categoriesAsync.asData?.value ?? const [];
    final isStorageApplicable = _isStorageRelevant(cats);
    final isFrpApplicable = _isFrpRelevant(cats);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isWide = context.isWide;

    final body = isWide
        ? SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(28, 24, 28, bottomInset + 48),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Stitch Contextual Page Header
                      Container(
                        key: const Key('add_product_tablet_header'),
                        padding: const EdgeInsets.only(bottom: 20),
                        margin: const EdgeInsets.only(bottom: 24),
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: Color(0xFFF1F5F9)),
                          ),
                        ),
                        child: Row(
                          children: [
                            InkWell(
                              key: const Key('add_product_sheet_close_button'),
                              onTap: () => Navigator.pop(context),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: AppColors.canvas,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppColors.hairlineBorder,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.arrow_back_rounded,
                                  size: 18,
                                  color: AppColors.inkPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _isEditing
                                        ? 'Edit Model & Tarif Sewa'
                                        : 'Tambah Model & Tarif Sewa',
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.inkPrimary,
                                      letterSpacing: -0.4,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _isEditing
                                        ? 'Perbarui informasi katalog & konfigurasi paket harga sewa.'
                                        : 'Buat model barang baru beserta paket tarif sewa untuk katalog Inventaris.',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: AppColors.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            OutlinedButton(
                              key: const Key(
                                'add_product_tablet_cancel_button',
                              ),
                              onPressed: () => Navigator.pop(context),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.inkSecondary,
                                backgroundColor: AppColors.canvas,
                                minimumSize: const Size(0, 42),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                ),
                                side: const BorderSide(
                                  color: AppColors.hairlineBorder,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Batal',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Stitch 2-Column Full-Page Form Grid (1.25fr : 1fr)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildSectionCard(
                                  key: const Key(
                                    'add_product_tablet_info_card',
                                  ),
                                  kicker: '1. INFORMASI DASAR',
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.accentSoft,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: AppColors.accentBorder,
                                      ),
                                    ),
                                    child: const Text(
                                      'Wajib Diisi',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF1D4ED8),
                                      ),
                                    ),
                                  ),
                                  children: _buildIdentityFields(
                                    isWide: true,
                                    needsBranchPicker: needsBranchPicker,
                                    branches: branches,
                                    categoriesAsync: categoriesAsync,
                                    isStorageApplicable: isStorageApplicable,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                _buildSectionCard(
                                  key: const Key(
                                    'add_product_tablet_protection_card',
                                  ),
                                  kicker: '2. PROTEKSI & TIPE UNIT',
                                  children: _buildProtectionToggles(
                                    isWide: true,
                                    isFrpApplicable: isFrpApplicable,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildSectionCard(
                                  key: const Key(
                                    'add_product_tablet_rates_card',
                                  ),
                                  kicker: '3. PAKET TARIF SEWA *',
                                  children: _buildRatesAndLateFee(isWide: true),
                                ),
                                const SizedBox(height: 20),
                                _buildTabletSummaryCard(cats),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        : LayoutBuilder(
            builder: (context, constraints) {
              final viewportHeight = constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : MediaQuery.sizeOf(context).height;
              return Container(
                height: viewportHeight,
                color: Colors.white,
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Full-Screen Clean Header with Drag Handle (mobile sheet) or Back Button (full page)
                      Container(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          widget.isFullPage ? 14 : 10,
                          16,
                          14,
                        ),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(
                            bottom: BorderSide(
                              color: Color(0xFFF1F5F9),
                              width: 1,
                            ),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!widget.isFullPage)
                              Center(
                                child: Container(
                                  width: 36,
                                  height: 4,
                                  margin: const EdgeInsets.only(bottom: 12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFCBD5E1),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _isEditing
                                            ? 'Edit Model & Tarif Sewa'
                                            : 'Tambah Model & Tarif Sewa',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 18,
                                          color: Color(0xFF0F172A),
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        _isEditing
                                            ? 'Perbarui informasi katalog & konfigurasi paket harga'
                                            : 'Katalog produk baru & konfigurasi paket harga sewa',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                InkWell(
                                  key: const Key(
                                    'add_product_sheet_close_button',
                                  ),
                                  onTap: () => Navigator.pop(context),
                                  borderRadius: BorderRadius.circular(16),
                                  child: Container(
                                    width: 32,
                                    height: 32,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFF1F5F9),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Container(
                          color: Colors.white,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      '1. IDENTITAS UNIT',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.8,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFF1F2),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        '* Wajib diisi',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFF43F5E),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                ..._buildIdentityFields(
                                  isWide: false,
                                  needsBranchPicker: needsBranchPicker,
                                  branches: branches,
                                  categoriesAsync: categoriesAsync,
                                  isStorageApplicable: isStorageApplicable,
                                ),
                                const SizedBox(height: 20),
                                const Text(
                                  '2. PROTEKSI & TIPE UNIT',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                ..._buildProtectionToggles(
                                  isWide: false,
                                  isFrpApplicable: isFrpApplicable,
                                ),
                                const SizedBox(height: 20),
                                ..._buildRatesAndLateFee(isWide: false),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Container(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          12,
                          20,
                          bottomInset > 0 ? bottomInset + 12 : 16,
                        ),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(
                            top: BorderSide(
                              color: Color(0xFFF1F5F9),
                              width: 1,
                            ),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSubmitErrorBanner(),
                            _buildSubmitButton(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );

    if (widget.isFullPage) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(child: body),
      );
    }
    return Container(color: AppColors.canvas, child: body);
  }
}
