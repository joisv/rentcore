import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/catalog_helper.dart';
import '../../../core/utils/legal_links.dart';
import '../../../shared/widgets/airy_settings_widgets.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';

class WebCatalogSettingsScreen extends ConsumerStatefulWidget {
  final Future<bool> Function(Uri uri)? urlLauncher;
  final Future<void> Function(String text)? shareHandler;

  const WebCatalogSettingsScreen({
    super.key,
    this.urlLauncher,
    this.shareHandler,
  });

  @override
  ConsumerState<WebCatalogSettingsScreen> createState() =>
      _WebCatalogSettingsScreenState();
}

class _WebCatalogSettingsScreenState
    extends ConsumerState<WebCatalogSettingsScreen> {
  final _slugController = TextEditingController();
  final _whatsappController = TextEditingController();
  final _bioController = TextEditingController();

  bool _isCatalogEnabled = false;
  bool _savedIsCatalogEnabled = false;
  String _savedSlug = '';
  int? _boundBusinessId;

  Timer? _slugDebounce;
  int _slugCheckRequestId = 0;
  bool _isCheckingSlug = false;
  CatalogSlugCheckResult? _slugCheckResult;
  String? _slugCheckHint;

  bool _isSaving = false;
  String? _slugFieldError;
  String? _whatsappFieldError;
  String? _bioFieldError;

  @override
  void initState() {
    super.initState();
    _syncFromBusiness(ref.read(businessProvider));
  }

  @override
  void dispose() {
    _slugDebounce?.cancel();
    _slugController.dispose();
    _whatsappController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  void _syncFromBusiness(BusinessState bState) {
    final bizId = bState.activeBusinessId;
    if (_boundBusinessId == bizId && _boundBusinessId != null) return;
    _boundBusinessId = bizId;
    _slugDebounce?.cancel();
    _slugCheckRequestId++;
    _savedSlug = bState.activeBusinessSlug ?? '';
    _savedIsCatalogEnabled = bState.isCatalogEnabled;
    _slugController.text = _savedSlug;
    _whatsappController.text = bState.whatsappNumber ?? '';
    _bioController.text = bState.catalogBio ?? '';
    _isCatalogEnabled = bState.isCatalogEnabled;
    _isCheckingSlug = false;
    _slugCheckResult = null;
    _slugCheckHint = null;
    _slugFieldError = null;
    _whatsappFieldError = null;
    _bioFieldError = null;
  }

  String _resolvedPreviewUrl(BusinessState bState) {
    final typedSlug = CatalogHelper.formatSlug(_slugController.text);
    if (typedSlug.isEmpty || typedSlug == _savedSlug) {
      return bState.catalogUrl ??
          CatalogHelper.buildFallbackUrl(
            _savedSlug.isNotEmpty ? _savedSlug : 'toko-rental',
          );
    }
    if (_slugCheckResult?.available == true &&
        _slugCheckResult?.slug == typedSlug &&
        _slugCheckResult?.previewUrl != null) {
      return _slugCheckResult!.previewUrl!;
    }
    return CatalogHelper.buildFallbackUrl(typedSlug);
  }

  void _scheduleSlugCheck(String rawSlug, {bool immediate = false}) {
    _slugDebounce?.cancel();
    final slug = CatalogHelper.formatSlug(rawSlug);
    if (slug.isEmpty || slug == _savedSlug) {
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
              'Slug harus 3–40 karakter (huruf kecil, angka, tanda hubung).',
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
    final bizId = ref.read(businessProvider).activeBusinessId;
    if (!mounted) return;
    setState(() {
      _isCheckingSlug = true;
      _slugCheckHint = null;
    });

    try {
      final result = await ref
          .read(authRepositoryProvider)
          .checkCatalogSlug(slug, businessId: bizId);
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
            'Belum dapat memeriksa ketersediaan tautan saat ini. Tetap bisa disimpan.';
      });
    }
  }

  void _applySuggestedSlug(String suggestion) {
    final formatted = CatalogHelper.formatSlug(suggestion);
    setState(() {
      _slugController.text = formatted;
      _slugController.selection = TextSelection.collapsed(
        offset: formatted.length,
      );
      _slugFieldError = null;
    });
    _scheduleSlugCheck(formatted, immediate: true);
  }

  Future<void> _copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Tautan katalog berhasil disalin.'),
          backgroundColor: AppColors.inkPrimary,
        ),
      );
  }

  Future<void> _openPreview(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await LegalLinks.openExternal(
      context,
      uri,
      launcher: widget.urlLauncher,
    );
  }

  Future<void> _shareLink(String storeName, String url) async {
    final label = storeName.trim().isEmpty ? 'toko kami' : storeName.trim();
    final message = 'Lihat katalog unit sewa $label di $url';
    try {
      if (widget.shareHandler != null) {
        await widget.shareHandler!(message);
      } else {
        await SharePlus.instance.share(ShareParams(text: message));
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: message));
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Pesan tautan katalog disalin ke clipboard.'),
            backgroundColor: AppColors.inkPrimary,
          ),
        );
    }
  }

  Future<bool> _confirmActiveSlugChange() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('catalog_slug_change_dialog'),
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
        ),
        title: const Text(
          'Ubah Tautan Katalog?',
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            color: AppColors.inkPrimary,
          ),
        ),
        content: const Text(
          'Tautan katalog lama tidak akan bisa dibuka lagi setelah diubah.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.45,
            color: AppColors.inkSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Batal',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.inkMuted,
              ),
            ),
          ),
          ElevatedButton(
            key: const Key('catalog_confirm_slug_change_button'),
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.inkPrimary,
              foregroundColor: AppColors.canvas,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
            ),
            child: const Text(
              'Tetap Ubah',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _saveSettings() async {
    if (_isSaving) return;
    final bState = ref.read(businessProvider);
    final bizId =
        bState.activeBusinessId ?? parseEntityIntId(bState.currentBusiness?['id']);
    if (bizId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bisnis rental aktif tidak ditemukan.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final formattedSlug = CatalogHelper.formatSlug(_slugController.text);
    final slugChanged = formattedSlug != _savedSlug;
    final rawWa = _whatsappController.text.trim();
    final bio = _bioController.text.trim();

    String? slugErr;
    if (formattedSlug.isEmpty || !CatalogHelper.isValidSlugFormat(formattedSlug)) {
      slugErr = 'Slug harus 3–40 karakter (huruf kecil, angka, tanda hubung).';
    }
    final waErr = CatalogHelper.validateWhatsApp(rawWa, required: false);

    if (slugErr != null || waErr != null) {
      setState(() {
        _slugFieldError = slugErr;
        _whatsappFieldError = waErr;
      });
      return;
    }

    // Link-break guard when changing slug of a currently active public catalog
    if (_savedIsCatalogEnabled && slugChanged) {
      final confirmed = await _confirmActiveSlugChange();
      if (!confirmed || !mounted) return;
    }

    setState(() {
      _isSaving = true;
      _slugFieldError = null;
      _whatsappFieldError = null;
      _bioFieldError = null;
    });

    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final normalizedWa = rawWa.isEmpty
        ? null
        : (CatalogHelper.normalizeWhatsApp(rawWa) ?? rawWa);
    final payload = <String, dynamic>{
      'is_catalog_enabled': _isCatalogEnabled,
      'whatsapp_number': normalizedWa,
      'catalog_bio': bio.isEmpty ? null : bio,
      if (slugChanged) 'slug': formattedSlug,
    };

    try {
      final repo = ref.read(authRepositoryProvider);
      final updatedBiz = await repo.updateBusiness(bizId, payload);
      final returnedSlug =
          (updatedBiz['slug']?.toString().trim().isNotEmpty == true)
              ? updatedBiz['slug'].toString().trim()
              : formattedSlug;
      final resolvedUrl = CatalogHelper.resolveCatalogUrl(
        updatedBiz['catalog_url']?.toString(),
        slug: returnedSlug,
      );
      final mergedFields = <String, dynamic>{
        ...payload,
        ...updatedBiz,
        'slug': returnedSlug,
        'catalog_url': resolvedUrl,
        'is_catalog_enabled': updatedBiz.containsKey('is_catalog_enabled')
            ? updatedBiz['is_catalog_enabled'] == true
            : _isCatalogEnabled,
        'whatsapp_number': updatedBiz.containsKey('whatsapp_number')
            ? updatedBiz['whatsapp_number']
            : normalizedWa,
        'catalog_bio': updatedBiz.containsKey('catalog_bio')
            ? updatedBiz['catalog_bio']
            : (bio.isEmpty ? null : bio),
      };

      await container
          .read(businessProvider.notifier)
          .updateActiveBusinessProfile(bizId, mergedFields);
      container
          .read(authProvider.notifier)
          .syncUpdatedBusiness(bizId, mergedFields);

      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _savedSlug = returnedSlug;
        _savedIsCatalogEnabled = mergedFields['is_catalog_enabled'] == true;
        _slugController.text = returnedSlug;
        _whatsappController.text =
            mergedFields['whatsapp_number']?.toString() ?? '';
        _bioController.text = mergedFields['catalog_bio']?.toString() ?? '';
        _slugCheckResult = null;
        _slugCheckHint = null;
      });
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Pengaturan Katalog Web berhasil disimpan.'),
            backgroundColor: AppColors.success,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      final slugServerErr = CatalogHelper.extractFieldError(e, 'slug');
      final waServerErr = CatalogHelper.extractFieldError(e, 'whatsapp_number');
      final bioServerErr = CatalogHelper.extractFieldError(e, 'catalog_bio');
      setState(() {
        _isSaving = false;
        _slugFieldError = slugServerErr;
        _whatsappFieldError = waServerErr;
        _bioFieldError = bioServerErr;
      });
      if (slugServerErr == null && waServerErr == null && bioServerErr == null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(ApiClient.extractErrorMessage(e)),
              backgroundColor: AppColors.danger,
            ),
          );
      }
    }
  }

  Widget _buildStatusCard({
    required bool isActive,
    required String url,
    required String storeName,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Status Katalog Web',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkPrimary,
                  ),
                ),
              ),
              Container(
                key: const Key('catalog_status_badge'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isActive
                      ? AppColors.successLight
                      : AppColors.borderSubtle,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isActive ? 'Aktif' : 'Nonaktif',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isActive ? AppColors.success : AppColors.inkMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.hairlineBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.public_outlined,
                  size: 16,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    url,
                    key: const Key('catalog_preview_url_text'),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accent,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('catalog_copy_link_button'),
                onPressed: () => _copyLink(url),
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Salin Link'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.inkPrimary,
                  backgroundColor: AppColors.canvas,
                  side: const BorderSide(color: AppColors.hairlineBorder),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('catalog_open_preview_button'),
                onPressed: () => _openPreview(url),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text('Buka Pratinjau'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.inkPrimary,
                  backgroundColor: AppColors.canvas,
                  side: const BorderSide(color: AppColors.hairlineBorder),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('catalog_share_button'),
                onPressed: () => _shareLink(storeName, url),
                icon: const Icon(Icons.share_outlined, size: 15),
                label: const Text('Bagikan'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.inkPrimary,
                  backgroundColor: AppColors.canvas,
                  side: const BorderSide(color: AppColors.hairlineBorder),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSlugStatus() {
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
        child: Text(
          _slugCheckHint!,
          key: const Key('catalog_slug_status_hint'),
          style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted),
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
                key: Key('catalog_slug_status_available'),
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
          Text(
            result.reason ?? 'Tautan tidak tersedia.',
            key: const Key('catalog_slug_status_unavailable'),
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: AppColors.warning,
            ),
          ),
          if (result.suggestion != null) ...[
            const SizedBox(height: 6),
            InkWell(
              key: const Key('catalog_slug_suggestion_chip'),
              onTap: _isSaving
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

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final bState = ref.watch(businessProvider);
    _syncFromBusiness(bState);

    final canEdit = bState.canEditCatalog(user: authState.user);
    final currentUrl = _resolvedPreviewUrl(bState);
    final storeName = bState.resolvedStoreName;
    final showMissingWaWarning =
        _isCatalogEnabled && _whatsappController.text.trim().isEmpty;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const RentCoreAppBar(title: 'Kelola Katalog Web'),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!canEdit) ...[
                    Container(
                      key: const Key('catalog_readonly_notice'),
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.hairlineBorder),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 18,
                            color: AppColors.inkPrimary,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Anda hanya dapat melihat dan membagikan tautan katalog. Perubahan hanya dapat dilakukan oleh Owner atau Admin lintas cabang.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: AppColors.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  _buildStatusCard(
                    isActive: canEdit ? _isCatalogEnabled : bState.isCatalogEnabled,
                    url: currentUrl,
                    storeName: storeName,
                  ),
                  if (canEdit) ...[
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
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
                                  'Tampilkan Katalog Publik',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Izinkan pelanggan membuka tautan katalog dan melihat unit siap sewa.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.35,
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          airySwitch(
                            key: const Key('catalog_enabled_switch'),
                            value: _isCatalogEnabled,
                            onChanged: _isSaving
                                ? null
                                : (val) =>
                                    setState(() => _isCatalogEnabled = val),
                          ),
                        ],
                      ),
                    ),
                    if (showMissingWaWarning) ...[
                      const SizedBox(height: 10),
                      Container(
                        key: const Key('catalog_missing_wa_warning'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warningLight,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.warning.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: AppColors.warning,
                              ),
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Tambahkan nomor WhatsApp agar tombol Pesan via WhatsApp muncul di katalog.',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.warning,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    airyFieldLabel('Tautan Toko (Slug)'),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('catalog_slug_input'),
                      controller: _slugController,
                      enabled: !_isSaving,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkPrimary,
                      ),
                      decoration: airyInputDecoration(
                        hintText: 'nama-toko-anda',
                        errorText: _slugFieldError,
                        enabled: !_isSaving,
                      ).copyWith(
                        prefixText: CatalogHelper.displayBasePrefix,
                        prefixStyle: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.inkMuted,
                        ),
                      ),
                      onChanged: (val) {
                        setState(() => _slugFieldError = null);
                        _scheduleSlugCheck(val);
                      },
                    ),
                    _buildSlugStatus(),
                    const SizedBox(height: 18),
                    airyFieldLabel('Nomor WhatsApp Toko'),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('catalog_whatsapp_input'),
                      controller: _whatsappController,
                      enabled: !_isSaving,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkPrimary,
                      ),
                      decoration: airyInputDecoration(
                        hintText: 'Contoh: 0812-3456-7890',
                        errorText: _whatsappFieldError,
                        enabled: !_isSaving,
                        prefixIcon: const Icon(
                          Icons.chat_outlined,
                          size: 19,
                          color: AppColors.inkMuted,
                        ),
                      ),
                      onChanged: (_) => setState(() => _whatsappFieldError = null),
                    ),
                    const SizedBox(height: 18),
                    airyFieldLabel('Bio / Info Singkat'),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('catalog_bio_input'),
                      controller: _bioController,
                      enabled: !_isSaving,
                      maxLines: 3,
                      maxLength: 280,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkPrimary,
                      ),
                      decoration: airyInputDecoration(
                        hintText:
                            'Contoh: Buka 08.00–21.00 WIB. Syarat sewa KTP/SIM, tersedia layanan antar area kota.',
                        errorText: _bioFieldError,
                        enabled: !_isSaving,
                      ),
                      onChanged: (_) => setState(() => _bioFieldError = null),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: canEdit
          ? airyStickyFooter(
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: airyPrimaryCta(
                    buttonKey: const Key('catalog_save_button'),
                    label: 'Simpan Pengaturan Katalog',
                    isLoading: _isSaving,
                    onPressed: _isSaving ? null : _saveSettings,
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
