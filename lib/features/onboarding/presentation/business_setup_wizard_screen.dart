import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/catalog_helper.dart';
import '../../../shared/widgets/airy_settings_widgets.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';

class _NichePresetOption {
  final String id;
  final String backendPreset;
  final String label;
  final String description;
  final IconData icon;

  const _NichePresetOption({
    required this.id,
    required this.backendPreset,
    required this.label,
    required this.description,
    required this.icon,
  });
}

class BusinessSetupWizardScreen extends ConsumerStatefulWidget {
  const BusinessSetupWizardScreen({super.key});

  @override
  ConsumerState<BusinessSetupWizardScreen> createState() =>
      _BusinessSetupWizardScreenState();
}

class _BusinessSetupWizardScreenState
    extends ConsumerState<BusinessSetupWizardScreen> {
  // 0: Profil Toko, 1: Jenis Bisnis Rental
  int _currentStep = 0;

  final _nameController = TextEditingController();
  final _slugController = TextEditingController();
  final _whatsappController = TextEditingController();
  final _cityController = TextEditingController();
  final _scrollController = ScrollController();

  String _selectedPresetId = 'camera';
  bool _slugEditedManually = false;
  bool _isCatalogEnabled = true;

  Timer? _slugDebounce;
  int _slugCheckRequestId = 0;
  bool _isCheckingSlug = false;
  CatalogSlugCheckResult? _slugCheckResult;
  String? _slugCheckHint;
  String? _slugFieldError;
  String? _whatsappFieldError;

  bool _isSubmitting = false;
  int? _pendingBusinessId;
  String? _errorMessage;
  String? _boundUserId;

  static const List<_NichePresetOption> _nichePresets = [
    _NichePresetOption(
      id: 'iphone',
      backendPreset: 'electronics_console',
      label: 'iPhone & Smartphone',
      description: 'iPhone, Android, Powerbank • Tarif 12/24 Jam, KTP + WA',
      icon: Icons.smartphone_rounded,
    ),
    _NichePresetOption(
      id: 'console',
      backendPreset: 'electronics_console',
      label: 'Konsol Game (PS / Playbox)',
      description: 'PS5 & PS4, Playbox, Stick, TV • Tarif Jam/Harian, KTP',
      icon: Icons.sports_esports_outlined,
    ),
    _NichePresetOption(
      id: 'camera',
      backendPreset: 'camera_multimedia',
      label: 'Kamera & Multimedia',
      description: 'Body Kamera, Lensa, Drone, Audio • Harian, KTP + SIM',
      icon: Icons.photo_camera_outlined,
    ),
    _NichePresetOption(
      id: 'vehicle',
      backendPreset: 'vehicle',
      label: 'Kendaraan & Motor',
      description: 'Motor Matic, Mobil MPV, Helm • 12/24 Jam, KTP + SIM',
      icon: Icons.directions_car_outlined,
    ),
    _NichePresetOption(
      id: 'outdoor',
      backendPreset: 'outdoor_camping',
      label: 'Outdoor & Camping',
      description: 'Tenda, Carrier, Sleeping Bag • Per Malam, KTP',
      icon: Icons.terrain_outlined,
    ),
    _NichePresetOption(
      id: 'event',
      backendPreset: 'event_party',
      label: 'Alat Pesta & Event',
      description: 'Tenda, Kursi, Sound System • Per Event, KTP + DP',
      icon: Icons.celebration_outlined,
    ),
    _NichePresetOption(
      id: 'costume',
      backendPreset: 'fashion_costume',
      label: 'Pakaian & Kostum',
      description: 'Jas, Kebaya, Kostum Adat • Paket 3 Hari, KTP',
      icon: Icons.checkroom_outlined,
    ),
    _NichePresetOption(
      id: 'empty',
      backendPreset: 'blank',
      label: 'Mulai Kosongan',
      description: 'Atur kategori & tarif sendiri nanti di Inventaris',
      icon: Icons.add_box_outlined,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadDraft();
  }

  @override
  void dispose() {
    _slugDebounce?.cancel();
    _nameController.dispose();
    _slugController.dispose();
    _whatsappController.dispose();
    _cityController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _resetFormState() {
    _slugDebounce?.cancel();
    _slugCheckRequestId++;
    _nameController.clear();
    _slugController.clear();
    _whatsappController.clear();
    _cityController.clear();
    _currentStep = 0;
    _selectedPresetId = 'camera';
    _slugEditedManually = false;
    _isCatalogEnabled = true;
    _isCheckingSlug = false;
    _slugCheckResult = null;
    _slugCheckHint = null;
    _slugFieldError = null;
    _whatsappFieldError = null;
    _pendingBusinessId = null;
    _errorMessage = null;
  }

  Future<void> _loadDraft() async {
    final user = ref.read(authProvider).user;
    final currentUserId = user?['id']?.toString();

    if (_boundUserId != null && _boundUserId != currentUserId) {
      _resetFormState();
    }
    _boundUserId = currentUserId;

    final repo = ref.read(authRepositoryProvider);
    final draft = await repo.loadWizardDraft(userId: currentUserId);
    if (!mounted) return;

    setState(() {
      _currentStep = (draft['step'] as int? ?? 0).clamp(0, 1);
      final draftName = draft['name'] as String? ?? '';
      _nameController.text = draftName;
      _slugController.text = CatalogHelper.formatSlug(draftName);
      _whatsappController.text = draft['phone'] as String? ?? '';
      _cityController.text = draft['city'] as String? ?? '';
      final draftCats = draft['categories'] as List<dynamic>?;
      if (draftCats != null && draftCats.isNotEmpty) {
        final saved = draftCats.first.toString();
        final match = _nichePresets
            .where((p) => p.id == saved || p.backendPreset == saved)
            .firstOrNull;
        if (match != null) {
          _selectedPresetId = match.id;
        }
      }
      _pendingBusinessId = draft['pending_biz_id'] as int?;
    });
  }

  Future<void> _saveDraft() async {
    final user = ref.read(authProvider).user;
    final currentUserId = user?['id']?.toString();

    final repo = ref.read(authRepositoryProvider);
    await repo.saveWizardDraft(
      userId: currentUserId,
      step: _currentStep,
      name: _nameController.text.trim(),
      phone: _whatsappController.text.trim(),
      city: _cityController.text.trim(),
      branchStructure: 'single_location',
      categories: [_selectedPresetId],
      pendingBusinessId: _pendingBusinessId,
    );
  }

  String get _effectiveSlug {
    final raw = _slugController.text.trim();
    if (raw.isNotEmpty) return CatalogHelper.formatSlug(raw);
    return CatalogHelper.formatSlug(_nameController.text);
  }

  String get _displayPreviewUrl {
    final slug = _effectiveSlug.isEmpty ? 'toko-rental' : _effectiveSlug;
    final fromServer = _slugCheckResult?.available == true &&
            _slugCheckResult?.slug == slug
        ? _slugCheckResult?.previewUrl
        : null;
    final resolved = CatalogHelper.resolveCatalogUrl(fromServer, slug: slug)!;
    return CatalogHelper.displayUrlWithoutScheme(resolved);
  }

  void _scheduleSlugCheck(String rawSlug, {bool immediate = false}) {
    _slugDebounce?.cancel();
    final slug = CatalogHelper.formatSlug(rawSlug);
    if (slug.isEmpty) {
      _slugCheckRequestId++;
      setState(() {
        _isCheckingSlug = false;
        _slugCheckResult = null;
        _slugCheckHint = null;
      });
      return;
    }
    if (!CatalogHelper.isValidSlugFormat(slug)) {
      _slugCheckRequestId++;
      setState(() {
        _isCheckingSlug = false;
        _slugCheckResult = CatalogSlugCheckResult(
          available: false,
          slug: slug,
          reason:
              'Slug minimal 3 karakter (huruf kecil, angka, dan tanda hubung).',
        );
        _slugCheckHint = null;
      });
      return;
    }

    if (immediate) {
      _runSlugCheck(slug);
    } else {
      _slugDebounce = Timer(
        const Duration(milliseconds: 400),
        () => _runSlugCheck(slug),
      );
    }
  }

  Future<void> _runSlugCheck(String slug) async {
    final requestId = ++_slugCheckRequestId;
    if (!mounted) return;
    setState(() {
      _isCheckingSlug = true;
      _slugCheckHint = null;
    });

    try {
      final result = await ref
          .read(authRepositoryProvider)
          .checkCatalogSlug(slug);
      if (!mounted || requestId != _slugCheckRequestId) return;
      setState(() {
        _isCheckingSlug = false;
        _slugCheckResult = result;
        _slugCheckHint = null;
      });
    } catch (_) {
      if (!mounted || requestId != _slugCheckRequestId) return;
      setState(() {
        _isCheckingSlug = false;
        _slugCheckResult = null;
        _slugCheckHint =
            'Belum dapat memeriksa ketersediaan tautan saat ini. Anda tetap bisa melanjutkan.';
      });
    }
  }

  void _applySuggestedSlug(String suggestion) {
    final formatted = CatalogHelper.formatSlug(suggestion);
    setState(() {
      _slugEditedManually = true;
      _slugController.text = formatted;
      _slugController.selection = TextSelection.collapsed(
        offset: formatted.length,
      );
      _slugFieldError = null;
      _errorMessage = null;
    });
    _scheduleSlugCheck(formatted, immediate: true);
  }

  bool get _isNameValid => _nameController.text.trim().length >= 3;

  bool get _isWhatsappValid =>
      CatalogHelper.validateWhatsApp(_whatsappController.text, required: true) ==
      null;

  bool get _isStep1Valid => _isNameValid && _isWhatsappValid;

  _NichePresetOption get _selectedOption => _nichePresets.firstWhere(
    (p) => p.id == _selectedPresetId,
    orElse: () => _nichePresets[2],
  );

  void _nextStep() {
    setState(() {
      _errorMessage = null;
      _slugFieldError = null;
      _whatsappFieldError = null;
    });

    if (_currentStep == 0) {
      if (!_isNameValid) {
        setState(() {
          _errorMessage =
              'Nama toko / usaha wajib diisi (minimal 3 karakter).';
        });
        return;
      }
      final waError = CatalogHelper.validateWhatsApp(
        _whatsappController.text,
        required: true,
      );
      if (waError != null) {
        setState(() => _whatsappFieldError = waError);
        return;
      }
      final slug = _effectiveSlug;
      if (slug.isNotEmpty && !CatalogHelper.isValidSlugFormat(slug)) {
        setState(() {
          _slugFieldError =
              'Slug harus 3–40 karakter (huruf kecil, angka, tanda hubung).';
        });
        return;
      }
      setState(() => _currentStep = 1);
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _saveDraft();
      return;
    }

    _submitSetup();
  }

  void _prevStep() {
    if (_isSubmitting) return;
    setState(() => _errorMessage = null);
    if (_currentStep > 0) {
      setState(() => _currentStep = 0);
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _saveDraft();
    }
  }

  void _skipPresetAndFinish() {
    _submitSetup(overridePreset: 'blank', includeCategories: false);
  }

  Future<void> _submitSetup({
    String? overridePreset,
    bool includeCategories = true,
  }) async {
    if (_isSubmitting) return;
    final storeName = _nameController.text.trim();
    final phone = _whatsappController.text.trim();
    if (storeName.length < 3) {
      setState(() {
        _currentStep = 0;
        _errorMessage = 'Nama toko / usaha wajib diisi minimal 3 karakter.';
      });
      return;
    }
    final waError = CatalogHelper.validateWhatsApp(phone, required: true);
    if (waError != null) {
      setState(() {
        _currentStep = 0;
        _whatsappFieldError = waError;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _slugFieldError = null;
      _whatsappFieldError = null;
    });

    final city = _cityController.text.trim();
    final slug = _effectiveSlug;
    final normalizedWa = CatalogHelper.normalizeWhatsApp(phone) ?? phone;
    final backendPreset = overridePreset ?? _selectedOption.backendPreset;
    final categories =
        includeCategories && backendPreset != 'blank' ? [backendPreset] : null;

    final success = await ref
        .read(businessProvider.notifier)
        .registerNewBusiness(
          name: storeName,
          slug: slug.isNotEmpty ? slug : null,
          phone: phone,
          whatsappNumber: normalizedWa,
          isCatalogEnabled: _isCatalogEnabled,
          city: city.isNotEmpty ? city : null,
          nichePreset: backendPreset,
          branchStructure: 'single_location',
          initialBranchName: '$storeName Pusat',
          businessCategories: categories,
          pendingBusinessId: _pendingBusinessId,
        );

    if (!mounted) return;

    if (success) {
      final user = ref.read(authProvider).user;
      final currentUserId = user?['id']?.toString();
      final repo = ref.read(authRepositoryProvider);
      await repo.clearWizardDraft(userId: currentUserId);
      if (!mounted) return;
      _resetFormState();
      setState(() => _isSubmitting = false);

      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }
    } else {
      final bizState = ref.read(businessProvider);
      final fieldErrors = bizState.validationErrors;
      final slugErr = CatalogHelper.extractFieldErrorFromMap(
        fieldErrors,
        'slug',
      );
      final waErr = CatalogHelper.extractFieldErrorFromMap(
        fieldErrors,
        'whatsapp_number',
      );
      final err = bizState.error ?? 'Gagal mendaftarkan bisnis usaha.';
      setState(() {
        _isSubmitting = false;
        _slugFieldError = slugErr;
        _whatsappFieldError = waErr;
        if (slugErr != null || waErr != null) {
          _currentStep = 0;
          _errorMessage = null;
        } else {
          _errorMessage = err;
        }
      });
    }
  }

  Widget _buildTopHeader(bool canPop) {
    final progress = _currentStep == 0 ? 0.5 : 1.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Column(
        children: [
          SizedBox(
            height: 34,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (canPop && _currentStep == 0)
                  IconButton(
                    key: const Key('wizard_close_button'),
                    onPressed: _isSubmitting
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.inkMuted,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    tooltip: 'Tutup',
                  )
                else
                  const SizedBox(width: 34),
                if (_currentStep == 0 && !canPop)
                  IconButton(
                    key: const Key('wizard_logout_button'),
                    onPressed: _isSubmitting
                        ? null
                        : () => ref.read(authProvider.notifier).logout(),
                    icon: const Icon(
                      Icons.logout_rounded,
                      size: 20,
                      color: AppColors.inkMuted,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    tooltip: 'Keluar Akun',
                  )
                else if (_currentStep == 1)
                  TextButton(
                    key: const Key('wizard_skip_button'),
                    onPressed: _isSubmitting ? null : _skipPresetAndFinish,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.inkMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Lewati',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 34),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 4,
              width: double.infinity,
              color: AppColors.borderSubtle,
              child: LayoutBuilder(
                builder: (context, constraints) => Align(
                  alignment: Alignment.centerLeft,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    width: constraints.maxWidth * progress,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFieldLabel(
    String label, {
    bool required = false,
    bool optional = false,
  }) {
    return Text.rich(
      TextSpan(
        text: label,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: AppColors.inkMuted,
        ),
        children: [
          if (required)
            const TextSpan(
              text: ' *',
              style: TextStyle(
                color: Color(0xFFB91C1C),
                fontWeight: FontWeight.w700,
              ),
            ),
          if (optional)
            const TextSpan(
              text: ' (Opsional)',
              style: TextStyle(
                color: AppColors.inkMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSlugStatusWidget() {
    if (_isCheckingSlug) {
      return const Padding(
        padding: EdgeInsets.only(top: 6),
        child: Row(
          children: [
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: AppColors.accent,
              ),
            ),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Memeriksa ketersediaan tautan...',
                style: TextStyle(fontSize: 11.5, color: AppColors.inkMuted),
              ),
            ),
          ],
        ),
      );
    }

    if (_slugCheckHint != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: AppColors.inkMuted,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _slugCheckHint!,
                key: const Key('wizard_slug_status_hint'),
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color: AppColors.inkMuted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final result = _slugCheckResult;
    if (result == null) return const SizedBox.shrink();

    if (result.available) {
      return const Padding(
        padding: EdgeInsets.only(top: 6),
        child: Row(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: 14,
              color: AppColors.success,
            ),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Tautan tersedia',
                key: Key('wizard_slug_status_available'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.warning_amber_rounded,
                  size: 14,
                  color: AppColors.warning,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  result.reason ?? 'Tautan tidak tersedia.',
                  key: const Key('wizard_slug_status_unavailable'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          if (result.suggestion != null) ...[
            const SizedBox(height: 6),
            InkWell(
              key: const Key('wizard_slug_suggestion_chip'),
              onTap: _isSubmitting
                  ? null
                  : () => _applySuggestedSlug(result.suggestion!),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.accentBorder),
                ),
                child: Text(
                  'Pakai: ${result.suggestion}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStep1StoreProfile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Ceritakan tentang toko rental Anda.',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            height: 1.18,
            letterSpacing: -0.75,
            color: AppColors.inkPrimary,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Info ini dipakai untuk header aplikasi, struk WhatsApp, dan tautan katalog sewa Anda.',
          style: TextStyle(
            fontSize: 15.5,
            height: 1.48,
            color: AppColors.inkMuted,
          ),
        ),
        const SizedBox(height: 20),
        _buildFieldLabel('Nama Toko / Usaha', required: true),
        const SizedBox(height: 6),
        TextField(
          key: const Key('wizard_business_name_input'),
          controller: _nameController,
          enabled: !_isSubmitting,
          textInputAction: TextInputAction.next,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
            color: AppColors.inkPrimary,
          ),
          decoration: airyInputDecoration(
            hintText: 'Contoh: Lensa Nusantara Jember',
            enabled: !_isSubmitting,
            prefixIcon: const Icon(
              Icons.storefront_outlined,
              size: 20,
              color: AppColors.inkMuted,
            ),
          ),
          onChanged: (value) {
            setState(() {
              if (_errorMessage != null) _errorMessage = null;
              if (!_slugEditedManually) {
                final formatted = CatalogHelper.formatSlug(value);
                _slugController.text = formatted;
                _slugFieldError = null;
              }
            });
            if (!_slugEditedManually) {
              _scheduleSlugCheck(_slugController.text);
            }
            _saveDraft();
          },
        ),
        const SizedBox(height: 6),
        Text.rich(
          key: const Key('wizard_catalog_slug_preview'),
          TextSpan(
            text: 'Katalog: ',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.inkMuted,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            children: [
              TextSpan(
                text: _displayPreviewUrl,
                style: const TextStyle(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _buildFieldLabel('Tautan Katalog Toko', optional: true),
        const SizedBox(height: 6),
        TextField(
          key: const Key('wizard_slug_input'),
          controller: _slugController,
          enabled: !_isSubmitting,
          textInputAction: TextInputAction.next,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: AppColors.inkPrimary,
          ),
          decoration: airyInputDecoration(
            hintText: 'nama-toko-anda',
            errorText: _slugFieldError,
            enabled: !_isSubmitting,
            prefixIcon: const Icon(
              Icons.link_rounded,
              size: 19,
              color: AppColors.inkMuted,
            ),
          ),
          onChanged: (value) {
            setState(() {
              _slugEditedManually = value.trim().isNotEmpty;
              _slugFieldError = null;
              if (_errorMessage != null) _errorMessage = null;
            });
            _scheduleSlugCheck(value);
          },
        ),
        _buildSlugStatusWidget(),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.hairlineBorder),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Aktifkan Katalog Web Publik sekarang',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Pelanggan bisa melihat daftar unit & pesan lewat WhatsApp; bisa dimatikan kapan saja.',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              airySwitch(
                key: const Key('wizard_catalog_enabled_switch'),
                value: _isCatalogEnabled,
                onChanged: _isSubmitting
                    ? null
                    : (val) => setState(() => _isCatalogEnabled = val),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _buildFieldLabel('Nomor WhatsApp Toko', required: true),
        const SizedBox(height: 6),
        TextField(
          key: const Key('wizard_whatsapp_input'),
          controller: _whatsappController,
          enabled: !_isSubmitting,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
            color: AppColors.inkPrimary,
          ),
          decoration: airyInputDecoration(
            hintText: 'Contoh: 0812-3456-7890',
            errorText: _whatsappFieldError,
            enabled: !_isSubmitting,
            prefixIcon: const Icon(
              Icons.chat_outlined,
              size: 20,
              color: AppColors.inkMuted,
            ),
          ),
          onChanged: (_) {
            setState(() {
              _whatsappFieldError = null;
              if (_errorMessage != null) _errorMessage = null;
            });
            _saveDraft();
          },
        ),
        const SizedBox(height: 6),
        const Text(
          'Langsung terpasang di struk digital WA & tujuan booking katalog.',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: AppColors.inkMuted,
          ),
        ),
        const SizedBox(height: 18),
        _buildFieldLabel('Kota / Area', optional: true),
        const SizedBox(height: 6),
        TextField(
          key: const Key('wizard_city_input'),
          controller: _cityController,
          enabled: !_isSubmitting,
          textInputAction: TextInputAction.done,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
            color: AppColors.inkPrimary,
          ),
          decoration: airyInputDecoration(
            hintText: 'Contoh: Jember, Jawa Timur',
            enabled: !_isSubmitting,
            prefixIcon: const Icon(
              Icons.location_on_outlined,
              size: 20,
              color: AppColors.inkMuted,
            ),
          ),
          onChanged: (_) => _saveDraft(),
          onSubmitted: (_) {
            if (_isStep1Valid) _nextStep();
          },
        ),
        const SizedBox(height: 6),
        const Text(
          'Info lokasi singkat di struk & halaman katalog.',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: AppColors.inkMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildNicheCard(_NichePresetOption preset) {
    final isSelected = _selectedPresetId == preset.id;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('wizard_preset_${preset.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: _isSubmitting
            ? null
            : () {
                setState(() => _selectedPresetId = preset.id);
                _saveDraft();
              },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.accentSoft : AppColors.canvas,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? AppColors.accent : AppColors.hairlineBorder,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isSelected
                      ? const Color(0xFFDBEAFE)
                      : AppColors.surface,
                ),
                child: Icon(
                  preset.icon,
                  size: 20,
                  color: isSelected ? AppColors.accent : AppColors.inkSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.label,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preset.description,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isSelected ? AppColors.accent : AppColors.canvas,
                  border: Border.all(
                    color: isSelected
                        ? AppColors.accent
                        : AppColors.hairlineBorder,
                    width: 1.5,
                  ),
                ),
                child: isSelected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: AppColors.canvas,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAutoSetupBullet(String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '•',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.accent,
            height: 1.4,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 12,
              height: 1.4,
              color: AppColors.inkSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStep2NichePreset() {
    final storeName = _nameController.text.trim().isEmpty
        ? 'Nama Toko Rental'
        : _nameController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Jenis bisnis rental apa yang Anda jalankan?',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            height: 1.18,
            letterSpacing: -0.75,
            color: AppColors.inkPrimary,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Pilih satu niche untuk menyiapkan kategori awal, default durasi, dan jaminan. Bisa diubah nanti.',
          style: TextStyle(
            fontSize: 15,
            height: 1.48,
            color: AppColors.inkMuted,
          ),
        ),
        const SizedBox(height: 18),
        for (int i = 0; i < _nichePresets.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _buildNicheCard(_nichePresets[i]),
        ],
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.verified_outlined,
                    size: 16,
                    color: Color(0xFF047857),
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Otomatis disiapkan saat klik Selesai',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildAutoSetupBullet(
                'Cabang utama "$storeName Pusat" (WA & Kota terpasang)',
              ),
              const SizedBox(height: 4),
              _buildAutoSetupBullet(
                'Kategori awal & default durasi sesuai niche terpilih',
              ),
              const SizedBox(height: 4),
              _buildAutoSetupBullet(
                'Aturan aman: Jaminan KTP, denda standar, Tunai & Transfer aktif',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBottomDock() {
    final isStep1 = _currentStep == 0;
    final canProceed = !_isSubmitting && (!isStep1 || _isStep1Valid);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.canvas,
        border: Border(
          top: BorderSide(color: AppColors.borderSubtle, width: 1),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Row(
              children: [
                if (!isStep1) ...[
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      key: const Key('wizard_back_button'),
                      onPressed: _isSubmitting ? null : _prevStep,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.inkPrimary,
                        backgroundColor: AppColors.canvas,
                        side: const BorderSide(color: AppColors.hairlineBorder),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.chevron_left_rounded, size: 18),
                          SizedBox(width: 4),
                          Text(
                            'Kembali',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      key: Key(
                        isStep1 ? 'wizard_next_button' : 'wizard_finish_button',
                      ),
                      onPressed: canProceed ? _nextStep : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.inkPrimary,
                        foregroundColor: AppColors.canvas,
                        disabledBackgroundColor: AppColors.hairlineBorder,
                        disabledForegroundColor: AppColors.inkSecondary,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.canvas,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    isStep1 ? 'Lanjut' : 'Selesai',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  isStep1
                                      ? Icons.chevron_right_rounded
                                      : Icons.check_rounded,
                                  size: 18,
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (previous, next) {
      final prevId = previous?.user?['id']?.toString();
      final nextId = next.user?['id']?.toString();
      if (prevId != nextId) {
        _resetFormState();
        _loadDraft();
      }
    });

    final canPop = Navigator.of(context).canPop();

    return PopScope(
      canPop: _currentStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentStep > 0) {
          _prevStep();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: AppColors.canvas,
          body: SafeArea(
            child: Column(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: _buildTopHeader(canPop),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_errorMessage != null)
                              Container(
                                key: const Key('wizard_error_banner'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                margin: const EdgeInsets.only(bottom: 16),
                                decoration: BoxDecoration(
                                  color: AppColors.dangerLight,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFFECACA),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      color: AppColors.danger,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 10),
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
                            if (_currentStep == 0)
                              _buildStep1StoreProfile()
                            else
                              _buildStep2NichePreset(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                _buildBottomDock(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
