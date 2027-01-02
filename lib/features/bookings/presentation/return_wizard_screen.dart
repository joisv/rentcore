import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../core/utils/collateral_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/idempotency_helper.dart';
import '../../auth/providers/business_provider.dart';
import '../../cashier/utils/shift_recovery_helper.dart';
import '../data/booking_repository.dart';
import '../domain/return_late_fee_calculator.dart';
import '../providers/booking_provider.dart';
import '../../payments/models/payment_context.dart';
import '../../payments/presentation/payment_page.dart';
import 'rental_queue_actions.dart';
import 'widgets/return_inspection_section.dart';
import 'widgets/return_penalty_section.dart';
import 'widgets/return_success_dialog.dart';

export 'widgets/return_inspection_section.dart' show ChecklistItemDef;

enum RentalDeviceCategory {
  apple,
  mobile,
  console,
  outdoor,
  general,
}

class ReturnWizardScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic> booking;

  const ReturnWizardScreen({super.key, required this.booking});

  @override
  ConsumerState<ReturnWizardScreen> createState() => _ReturnWizardScreenState();
}

class _ReturnWizardScreenState extends ConsumerState<ReturnWizardScreen> {
  bool _accountCleared = false; // CRITICAL GUARD FOR APPLE
  bool _isQuarantined = false; // QUARANTINE GUARD
  final _staffNotesController = TextEditingController();

  String _conditionGrade = 'A';
  bool _isSubmitting = false;
  String? _returnIdempotencyKey;
  String? _returnIdempotencySignature;
  bool _payPenaltyNow = true;
  bool _enableWaiver = false;
  final _waiverAmountController = TextEditingController();
  final _waiverReasonController = TextEditingController();

  late final RentalDeviceCategory _category;
  late final List<ChecklistItemDef> _checklistDefs;
  final Map<String, bool> _checklistStates = {};
  late final List<ReturnAddonItem> _addonItems;
  final Set<String> _checkedAddonKeys = {};
  Map<String, dynamic>? _liveBreakdown;

  @override
  void initState() {
    super.initState();
    _category = _resolveCategory(widget.booking);
    _checklistDefs = _getItemsForCategory(_category);
    for (final def in _checklistDefs) {
      _checklistStates[def.key] = true;
    }
    _addonItems = _extractAddonItems(widget.booking);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchAuthoritativeLateFeePreview();
    });
  }

  Future<void> _fetchAuthoritativeLateFeePreview() async {
    if (!mounted) return;
    final hasEmbedded = widget.booking['late_fee_breakdown'] is Map ||
        widget.booking['late_fee_preview'] is Map;
    if (hasEmbedded) return;

    final status = (widget.booking['status'] ?? '').toString().toLowerCase();
    if (status != 'rented' && status != 'active') return;

    final rawId = widget.booking['id'] ?? widget.booking['booking_id'];
    final bookingId =
        rawId is num ? rawId.toInt() : int.tryParse(rawId?.toString() ?? '');
    if (bookingId == null || bookingId <= 0) return;

    final repo = ref.read(bookingRepositoryProvider);
    final isWidgetTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isWidgetTest && repo.runtimeType == BookingRepository) {
      return;
    }

    try {
      final breakdown = await repo.fetchLateFeePreview(
        bookingId,
        branchId: RentalQueueActions.resolveBookingBranchId(widget.booking),
      );
      if (mounted && breakdown.isNotEmpty) {
        setState(() => _liveBreakdown = breakdown);
      }
    } catch (_) {
      // Deterministic client-side calculation remains active as immediate fallback.
    }
  }

  static List<ReturnAddonItem> _extractAddonItems(Map<String, dynamic> booking) {
    final explicitAddons = booking['addons'];
    if (explicitAddons is List && explicitAddons.isNotEmpty) {
      final result = <ReturnAddonItem>[];
      for (var i = 0; i < explicitAddons.length; i++) {
        final raw = explicitAddons[i];
        if (raw is! Map) continue;
        final name = (raw['name'] ?? raw['model_name'] ?? raw['title'] ?? 'Add-on')
            .toString()
            .trim();
        if (name.isEmpty) continue;
        final qty = (raw['quantity'] as num?)?.toInt() ?? 1;
        final itemIds = <int>[];
        final rawIds = raw['item_ids'];
        if (rawIds is List) {
          for (final idVal in rawIds) {
            final parsed = (idVal as num?)?.toInt() ?? int.tryParse(idVal.toString());
            if (parsed != null) itemIds.add(parsed);
          }
        }
        final singleId = (raw['id'] as num?)?.toInt() ?? int.tryParse(raw['id']?.toString() ?? '');
        if (itemIds.isEmpty && singleId != null) {
          itemIds.add(singleId);
        }
        final key = (raw['model_id'] ?? raw['id'] ?? '${i}_$name').toString();
        result.add(
          ReturnAddonItem(
            key: key,
            itemIds: itemIds,
            name: name,
            quantity: qty < 1 ? 1 : qty,
          ),
        );
      }
      if (result.isNotEmpty) return result;
    }

    final rawList = (booking['addon_items'] is List && (booking['addon_items'] as List).isNotEmpty)
        ? (booking['addon_items'] as List)
        : ((booking['items'] as List?) ?? const []);

    final grouped = <String, ({List<int> ids, String name, int quantity})>{};
    for (final raw in rawList) {
      if (raw is! Map) continue;
      final itemType = raw['item_type']?.toString().toLowerCase();
      final asset = raw['asset'] as Map?;
      final model = (asset?['model'] as Map?) ?? (raw['asset_model'] as Map?);
      final isAddon =
          booking['addon_items'] is List && (booking['addon_items'] as List).isNotEmpty
              ? true
              : (itemType == 'addon' ||
                    model?['is_addon'] == true ||
                    model?['is_addon'] == 1);
      if (!isAddon) continue;

      final name = (raw['name'] ??
              model?['name'] ??
              raw['asset_name'] ??
              asset?['asset_code'] ??
              'Add-on')
          .toString()
          .trim();
      if (name.isEmpty) continue;

      final modelKey = (model?['id'] ?? raw['asset_model_id'] ?? name.toLowerCase()).toString();
      final itemId = (raw['id'] as num?)?.toInt() ?? int.tryParse(raw['id']?.toString() ?? '');
      final qty = (raw['quantity'] as num?)?.toInt() ?? 1;
      final existing = grouped[modelKey];
      if (existing == null) {
        grouped[modelKey] = (
          ids: itemId != null ? <int>[itemId] : <int>[],
          name: name,
          quantity: qty < 1 ? 1 : qty,
        );
      } else {
        if (itemId != null && !existing.ids.contains(itemId)) {
          existing.ids.add(itemId);
        }
        grouped[modelKey] = (
          ids: existing.ids,
          name: existing.name,
          quantity: existing.quantity + (qty < 1 ? 1 : qty),
        );
      }
    }

    return grouped.entries
        .map(
          (e) => ReturnAddonItem(
            key: e.key,
            itemIds: e.value.ids,
            name: e.value.name,
            quantity: e.value.quantity,
          ),
        )
        .toList();
  }

  @override
  void dispose() {
    _staffNotesController.dispose();
    _waiverAmountController.dispose();
    _waiverReasonController.dispose();
    super.dispose();
  }

  static const List<String> _smartphoneCategoryTokens = [
    'smartphone',
    'handphone',
    'hp',
    'phone',
    'mobile',
  ];

  static bool _isSmartphoneCategory(String raw) {
    final normalized = raw.toLowerCase().trim();
    if (normalized.isEmpty) return false;
    if (_smartphoneCategoryTokens.contains(normalized)) return true;
    return RegExp(
      r'\b(smartphone|smartphones|handphone|handphones|hp|phone|phones|mobile|mobiles)\b',
    ).hasMatch(normalized);
  }

  static RentalDeviceCategory _resolveCategory(Map<String, dynamic> booking) {
    final items = (booking['items'] as List?) ?? [];
    final activeItem = booking['active_item'] as Map?;
    final directAsset = booking['asset'] as Map?;

    final candidates = <Map>[
      ?activeItem,
      ...items.whereType<Map>(),
      if (directAsset != null) {'asset': directAsset},
    ];

    if (candidates.isEmpty) {
      final cat = booking['category']?.toString().toLowerCase().trim() ?? '';
      if (cat.contains('iphone') || cat.contains('apple')) return RentalDeviceCategory.apple;
      if (cat.contains('ps') || cat.contains('game') || cat.contains('konsol')) return RentalDeviceCategory.console;
      if (cat.contains('outdoor') || cat.contains('tenda') || cat.contains('camp')) return RentalDeviceCategory.outdoor;
      if (_isSmartphoneCategory(cat)) return RentalDeviceCategory.mobile;
      return RentalDeviceCategory.general;
    }

    for (final it in candidates) {
      final asset = (it['asset'] as Map?) ?? (it == directAsset ? directAsset : null);
      final model = asset?['model'] as Map?;

      final rawCat = it['category'] ?? model?['category'] ?? asset?['category'];
      final catName = (rawCat is Map ? (rawCat['name'] ?? rawCat['slug'] ?? rawCat['code']) : rawCat)?.toString().toLowerCase().trim() ?? '';
      final catSlug = (rawCat is Map ? (rawCat['slug'] ?? rawCat['code'] ?? '') : '').toString().toLowerCase().trim();
      final brand = (model?['brand'] ?? it['brand'] ?? asset?['brand'] ?? '').toString().toLowerCase();
      final modelName = (model?['name'] ?? it['name'] ?? asset?['name'] ?? '').toString().toLowerCase();
      final assetCode = (asset?['asset_code'] ?? it['asset_code'] ?? '').toString().toLowerCase();

      // 1. Apple hardware
      if (brand == 'apple' ||
          catName == 'iphone' ||
          catName.contains('apple') ||
          modelName.contains('iphone') ||
          modelName.contains('ipad') ||
          modelName.contains('macbook') ||
          assetCode.startsWith('iph') ||
          assetCode.startsWith('app')) {
        return RentalDeviceCategory.apple;
      }

      // 2. PlayStation / Consoles
      if (catName.contains('konsol') ||
          catName.contains('console') ||
          catName.contains('game') ||
          catName.contains('playstation') ||
          (brand.contains('sony') && (modelName.contains('ps') || modelName.contains('playstation'))) ||
          brand.contains('nintendo') ||
          brand.contains('xbox') ||
          modelName.contains('playstation') ||
          modelName.contains('ps4') ||
          modelName.contains('ps5') ||
          modelName.contains('nintendo') ||
          modelName.contains('xbox') ||
          assetCode.startsWith('ps') ||
          assetCode.startsWith('swi')) {
        return RentalDeviceCategory.console;
      }

      // 3. Outdoor / Tents
      if (catName.contains('outdoor') ||
          catName.contains('camp') ||
          catName.contains('tenda') ||
          catName.contains('gunung') ||
          modelName.contains('tenda') ||
          modelName.contains('tent') ||
          modelName.contains('carrier') ||
          modelName.contains('sleeping bag') ||
          modelName.contains('flysheet') ||
          assetCode.startsWith('tnd') ||
          assetCode.startsWith('camp')) {
        return RentalDeviceCategory.outdoor;
      }

      // 4. Mobile / Smartphones (Android, generic smartphone/handphone/hp/phone/mobile categories)
      if (brand == 'samsung' ||
          brand == 'xiaomi' ||
          brand == 'oppo' ||
          brand == 'vivo' ||
          brand == 'google' ||
          brand == 'realme' ||
          brand == 'infinix' ||
          brand == 'poco' ||
          brand == 'asus' ||
          _isSmartphoneCategory(catName) ||
          _isSmartphoneCategory(catSlug) ||
          modelName.contains('galaxy') ||
          modelName.contains('pixel') ||
          modelName.contains('redmi') ||
          modelName.contains('poco') ||
          modelName.contains('realme') ||
          model?['requires_frp_check'] == true) {
        return RentalDeviceCategory.mobile;
      }
    }

    return RentalDeviceCategory.general;
  }

  static List<ChecklistItemDef> _getItemsForCategory(RentalDeviceCategory category) {
    switch (category) {
      case RentalDeviceCategory.apple:
      case RentalDeviceCategory.mobile:
        return const [
          ChecklistItemDef(key: 'screen_ok', label: 'Layar sentuh & kamera'),
          ChecklistItemDef(key: 'cable', label: 'Kabel charger'),
          ChecklistItemDef(key: 'adapter', label: 'Adaptor charger'),
        ];
      case RentalDeviceCategory.console:
        return const [
          ChecklistItemDef(key: 'controller', label: 'Controller / Gamepad'),
          ChecklistItemDef(key: 'hdmi_cable', label: 'Kabel HDMI'),
          ChecklistItemDef(key: 'power_cable', label: 'Kabel power'),
          ChecklistItemDef(key: 'console_chassis', label: 'Bodi konsol'),
        ];
      case RentalDeviceCategory.outdoor:
        return const [
          ChecklistItemDef(key: 'tent_poles', label: 'Frame & tiang tenda'),
          ChecklistItemDef(key: 'guy_lines', label: 'Pasak & tali tenda'),
          ChecklistItemDef(key: 'tent_fabric', label: 'Kain tenda & ritsleting'),
          ChecklistItemDef(key: 'carry_bag', label: 'Tas tenda (carry bag)'),
        ];
      case RentalDeviceCategory.general:
        return const [
          ChecklistItemDef(key: 'unit_operational', label: 'Unit berfungsi normal'),
          ChecklistItemDef(key: 'accessories_complete', label: 'Aksesoris standar lengkap'),
          ChecklistItemDef(key: 'body_intact', label: 'Bodi bebas kerusakan parah'),
        ];
    }
  }

  bool get _isSmartphone =>
      _category == RentalDeviceCategory.apple ||
      _category == RentalDeviceCategory.mobile;
  bool get _hasAddons => _addonItems.isNotEmpty;
  bool get _allAddonsChecked =>
      !_hasAddons || _checkedAddonKeys.length == _addonItems.length;
  bool get _canSubmitReturn =>
      (!_isSmartphone || _accountCleared || _isQuarantined) && _allAddonsChecked;
  bool get _screenOk => _checklistStates['screen_ok'] ?? _checklistStates['unit_operational'] ?? true;
  bool get _cameraOk => _checklistStates['screen_ok'] ?? _checklistStates['unit_operational'] ?? true;
  bool get _cableReturned => _checklistStates['cable'] ?? _checklistStates['power_cable'] ?? _checklistStates['accessories_complete'] ?? true;
  bool get _adapterReturned => _checklistStates['adapter'] ?? _checklistStates['hdmi_cable'] ?? _checklistStates['accessories_complete'] ?? true;

  int? get _bookingBranchId {
    final raw = widget.booking['affiliate_id'] ??
        widget.booking['branch_id'] ??
        (widget.booking['affiliate'] as Map?)?['id'];
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  String _resolveUnitSummary(Map<String, dynamic> booking) {
    final items = (booking['items'] as List?) ?? const [];
    Map? primaryItem;
    for (final it in items) {
      if (it is Map) {
        final type = it['item_type']?.toString().toLowerCase();
        final asset = it['asset'] as Map?;
        final model = (asset?['model'] as Map?) ?? (it['asset_model'] as Map?);
        final isAddon =
            type == 'addon' || model?['is_addon'] == true || model?['is_addon'] == 1;
        if (!isAddon) {
          primaryItem = it;
          break;
        }
      }
    }
    primaryItem ??= items.isNotEmpty && items.first is Map ? items.first as Map : null;
    final asset = (booking['primary_asset'] as Map?) ??
        (booking['active_asset'] as Map?) ??
        (booking['asset_unit'] as Map?) ??
        (booking['asset'] as Map?) ??
        (primaryItem?['asset'] as Map?);
    final model = (asset?['model'] as Map?) ??
        (booking['asset_model'] as Map?) ??
        (primaryItem?['asset_model'] as Map?);
    final name = (model?['name'] ??
            primaryItem?['asset_name'] ??
            booking['unit_name'] ??
            '')
        .toString()
        .trim();
    final code = (asset?['asset_code'] ??
            primaryItem?['asset_code'] ??
            booking['asset_code'] ??
            '')
        .toString()
        .trim();
    return [if (name.isNotEmpty) name, if (code.isNotEmpty) code].join(' • ');
  }

  String _formatOverdueDuration(int minutes) {
    final hours = minutes ~/ 60;
    final mins = minutes % 60;
    if (hours > 0 && mins > 0) {
      return '${hours}j ${mins}m';
    } else if (hours > 0) {
      return '${hours}j';
    } else {
      return '${mins}m';
    }
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;
    final customer = booking['customer'] ?? {};
    final endAt = DateFormatter.parseLocal(booking['end_at']);
    final now = DateTime.now();
    final bizState = ref.watch(businessProvider);
    final lateFee = ReturnLateFeeCalculator.calculate(
      booking: booking,
      activeBusiness: bizState.activeBusiness,
      liveBreakdown: _liveBreakdown,
      isCurrentUserOwner: bizState.isCurrentUserOwner,
      enableWaiver: _enableWaiver,
      requestedWaiverAmount: CurrencyFormatter.parse(
        _waiverAmountController.text.trim(),
      ),
      now: now,
    );
    final lateMinutes = lateFee.lateMinutes;
    final hourlyLateRate = lateFee.hourlyLateRate;
    final calculatedPenalty = lateFee.calculatedPenalty;
    final gracePeriodMinutes = lateFee.gracePeriodMinutes;
    final graceMode = lateFee.graceMode;
    final rateSourceLabel = lateFee.rateSourceLabel;
    final dailyRateCap = lateFee.dailyRateCap;
    final wasCapped = lateFee.wasCapped;
    final canWaiveLateFee = lateFee.canWaiveLateFee;
    final waivedAmount = lateFee.waivedAmount;
    final penaltyAmount = lateFee.penaltyAmount;
    final breakdownFormulaText = lateFee.breakdownFormulaText;
    final isLateBeyondGrace = lateFee.isLateBeyondGrace;

    final showCollateral =
        ref.watch(businessProvider).isCollateralEnabled ||
        hasCollateralRecord(booking);
    final collateralSummary = showCollateral
        ? formatCollateralSummary(
            booking,
            legacyIncludeTypeFallback: true,
          )
        : '';

    final unitSummary = _resolveUnitSummary(booking);
    final isWide = context.isWide;
    final isTablet = context.isTablet;
    final rawBranchName = ((booking['affiliate'] as Map?)?['name'] ??
            bizState.resolvedBranchName)
        .toString()
        .trim();
    final branchSuffix = rawBranchName.isNotEmpty
        ? ' • ${rawBranchName.toLowerCase().startsWith('cabang') || rawBranchName.toLowerCase().startsWith('pusat') ? rawBranchName : 'Cabang $rawBranchName'}'
        : '';

    Widget buildSubmitCtaBlock() {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_allAddonsChecked) ...[
            const Text(
              'Centang kelengkapan add-on untuk melanjutkan',
              key: Key('addon_incomplete_helper'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
          ] else if (showCollateral) ...[
            Text(
              isNoCollateralRecord(booking)
                  ? 'Tanpa Jaminan'
                  : parseCollateralDepositAmount(booking) != null
                      ? 'Kembalikan deposit: ${formatCollateralSummary(booking)}'
                      : 'Jaminan fisik: ${formatCollateralSummary(booking)}',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: (_isSubmitting || !_canSubmitReturn)
                  ? null
                  : () => _processReturn(
                        penaltyAmount,
                        calculatedPenalty: calculatedPenalty,
                        waivedAmount: waivedAmount,
                      ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFF1F5F9),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text(
                      'Selesaikan Pengembalian',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        toolbarHeight: isWide ? 68 : kToolbarHeight,
        leading: isWide
            ? Center(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.canvas,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.hairlineBorder),
                  ),
                  child: const RentCoreBackButton(),
                ),
              )
            : const RentCoreBackButton(),
        titleSpacing: isWide ? 8 : 0,
        title: isWide
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Pengembalian • ${booking['booking_code'] ?? ''}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.35,
                      color: Color(0xFF0F172A),
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Verifikasi kondisi unit, kelengkapan add-on, dan penyelesaian denda$branchSuffix',
                    key: const Key('return_tablet_header_subtitle'),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.inkMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              )
            : Text(
                'Pengembalian • ${booking['booking_code'] ?? ''}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: Color(0xFF0F172A),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(
            height: 1,
            thickness: 1,
            color: Color(0xFFF1F5F9),
          ),
        ),
      ),
      body: Builder(
        builder: (context) {
          Widget wrapCardIfWide(Widget child, {Key? key}) {
            if (!isWide) return child;
            return Container(
              key: key,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: AppColors.canvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.hairlineBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: child,
            );
          }

          Widget buildKvRow(
            String label,
            String value, {
            FontWeight valueWeight = FontWeight.w600,
            bool tabular = false,
          }) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.inkMuted,
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: valueWeight,
                      color: AppColors.inkPrimary,
                      fontFeatures: tabular
                          ? const [FontFeature.tabularFigures()]
                          : null,
                    ),
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            );
          }

          final summaryKvRows = <Widget>[
            buildKvRow('Penyewa', customer['name'] ?? 'Pelanggan'),
            if (unitSummary.isNotEmpty)
              buildKvRow('Unit', unitSummary, tabular: true),
            if (showCollateral)
              buildKvRow(
                'Jaminan',
                collateralSummary,
                valueWeight: FontWeight.w500,
              ),
            buildKvRow(
              'Jadwal Kembali',
              DateFormatter.formatFull(endAt),
              tabular: true,
            ),
            buildKvRow(
              'Waktu Aktual',
              DateFormatter.formatFull(now),
              tabular: true,
            ),
          ];

          final summarySection = wrapCardIfWide(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'RINGKASAN SEWA',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      color: AppColors.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (isWide)
                    Column(
                      key: const Key('return_tablet_summary_kv_grid'),
                      children: [
                        for (int i = 0; i < summaryKvRows.length; i += 2) ...[
                          if (i > 0) const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(child: summaryKvRows[i]),
                              const SizedBox(width: 24),
                              Expanded(
                                child: i + 1 < summaryKvRows.length
                                    ? summaryKvRows[i + 1]
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ],
                      ],
                    )
                  else
                    for (int i = 0; i < summaryKvRows.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      summaryKvRows[i],
                    ],
                  if (lateMinutes > 0) ...[
                    if (isWide)
                      const Divider(
                        height: 20,
                        thickness: 1,
                        color: AppColors.borderSubtle,
                      )
                    else
                      const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            !isLateBeyondGrace
                                ? 'Terlambat (Grace Period Bebas Denda)'
                                : 'Denda Keterlambatan (${_formatOverdueDuration(lateMinutes)})',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isLateBeyondGrace
                                  ? AppColors.danger
                                  : const Color(0xFFB45309),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          CurrencyFormatter.format(penaltyAmount),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: isLateBeyondGrace
                                ? AppColors.danger
                                : AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (lateFee.isLateFeeRateUnconfigured) ...[
                    const SizedBox(height: 12),
                    Container(
                      key: const Key('return_unconfigured_late_fee_warning'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(
                              Icons.warning_amber_rounded,
                              size: 18,
                              color: AppColors.warning,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isLateBeyondGrace
                                      ? 'Tarif Denda Belum Diatur (Rp 0/jam)'
                                      : 'Tarif Denda Keterlambatan Belum Diatur',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isLateBeyondGrace
                                      ? 'Keterlambatan ini tidak akan dikenakan denda karena tarif masih Rp 0. Atur tarif di Pengaturan → Aturan Sewa atau pada detail model unit.'
                                      : 'Nominal denda keterlambatan untuk unit ini belum diatur atau masih Rp 0/jam. Atur di Pengaturan → Aturan Sewa atau pada detail model unit.',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.35,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );

          final inspectionSection = wrapCardIfWide(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isSmartphone)
                  ReturnAccountClearanceSection(
                    accountCleared: _accountCleared,
                    isQuarantined: _isQuarantined,
                    onAccountClearedChanged: (val) => setState(() {
                      _accountCleared = val;
                      if (val) _isQuarantined = false;
                    }),
                    onToggleQuarantine: () => setState(() {
                      _isQuarantined = !_isQuarantined;
                      if (_isQuarantined) _accountCleared = false;
                    }),
                  ),
                ReturnConditionChecklistSection(
                  conditionGrade: _conditionGrade,
                  checklistDefs: _checklistDefs,
                  checklistStates: _checklistStates,
                  onGradeChanged: (grade) =>
                      setState(() => _conditionGrade = grade),
                  onChecklistItemChanged: (key, value) =>
                      setState(() => _checklistStates[key] = value),
                ),
              ],
            ),
          );

          final addonSection = _hasAddons
              ? wrapCardIfWide(
                  ReturnAddonChecklistSection(
                    addonItems: _addonItems,
                    checkedAddonKeys: _checkedAddonKeys,
                    allAddonsChecked: _allAddonsChecked,
                    onCheckAll: () => setState(() {
                      _checkedAddonKeys.addAll(_addonItems.map((a) => a.key));
                    }),
                    onToggleAddon: (key, checked) => setState(() {
                      if (checked) {
                        _checkedAddonKeys.add(key);
                      } else {
                        _checkedAddonKeys.remove(key);
                      }
                    }),
                  ),
                )
              : null;

          final notesSection = wrapCardIfWide(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isQuarantined
                        ? 'Catatan Staf (Wajib)'
                        : 'Catatan Staf (Opsional)',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _isQuarantined
                          ? const Color(0xFFB45309)
                          : const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _staffNotesController,
                    minLines: 1,
                    maxLines: 3,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.inkPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: _isQuarantined
                          ? 'Wajib: Catat alasan karantina, kontak pelanggan, dan batas waktu tindak lanjut akun...'
                          : 'Catatan kondisi tambahan atau pesan pengembalian...',
                      hintStyle: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.inkMuted,
                      ),
                      filled: true,
                      fillColor: AppColors.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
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
                  ),
                ],
              ),
            ),
          );

          final penaltyContent = calculatedPenalty > 0
              ? ReturnPenaltySection(
                  endAt: endAt,
                  now: now,
                  lateMinutes: lateMinutes,
                  formattedOverdueDuration:
                      _formatOverdueDuration(lateMinutes),
                  hourlyLateRate: hourlyLateRate,
                  rateSourceLabel: rateSourceLabel,
                  breakdownFormulaText: breakdownFormulaText,
                  gracePeriodMinutes: gracePeriodMinutes,
                  graceMode: graceMode,
                  wasCapped: wasCapped,
                  dailyRateCap: dailyRateCap,
                  calculatedPenalty: calculatedPenalty,
                  penaltyAmount: penaltyAmount,
                  waivedAmount: waivedAmount,
                  canWaiveLateFee: canWaiveLateFee,
                  enableWaiver: _enableWaiver,
                  payPenaltyNow: _payPenaltyNow,
                  waiverAmountController: _waiverAmountController,
                  waiverReasonController: _waiverReasonController,
                  onToggleWaiver: () => setState(() {
                    _enableWaiver = !_enableWaiver;
                    if (!_enableWaiver) {
                      _waiverAmountController.clear();
                      _waiverReasonController.clear();
                    }
                  }),
                  onWaiverChanged: () => setState(() {}),
                  onFullWaive: () => setState(() {
                    _waiverAmountController.text =
                        calculatedPenalty.toInt().toString();
                  }),
                  onSelectWaiverPreset: (label) => setState(() {
                    _waiverReasonController.text = label;
                  }),
                  onPayPenaltyNowChanged: (val) =>
                      setState(() => _payPenaltyNow = val),
                  showTopDivider: !isWide,
                )
              : null;

          final tabletSettlementCard = wrapCardIfWide(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (penaltyContent != null) ...[
                  penaltyContent,
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.borderSubtle,
                    ),
                  ),
                ] else
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Text(
                      'Konfirmasi Pengembalian',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                  child: buildSubmitCtaBlock(),
                ),
              ],
            ),
            key: const Key('return_tablet_submit_card'),
          );

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isWide ? 28 : (isTablet ? 20 : 0),
              isWide ? 20 : 0,
              isWide ? 28 : (isTablet ? 20 : 0),
              24,
            ),
            child: ResponsiveContentBox(
              maxWidth: 1120,
              child: isWide
                  ? ResponsiveSplitView(
                      breakpoint: AppBreakpoints.wide,
                      leftFlex: 130,
                      rightFlex: 100,
                      gap: 18,
                      left: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          summarySection,
                          inspectionSection,
                          notesSection,
                        ],
                      ),
                      right: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ?addonSection,
                          tabletSettlementCard,
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        summarySection,
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: AppColors.borderSubtle,
                        ),
                        inspectionSection,
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: Color(0xFFF1F5F9),
                        ),
                        ?addonSection,
                        notesSection,
                        ?penaltyContent,
                      ],
                    ),
            ),
          );
        },
      ),
      bottomNavigationBar: isWide
          ? null
          : Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Color(0xFFF1F5F9), width: 1),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: buildSubmitCtaBlock(),
                ),
              ),
            ),
    );
  }

  void _processReturn(
    double penaltyAmount, {
    double calculatedPenalty = 0.0,
    double waivedAmount = 0.0,
  }) async {
    if (!_allAddonsChecked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pastikan semua add-on dikembalikan lengkap.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    if (_enableWaiver && waivedAmount > 0 && _waiverReasonController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Alasan keringanan / pembebasan denda wajib diisi.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    if (_isSmartphone && !_accountCleared && !_isQuarantined) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pastikan akun perangkat (iCloud / Google / FRP) telah dikeluarkan sebelum menyelesaikan pengembalian, atau pilih Karantina Unit!'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    if (_isQuarantined && _staffNotesController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Catatan staf wajib diisi jika perangkat dikarantina untuk mendokumentasikan tindak lanjut.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final inspectionTime = DateTime.now();
    // Recompute late fee against inspectionTime so preview drift never disagrees with returned_at.
    final bizStateNow = ref.read(businessProvider);
    final freshLateFee = ReturnLateFeeCalculator.calculate(
      booking: widget.booking,
      activeBusiness: bizStateNow.activeBusiness,
      liveBreakdown: _liveBreakdown,
      isCurrentUserOwner: bizStateNow.isCurrentUserOwner,
      enableWaiver: _enableWaiver,
      requestedWaiverAmount: CurrencyFormatter.parse(
        _waiverAmountController.text.trim(),
      ),
      now: inspectionTime,
    );
    penaltyAmount = freshLateFee.penaltyAmount;
    calculatedPenalty = freshLateFee.calculatedPenalty;
    waivedAmount = freshLateFee.waivedAmount;

    final isApple = _category == RentalDeviceCategory.apple;
    final isMobile = _category == RentalDeviceCategory.mobile;

    final categoryChecklist = <String, dynamic>{};
    if (isApple) {
      categoryChecklist['icloud_removed'] = _accountCleared;
      categoryChecklist['frp_cleared'] = _accountCleared;
      categoryChecklist['account_removed'] = _accountCleared;
      categoryChecklist['account_quarantined'] = _isQuarantined;
      categoryChecklist['account_status'] = _accountCleared ? 'cleared' : (_isQuarantined ? 'quarantined' : 'unverified');
      categoryChecklist['device_platform'] = 'ios';
      categoryChecklist['screen_ok'] = _screenOk;
      categoryChecklist['camera_ok'] = _cameraOk;
    } else if (isMobile) {
      categoryChecklist['frp_removed'] = _accountCleared;
      categoryChecklist['google_account_removed'] = _accountCleared;
      categoryChecklist['frp_cleared'] = _accountCleared;
      categoryChecklist['account_removed'] = _accountCleared;
      categoryChecklist['account_quarantined'] = _isQuarantined;
      categoryChecklist['account_status'] = _accountCleared ? 'cleared' : (_isQuarantined ? 'quarantined' : 'unverified');
      categoryChecklist['device_platform'] = 'android';
      categoryChecklist['screen_ok'] = _screenOk;
      categoryChecklist['camera_ok'] = _cameraOk;
    }
    // Add all specific inspection items for this category
    for (final item in _getItemsForCategory(_category)) {
      categoryChecklist[item.key] = _checklistStates[item.key] ?? true;
    }

    final categoryAccessories = <String, dynamic>{};
    if (isApple || isMobile) {
      categoryAccessories['cable'] = _cableReturned;
      categoryAccessories['adapter'] = _adapterReturned;
    } else if (_category == RentalDeviceCategory.console) {
      categoryAccessories['controller'] = _checklistStates['controller'] ?? true;
      categoryAccessories['hdmi_cable'] = _checklistStates['hdmi_cable'] ?? true;
      categoryAccessories['power_cable'] = _checklistStates['power_cable'] ?? true;
    } else if (_category == RentalDeviceCategory.outdoor) {
      categoryAccessories['tent_poles'] = _checklistStates['tent_poles'] ?? true;
      categoryAccessories['guy_lines'] = _checklistStates['guy_lines'] ?? true;
      categoryAccessories['carry_bag'] = _checklistStates['carry_bag'] ?? true;
    } else {
      categoryAccessories['accessories_complete'] = _checklistStates['accessories_complete'] ?? true;
    }

    final waiveReason = _waiverReasonController.text.trim();
    final returnedAddonIds = _addonItems.expand((a) => a.itemIds).toList();
    final payload = <String, dynamic>{
      'returned_at': DateFormatter.formatIsoWithOffset(inspectionTime),
      'condition_grade': _conditionGrade,
      'late_fee': penaltyAmount,
      'final_late_fee': penaltyAmount,
      'total_penalty': penaltyAmount,
      'penalty_amount': penaltyAmount,
      if (_enableWaiver && waivedAmount > 0) ...{
        'waived_late_fee': waivedAmount,
        'late_fee_discount': waivedAmount,
        'late_fee_waive_reason': waiveReason,
        'late_fee_waiver_reason': waiveReason,
      },
      'staff_notes': _staffNotesController.text.trim().isEmpty ? null : _staffNotesController.text.trim(),
      'checklist_results': categoryChecklist,
      'accessories_returned': categoryAccessories,
      if (_hasAddons) 'addons_returned': true,
      if (_hasAddons && returnedAddonIds.isNotEmpty)
        'returned_addon_ids': returnedAddonIds,
      if (isApple || isMobile) 'frp_cleared': _accountCleared,
      if (isApple || isMobile) 'account_removed': _accountCleared,
    };

    final returnSig = [
      widget.booking['id'],
      _bookingBranchId ?? '',
      _conditionGrade,
      _payPenaltyNow,
      penaltyAmount.round(),
      waivedAmount.round(),
      waiveReason,
      _staffNotesController.text.trim(),
      returnedAddonIds.join(','),
      _accountCleared,
    ].join('|');

    if (penaltyAmount > 0 && _payPenaltyNow) {
      if (_isSubmitting) return;
      final container = ProviderScope.containerOf(context, listen: false);
      setState(() => _isSubmitting = true);
      final resolvedKey = IdempotencyHelper.resolveForSignature(
        currentKey: _returnIdempotencyKey,
        currentSignature: _returnIdempotencySignature,
        signature: returnSig,
      );
      _returnIdempotencyKey = resolvedKey.key;
      _returnIdempotencySignature = resolvedKey.signature;
      try {
        // 1. Counter settlement: Launch Shared Payment Page FIRST to settle penalty atomically.
        final result = await Navigator.push<PaymentResult>(
          context,
          MaterialPageRoute(
            builder: (_) => PaymentPage(
              paymentContext: PaymentContext.penalty(
                booking: widget.booking,
                penaltyDue: penaltyAmount,
                branchId: _bookingBranchId,
                idempotencyKey: _returnIdempotencyKey,
                extraPayload: {
                  'is_return_workflow': true,
                  'return_payload': payload,
                  'penalty_amount': penaltyAmount,
                  'late_fee': penaltyAmount,
                  'total_penalty': penaltyAmount,
                  if (isApple || isMobile) 'frp_cleared': _accountCleared,
                  if (isApple || isMobile) 'account_removed': _accountCleared,
                },
              ),
            ),
          ),
        );

        // If user aborted/closed with X or payment failed, DO NOT mark as returned!
        if (result == null || !result.isSuccess) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Pembayaran denda dibatalkan. Pengembalian unit belum diproses.'),
                backgroundColor: AppColors.warning,
              ),
            );
          }
          return;
        }

        _returnIdempotencyKey = null;
        _returnIdempotencySignature = null;
        // Succeeded: Unit returned and penalty paid atomically in one transaction
        RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
          container,
        );
        if (!mounted) return;

        final rawResp = result.responseData;
        final serverInspection = (rawResp?['inspection'] is Map
                ? rawResp!['inspection']
                : (rawResp?['return_inspection'] is Map
                    ? rawResp!['return_inspection']
                    : (rawResp?['data'] is Map &&
                            (rawResp!['data'] as Map)['inspection'] is Map
                        ? (rawResp['data'] as Map)['inspection']
                        : rawResp?['data'])))
            as Map?;
        final resolvedPenalty = serverInspection?['total_penalty'] != null
            ? CurrencyFormatter.parse(serverInspection!['total_penalty'])
            : penaltyAmount;
        final resolvedCalculated =
            serverInspection?['calculated_late_fee'] != null
                ? CurrencyFormatter.parse(
                    serverInspection!['calculated_late_fee'],
                  )
                : calculatedPenalty;
        final resolvedWaived = serverInspection?['waived_late_fee'] != null
            ? CurrencyFormatter.parse(serverInspection!['waived_late_fee'])
            : waivedAmount;
        final resolvedReason =
            (serverInspection?['late_fee_waiver_reason'] ??
                    serverInspection?['late_fee_waive_reason'] ??
                    waiveReason)
                .toString()
                .trim();

        _showReturnSuccessDialog(
          resolvedPenalty,
          true,
          calculatedPenalty: resolvedCalculated,
          waivedAmount: resolvedWaived,
          waiveReason: resolvedReason,
        );
      } finally {
        if (mounted && _isSubmitting) {
          setState(() => _isSubmitting = false);
        }
      }
      return;
    }

    // 2. On-time return (penaltyAmount <= 0) OR explicit cashier deferral (_payPenaltyNow == false)
    if (_isSubmitting) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _isSubmitting = true);
    final resolvedKey = IdempotencyHelper.resolveForSignature(
      currentKey: _returnIdempotencyKey,
      currentSignature: _returnIdempotencySignature,
      signature: returnSig,
    );
    _returnIdempotencyKey = resolvedKey.key;
    _returnIdempotencySignature = resolvedKey.signature;

    try {
      final inspection = await runWithShiftRecovery<Map<String, dynamic>>(
        context: context,
        ref: ref,
        container: container,
        branchId: _bookingBranchId,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isSubmitting = !isModalOpen);
        },
        action: () => container.read(bookingRepositoryProvider).processReturn(
          widget.booking['id'],
          payload,
          idempotencyKey: _returnIdempotencyKey,
          branchId: _bookingBranchId,
        ),
      );
      _returnIdempotencyKey = null;
      _returnIdempotencySignature = null;
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        container,
      );

      // Server-persisted penalty is authoritative (client value was only a preview).
      final serverPenalty = inspection['total_penalty'];
      if (serverPenalty != null) {
        penaltyAmount = CurrencyFormatter.parse(serverPenalty);
      }
      final serverCalculated = inspection['calculated_late_fee'];
      final double resolvedCalculated = serverCalculated != null
          ? CurrencyFormatter.parse(serverCalculated)
          : calculatedPenalty;
      final serverWaived = inspection['waived_late_fee'];
      final double resolvedWaived = serverWaived != null
          ? CurrencyFormatter.parse(serverWaived)
          : waivedAmount;
      final resolvedReason =
          (inspection['late_fee_waiver_reason'] ??
                  inspection['late_fee_waive_reason'] ??
                  waiveReason)
              .toString()
              .trim();

      if (mounted) {
        _showReturnSuccessDialog(
          penaltyAmount,
          false,
          calculatedPenalty: resolvedCalculated,
          waivedAmount: resolvedWaived,
          waiveReason: resolvedReason,
        );
      }
    } on ShiftRecoveryCancelledException {
      // User dismissed shift modal; stay on return screen without error.
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ApiClient.extractErrorMessage(
                e,
                fallback: 'Gagal memproses pengembalian unit.',
              ),
            ),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showReturnSuccessDialog(
    double penaltyAmount,
    bool penaltyPaid, {
    double calculatedPenalty = 0.0,
    double waivedAmount = 0.0,
    String waiveReason = '',
  }) {
    showReturnSuccessDialog(
      context: context,
      ref: ref,
      booking: widget.booking,
      conditionGrade: _conditionGrade,
      penaltyAmount: penaltyAmount,
      penaltyPaid: penaltyPaid,
      calculatedPenalty: calculatedPenalty,
      waivedAmount: waivedAmount,
      waiveReason: waiveReason,
    );
  }
}
