import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/thermal_printer_service.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_formatter.dart';
import '../../../../core/widgets/skeleton_loading.dart';
import '../../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../../shared/widgets/branch_target_dropdown.dart';
import '../../../../shared/widgets/responsive_layout.dart';
import '../../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../printer/providers/printer_provider.dart';
import '../../providers/cashier_provider.dart';
import 'add_branch_expense_modal.dart';
import 'cash_drawer_shift_modal.dart';
import 'report_shared_widgets.dart';

/// Embeddable Active Cashier Drawer & Shift view (`Kasir` tab).
///
/// Focuses exclusively on active shift session status, cash drawer reconciliation,
/// and shift lifecycle actions — with zero duplicated payment/transaction lists.
class CashierShiftView extends ConsumerStatefulWidget {
  final bool embedded;

  const CashierShiftView({super.key, this.embedded = false});

  @override
  ConsumerState<CashierShiftView> createState() => _CashierShiftViewState();
}

class _CashierShiftViewState extends ConsumerState<CashierShiftView> {
  final GlobalKey _shiftStatusSpotlightKey =
      GlobalKey(debugLabel: 'cashier_shift_status_spotlight');
  final GlobalKey _expenseActionSpotlightKey =
      GlobalKey(debugLabel: 'cashier_expense_action_spotlight');
  final GlobalKey _closeShiftActionSpotlightKey =
      GlobalKey(debugLabel: 'cashier_close_shift_action_spotlight');

  Timer? _spotlightSettleTimer;
  bool _spotlightCheckScheduled = false;
  int? _explicitBranchId;

  @override
  void initState() {
    super.initState();
    ScreenTourManager.addVisibilityListener(_handleCashierVisibilityTick);
  }

  void _handleCashierVisibilityTick() {
    if (!mounted) return;
    final visible = ScreenTourManager.isContextVisible(
      context,
      screenKey: ScreenTourManager.cashierKey,
    );
    if (!visible) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
        ScreenTourManager.nextGeneration();
      }
      if (ScreenTourManager.activeScreenKey == ScreenTourManager.cashierKey ||
          ScreenTourManager.controller.hostContext == context) {
        ScreenTourManager.dismissActiveTour();
      }
    } else if (!_spotlightCheckScheduled) {
      final bizState = ref.read(businessProvider);
      final posBranchFilter = ref.read(posFilterBranchIdProvider);
      final activeBranches = bizState.activeBranches;
      final hasValidExplicitBranch = _explicitBranchId != null &&
          activeBranches.any(
            (b) => parseEntityIntId(b['id']) == _explicitBranchId,
          );
      final int? effBranch = (posBranchFilter != null && posBranchFilter > 0)
          ? posBranchFilter
          : (!bizState.isConsolidated
                ? bizState.activeBranchId
                : (hasValidExplicitBranch ? _explicitBranchId : null));
      if (bizState.isConsolidated && effBranch == null && activeBranches.isNotEmpty) {
        return;
      }
      final closingAsync = ref.read(cashierShiftSummaryProvider(effBranch));
      _maybeScheduleCashierSpotlightTour(hasData: closingAsync.hasValue);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (!tickerEnabled) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
      }
      if (ScreenTourManager.activeScreenKey == ScreenTourManager.cashierKey ||
          ScreenTourManager.controller.hostContext == context) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (ScreenTourManager.activeScreenKey == ScreenTourManager.cashierKey) {
            ScreenTourManager.dismissActiveTour();
          }
        });
      }
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleCashierVisibilityTick();
      });
    }
  }

  @override
  void dispose() {
    ScreenTourManager.removeVisibilityListener(_handleCashierVisibilityTick);
    _spotlightSettleTimer?.cancel();
    if (ScreenTourManager.activeScreenKey == ScreenTourManager.cashierKey ||
        ScreenTourManager.controller.hostContext == context) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (ScreenTourManager.activeScreenKey == ScreenTourManager.cashierKey) {
          ScreenTourManager.dismissActiveTour();
        }
      });
    }
    super.dispose();
  }

  List<SpotlightTourStep> _buildCashierSpotlightTourSteps() {
    return [
      SpotlightTourStep(
        targetKey: _shiftStatusSpotlightKey,
        title: 'Buka & Pantau Saldo Shift',
        description:
            'Mulai shift kasir dengan mencatat modal kas awal di laci dan pantau saldo tunai maupun non-tunai secara real-time.',
      ),
      SpotlightTourStep(
        targetKey: _expenseActionSpotlightKey,
        title: 'Catat Pengeluaran Operasional',
        description:
            'Ambil uang dari laci kasir untuk biaya operasional cabang? Catat di sini agar perhitungan kas akhir shift tetap akurat.',
      ),
      SpotlightTourStep(
        targetKey: _closeShiftActionSpotlightKey,
        title: 'Tutup Shift & Cocokkan Laci Kas',
        description:
            'Hitung fisik uang tunai di laci saat pergantian shift dan cetak struk rekapitulasi kasir sebagai bukti serah terima.',
      ),
    ];
  }

  void _startCashierSpotlightTour({bool force = false, int? expectedGen}) {
    if (!mounted) return;
    if (force) {
      ScreenTourManager.startTour(
        context,
        screenKey: ScreenTourManager.cashierKey,
        steps: _buildCashierSpotlightTourSteps(),
        force: true,
      );
      return;
    }
    ScreenTourManager.maybeStartTour(
      context,
      screenKey: ScreenTourManager.cashierKey,
      expectedGenerationId: expectedGen,
      steps: _buildCashierSpotlightTourSteps(),
    ).then((started) async {
      if (!started && mounted) {
        final seen =
            await ScreenTourManager.hasSeenTour(ScreenTourManager.cashierKey);
        if (!seen) {
          _spotlightCheckScheduled = false;
        }
      }
    });
  }

  void _maybeScheduleCashierSpotlightTour({required bool hasData}) {
    if (!ScreenTourManager.isContextVisible(
      context,
      screenKey: ScreenTourManager.cashierKey,
    )) {
      if (_spotlightSettleTimer?.isActive ?? false) {
        _spotlightSettleTimer?.cancel();
        _spotlightCheckScheduled = false;
      }
      return;
    }
    if (_spotlightCheckScheduled || !hasData) return;

    _spotlightCheckScheduled = true;
    final scheduledGen = ScreenTourManager.tourGenerationId;
    _spotlightSettleTimer?.cancel();
    _spotlightSettleTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      if (scheduledGen != ScreenTourManager.tourGenerationId ||
          !ScreenTourManager.isContextVisible(
            context,
            screenKey: ScreenTourManager.cashierKey,
          )) {
        _spotlightCheckScheduled = false;
        return;
      }
      _startCashierSpotlightTour(force: false, expectedGen: scheduledGen);
    });
  }

  void _openAddExpenseModal(BuildContext context, int? branchId) {
    final bizState = ref.read(businessProvider);
    if (bizState.isConsolidated && branchId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih cabang operasional terlebih dahulu.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddBranchExpenseModal(
        branchId: branchId,
        onExpenseCreated: () {
          ref.invalidate(cashierShiftSummaryProvider);
          ref.invalidate(closingSummaryProvider);
          ref.invalidate(cashierExpensesProvider);
          ref.invalidate(shiftHistoryProvider);
        },
      ),
    );
  }

  void _openShiftModal(
    BuildContext context,
    Map<String, dynamic>? activeShift,
    double expectedCash,
    int? branchId,
  ) {
    final bizState = ref.read(businessProvider);
    if (bizState.isConsolidated && branchId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih cabang operasional terlebih dahulu.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CashDrawerShiftModal(
        activeShift: activeShift,
        expectedDrawerCash: expectedCash,
        branchId: branchId,
        onShiftUpdated: () {
          ref.invalidate(cashierShiftSummaryProvider);
          ref.invalidate(closingSummaryProvider);
          ref.invalidate(currentShiftProvider);
          ref.invalidate(currentShiftByBranchProvider);
          ref.invalidate(shiftHistoryProvider);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final bizState = ref.watch(businessProvider);
    final posBranchFilter = ref.watch(posFilterBranchIdProvider);
    final activeBranches = bizState.activeBranches;
    final hasValidExplicitBranch = _explicitBranchId != null &&
        activeBranches.any(
          (b) => parseEntityIntId(b['id']) == _explicitBranchId,
        );
    final int? effBranch = (posBranchFilter != null && posBranchFilter > 0)
        ? posBranchFilter
        : (!bizState.isConsolidated
              ? bizState.activeBranchId
              : (hasValidExplicitBranch ? _explicitBranchId : null));
    final bool needsExplicitBranchPicker =
        widget.embedded &&
        bizState.isConsolidated &&
        (posBranchFilter == null || posBranchFilter == -1) &&
        activeBranches.isNotEmpty;
    final bool awaitingBranchSelection =
        bizState.isConsolidated && effBranch == null && activeBranches.isNotEmpty;

    final AsyncValue<Map<String, dynamic>> closingAsync = awaitingBranchSelection
        ? const AsyncValue.data(<String, dynamic>{})
        : ref.watch(cashierShiftSummaryProvider(effBranch));
    final AsyncValue<Map<String, dynamic>> currentShiftAsync =
        awaitingBranchSelection
        ? const AsyncValue.data(<String, dynamic>{})
        : ref.watch(currentShiftByBranchProvider(effBranch));

    final selectedBranchMap = effBranch != null
        ? activeBranches
            .where((b) => parseEntityIntId(b['id']) == effBranch)
            .firstOrNull
        : null;
    final selectedBranchDisplayName =
        selectedBranchMap?['name']?.toString().trim() ?? '';

    _maybeScheduleCashierSpotlightTour(
      hasData: !awaitingBranchSelection && closingAsync.hasValue,
    );

    return ColoredBox(
      color: Colors.white,
      child: RefreshIndicator(
        onRefresh: () async {
          if (awaitingBranchSelection) return;
          ref.invalidate(cashierShiftSummaryProvider(effBranch));
          ref.invalidate(currentShiftByBranchProvider(effBranch));
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            context.isTablet ? 28 : 0,
            context.isTablet ? 18 : 16,
            context.isTablet ? 28 : 0,
            (ResponsiveNavigationScope.hasBottomDockOf(context) ? 104 : 36) +
                MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (needsExplicitBranchPicker)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Container(
                    key: const Key('cashier_consolidated_branch_bar'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: BranchTargetDropdown(
                      dropdownKey: const Key('cashier_shift_branch_dropdown'),
                      label: 'Cabang Operasional Kasir *',
                      hintText: 'Pilih cabang untuk kelola shift & kas laci...',
                      branches: activeBranches,
                      selectedBranchId: effBranch,
                      onChanged: (val) => setState(() => _explicitBranchId = val),
                    ),
                  ),
                )
              else if (widget.embedded &&
                  bizState.isConsolidated &&
                  activeBranches.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Container(
                    key: const Key('cashier_consolidated_branch_bar'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.storefront_outlined,
                          size: 16,
                          color: Color(0xFF475569),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Cabang Kasir',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF475569),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        SizedBox(width: 8),
                        ReportBranchScopePill(
                          allowConsolidated: false,
                          pillKey: Key('cashier_branch_selector_pill'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (awaitingBranchSelection)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ReportHairlineCard(
                    child: const Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Icon(
                            Icons.storefront_outlined,
                            size: 32,
                            color: Color(0xFF64748B),
                          ),
                          SizedBox(height: 10),
                          Text(
                            'Pilih Cabang Operasional',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Rekonsiliasi laci kas, buka/tutup shift, dan catat kas keluar hanya berlaku per cabang. Pilih cabang spesifik di atas terlebih dahulu.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
              closingAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: ActiveShiftSkeleton(),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.dangerLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Gagal memuat rekap kasir:\n$e',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Coba Lagi'),
                          onPressed: () =>
                              ref.refresh(cashierShiftSummaryProvider(effBranch)),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (data) {
                  final Map<String, dynamic> breakdown =
                      data['breakdown_by_method'] is Map
                          ? Map<String, dynamic>.from(
                              data['breakdown_by_method'] as Map,
                            )
                          : {};

                  final cashTotal = calculateCashBreakdownTotal(breakdown);
                  final nonCashTotal = calculateNonCashBreakdownTotal(breakdown);

                  final recon = data['cash_reconciliation'] is Map
                      ? (data['cash_reconciliation'] as Map)
                      : {};
                  final activeShift = recon['active_shift'] is Map
                      ? Map<String, dynamic>.from(recon['active_shift'] as Map)
                      : null;
                  final shiftPayload = currentShiftAsync.asData?.value;
                  final dynamic rawShift =
                      shiftPayload?['shift'] ?? shiftPayload?['data']?['shift'];
                  final currentShiftData = rawShift is Map
                      ? Map<String, dynamic>.from(rawShift)
                      : null;
                  final effectiveShift = currentShiftData ?? activeShift;
                  final hasActiveShift = effectiveShift != null &&
                      effectiveShift['status'] == 'open';
                  final shiftEnforced =
                      isShiftEnforcementEnabledFromPayload(shiftPayload) ??
                      bizState.shiftEnforcementEnabled;

                  final cashExp = CurrencyFormatter.parse(
                    recon['cash_drawer_expenses'] ?? data['cash_drawer_expenses'],
                  );
                  final drawerCashInflow = recon['net_cash_revenue'] != null
                      ? CurrencyFormatter.parse(recon['net_cash_revenue'])
                      : cashTotal;
                  final nonShiftNetCash = CurrencyFormatter.parse(
                    recon['non_shift_net_cash'],
                  );
                  final nonShiftCashExpenses = CurrencyFormatter.parse(
                    recon['non_shift_cash_expenses'],
                  );
                  final hasNonShiftBreakdown =
                      nonShiftNetCash != 0 || nonShiftCashExpenses != 0;

                  final openingFloat = CurrencyFormatter.parse(
                    effectiveShift?['opening_cash_float'] ??
                        recon['opening_cash_float'],
                  );

                  final isBlindClose = hasActiveShift &&
                      (effectiveShift['is_blind_close'] == true ||
                          recon['is_blind_close'] == true ||
                          data['is_blind_close'] == true ||
                          (effectiveShift['expected_cash_now'] == null &&
                              !recon.containsKey('expected_cash_in_drawer')));

                  final double expectedCash;
                  if (isBlindClose) {
                    expectedCash = 0.0;
                  } else if (effectiveShift != null &&
                      effectiveShift['expected_cash_now'] != null) {
                    expectedCash = CurrencyFormatter.parse(
                      effectiveShift['expected_cash_now'],
                    );
                  } else if (recon.containsKey('expected_cash_in_drawer')) {
                    expectedCash = CurrencyFormatter.parse(
                      recon['expected_cash_in_drawer'],
                    );
                  } else {
                    expectedCash = (openingFloat + cashTotal - cashExp)
                        .clamp(0.0, double.infinity);
                  }

                  final cashierName = effectiveShift?['cashier_name'] ??
                      effectiveShift?['cashier']?['name'] ??
                      authState.user?['name'] ??
                      'Kasir Bertugas';
                  final rawBranchName = (effectiveShift?['branch_name'] ??
                          effectiveShift?['affiliate']?['name'] ??
                          (selectedBranchDisplayName.isNotEmpty
                              ? selectedBranchDisplayName
                              : (bizState.resolvedBranchName.isNotEmpty
                                    ? bizState.resolvedBranchName
                                    : 'Cabang')))
                      .toString();
                  final branchName = formatReportBranchName(rawBranchName);
                  final openedAt = effectiveShift?['opened_at'] ??
                      effectiveShift?['created_at'];

                  final isTablet = context.isTablet;
                  final isWide = context.isWide;

                  final shiftSessionCard = ReportHairlineCard(
                    margin: isTablet
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          key: _shiftStatusSpotlightKey,
                          padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.badge_outlined,
                                size: 19,
                                color: Color(0xFF0F172A),
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Sesi Kasir Berjalan',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: Color(0xFF0F172A),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ScreenTourManager.buildHelpActionButton(
                                key: const Key('cashier_tour_help_button'),
                                tooltip: 'Panduan Kasir & Shift',
                                onPressed: () =>
                                    _startCashierSpotlightTour(force: true),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: hasActiveShift
                                    ? const Color(0xFFECFDF5)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: hasActiveShift
                                      ? const Color(0xFFA7F3D0)
                                      : const Color(0xFFE2E8F0),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: hasActiveShift
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFF94A3B8),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      hasActiveShift
                                          ? 'Shift #${effectiveShift['shift_number'] ?? effectiveShift['id']} • Aktif'
                                          : 'Shift Ditutup',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: hasActiveShift
                                            ? const Color(0xFF047857)
                                                : const Color(0xFF64748B),
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (hasActiveShift) ...[
                              const Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFFF1F5F9),
                              ),
                              _buildKeyValueRow('Kasir Bertugas', cashierName),
                              const Divider(
                                height: 1,
                                thickness: 1,
                                indent: 16,
                                endIndent: 16,
                                color: Color(0xFFF1F5F9),
                              ),
                              _buildKeyValueRow(
                                'Cabang Operasional',
                                branchName,
                              ),
                              if (openedAt != null) ...[
                                const Divider(
                                  height: 1,
                                  thickness: 1,
                                  indent: 16,
                                  endIndent: 16,
                                  color: Color(0xFFF1F5F9),
                                ),
                                _buildKeyValueRow(
                                  'Waktu Buka Shift',
                                  DateFormatter.formatFull(
                                    DateFormatter.parseLocal(openedAt),
                                  ),
                                ),
                              ],
                              if (!isBlindClose) ...[
                                const Divider(
                                  height: 1,
                                  thickness: 1,
                                  indent: 16,
                                  endIndent: 16,
                                  color: Color(0xFFF1F5F9),
                                ),
                                _buildKeyValueRow(
                                  'Modal Kas Awal',
                                  CurrencyFormatter.format(openingFloat),
                                  isTabularAmount: true,
                                ),
                              ],
                            ] else ...[
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      shiftEnforced
                                          ? 'Laci kasir belum memiliki sesi shift aktif. Buka shift kasir untuk memasukkan modal awal kas laci.'
                                          : 'Mode kasir langsung aktif. Anda tetap bisa membuka shift secara opsional untuk mencatat modal awal kas laci.',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF64748B),
                                        height: 1.4,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    SizedBox(
                                      height: 48,
                                      child: shiftEnforced
                                          ? ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor:
                                                    AppColors.accent,
                                                foregroundColor: Colors.white,
                                                elevation: 0,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                              ),
                                              onPressed: () => _openShiftModal(
                                                context,
                                                effectiveShift,
                                                expectedCash,
                                                effBranch,
                                              ),
                                              child: const Text(
                                                'Buka Shift',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            )
                                          : OutlinedButton(
                                              key: const Key(
                                                'cashier_optional_open_shift_button',
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                backgroundColor:
                                                    AppColors.canvas,
                                                foregroundColor:
                                                    AppColors.inkPrimary,
                                                side: const BorderSide(
                                                  color:
                                                      AppColors.hairlineBorder,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                              ),
                                              onPressed: () => _openShiftModal(
                                                context,
                                                effectiveShift,
                                                expectedCash,
                                                effBranch,
                                              ),
                                              child: const Text(
                                                'Buka Shift (Opsional)',
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      );

                  // 2. CLEAN DRAWER RECONCILIATION CARD
                  final reconciliationCard = ReportHairlineCard(
                    margin: isTablet
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isWide) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(18, 16, 18, 12),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 18,
                                  color: AppColors.inkPrimary,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Rekonsiliasi Kas Laci & Beban',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.inkPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: AppColors.borderSubtle,
                          ),
                        ],
                        isBlindClose
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(
                                    margin: const EdgeInsets.fromLTRB(
                                      16,
                                      16,
                                      16,
                                      6,
                                    ),
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: const Color(0xFFE2E8F0),
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Icon(
                                          Icons.visibility_off_outlined,
                                          size: 19,
                                          color: Color(0xFF64748B),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  const Expanded(
                                                    child: Text(
                                                      'Total Kas Laci (Blind Close)',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            Color(0xFF0F172A),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: Colors.white,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        6,
                                                      ),
                                                      border: Border.all(
                                                        color: const Color(
                                                          0xFFE2E8F0,
                                                        ),
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'Disembunyikan',
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color:
                                                            Color(0xFF64748B),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                'Shift #${effectiveShift['shift_number'] ?? effectiveShift['id']}${openedAt != null ? ' • Dibuka ${DateFormatter.formatFull(DateFormatter.parseLocal(openedAt))}' : ''}',
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: Color(0xFF475569),
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              const Text(
                                                'Nominal kas laci disembunyikan hingga shift ditutup (Mode Blind Close).',
                                                style: TextStyle(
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
                                  _buildKeyValueRow(
                                    'Total Non-Tunai',
                                    CurrencyFormatter.format(nonCashTotal),
                                    isTabularAmount: true,
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildKeyValueRow(
                                    'Kas Masuk Tunai',
                                    CurrencyFormatter.format(drawerCashInflow),
                                    valueColor: const Color(0xFF059669),
                                    isTabularAmount: true,
                                  ),
                                  const Divider(
                                    height: 1,
                                    thickness: 1,
                                    indent: 16,
                                    endIndent: 16,
                                    color: Color(0xFFF1F5F9),
                                  ),
                                  _buildKeyValueRow(
                                    'Total Non-Tunai',
                                    CurrencyFormatter.format(nonCashTotal),
                                    isTabularAmount: true,
                                  ),
                                  if (openingFloat > 0) ...[
                                    const Divider(
                                      height: 1,
                                      thickness: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: Color(0xFFF1F5F9),
                                    ),
                                    _buildKeyValueRow(
                                      'Modal Awal Kas Laci',
                                      CurrencyFormatter.format(openingFloat),
                                      isTabularAmount: true,
                                    ),
                                  ],
                                  const Divider(
                                    height: 1,
                                    thickness: 1,
                                    indent: 16,
                                    endIndent: 16,
                                    color: Color(0xFFF1F5F9),
                                  ),
                                  _buildKeyValueRow(
                                    'Beban Kas Keluar (Laci)',
                                    cashExp > 0
                                        ? '-${CurrencyFormatter.format(cashExp)}'
                                        : 'Rp 0',
                                    valueColor: cashExp > 0
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF64748B),
                                    isTabularAmount: true,
                                  ),
                                  if (hasNonShiftBreakdown) ...[
                                    const Divider(
                                      height: 1,
                                      thickness: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: Color(0xFFF1F5F9),
                                    ),
                                    Padding(
                                      key: const Key(
                                        'closing_summary_non_shift_row',
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 10,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                const Text(
                                                  'Tanpa Shift (Langsung)',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w500,
                                                    color: AppColors.inkMuted,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                    top: 2,
                                                  ),
                                                  child: Text(
                                                    nonShiftNetCash != 0 &&
                                                            nonShiftCashExpenses >
                                                                0
                                                        ? 'Termasuk dalam total kas di atas • Masuk ${CurrencyFormatter.format(nonShiftNetCash)} • Beban -${CurrencyFormatter.format(nonShiftCashExpenses)}'
                                                        : 'Termasuk dalam total kas di atas',
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: AppColors.inkMuted,
                                                      fontFeatures: [
                                                        FontFeature
                                                            .tabularFigures(),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            (nonShiftNetCash -
                                                        nonShiftCashExpenses) <
                                                    0
                                                ? '-${CurrencyFormatter.format((nonShiftNetCash - nonShiftCashExpenses).abs())}'
                                                : CurrencyFormatter.format(
                                                    nonShiftNetCash -
                                                        nonShiftCashExpenses,
                                                  ),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.inkSecondary,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  Container(
                                    margin: const EdgeInsets.fromLTRB(
                                      16,
                                      6,
                                      16,
                                      16,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: const Color(0xFFE2E8F0),
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'Total Kas Wajib di Laci',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF0F172A),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            CurrencyFormatter.format(
                                              expectedCash,
                                            ),
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF0F172A),
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                      ],
                    ),
                  );

                  final reconciliationColumn = isWide
                      ? reconciliationCard
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ReportSectionHeader(
                              title: 'Rekonsiliasi Kas Laci & Beban',
                              padding: isTablet
                                  ? const EdgeInsets.fromLTRB(0, 18, 0, 8)
                                  : const EdgeInsets.fromLTRB(16, 18, 16, 8),
                            ),
                            reconciliationCard,
                          ],
                        );

                  // 3. CASH EXPENSE & OPEN-SHIFT ACTIONS
                  final hasShiftActions =
                      hasActiveShift || !shiftEnforced;
                  final actionButtonsContent = <Widget>[
                    if (hasActiveShift || !shiftEnforced)
                      SizedBox(
                        key: _expenseActionSpotlightKey,
                        height: 44,
                        width: double.infinity,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0F172A),
                            side: const BorderSide(
                              color: Color(0xFFE2E8F0),
                              width: 1,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () =>
                              _openAddExpenseModal(context, effBranch),
                          child: const Text(
                            '+ Catat Kas Keluar',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ),
                    if (hasActiveShift) ...[
                      const SizedBox(height: 10),
                      KeyedSubtree(
                        key: _closeShiftActionSpotlightKey,
                        child: _buildOpenShiftBottomActions(
                          context: context,
                          data: data,
                          effectiveShift: effectiveShift,
                          expectedCash: expectedCash,
                          branchId: effBranch,
                          isBlindClose: isBlindClose,
                          flush: true,
                        ),
                      ),
                    ],
                  ];

                  if (isWide) {
                    return ResponsiveSplitView(
                      breakpoint: AppBreakpoints.wide,
                      leftFlex: 100,
                      rightFlex: 115,
                      gap: 18,
                      left: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          shiftSessionCard,
                          if (hasShiftActions) ...[
                            const SizedBox(height: 16),
                            ReportHairlineCard(
                              margin: EdgeInsets.zero,
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: actionButtonsContent,
                              ),
                            ),
                          ],
                        ],
                      ),
                      right: reconciliationColumn,
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      shiftSessionCard,
                      reconciliationColumn,
                      if (hasShiftActions) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isTablet ? 0 : 16,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: actionButtonsContent,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKeyValueRow(
    String label,
    String value, {
    Color? valueColor,
    bool isTabularAmount = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: isTabularAmount ? 14 : 13,
                fontWeight: FontWeight.w600,
                color: valueColor ?? const Color(0xFF0F172A),
                fontFeatures: isTabularAmount
                    ? const [FontFeature.tabularFigures()]
                    : null,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOpenShiftBottomActions({
    required BuildContext context,
    required Map<String, dynamic> data,
    required Map<String, dynamic> effectiveShift,
    required double expectedCash,
    required int? branchId,
    required bool isBlindClose,
    bool flush = false,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: flush ? 0 : 16),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 46,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 46),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  side: const BorderSide(
                    color: Color(0xFFE2E8F0),
                    width: 1,
                  ),
                  foregroundColor: const Color(0xFF0F172A),
                  backgroundColor: Colors.white,
                ),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text(
                  'Cetak Struk',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: isBlindClose
                    ? null
                    : () => _printClosingReceipt(
                        context,
                        ref,
                        data,
                        isBlindClose: isBlindClose,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 46,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 46),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                icon: const Icon(Icons.lock_clock_outlined, size: 18),
                label: const Text(
                  'Tutup Shift',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () => _openShiftModal(
                  context,
                  effectiveShift,
                  expectedCash,
                  branchId,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _printClosingReceipt(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> data, {
    bool isBlindClose = false,
  }) {
    if (isBlindClose) return;
    final authState = ref.read(authProvider);
    final bizState = ref.read(businessProvider);
    final user = authState.user;
    final shopName = bizState.resolvedStoreName;
    final recon = data['cash_reconciliation'] is Map
        ? (data['cash_reconciliation'] as Map)
        : {};
    final activeShift = recon['active_shift'] is Map
        ? (recon['active_shift'] as Map)
        : null;
    final rawBranch = (activeShift?['branch_name']?.toString() ??
            activeShift?['affiliate']?['name']?.toString() ??
            bizState.resolvedBranchName)
        .trim();
    final branchName = rawBranch.isNotEmpty
        ? rawBranch
        : ((user?['affiliate']?['name']?.toString() ?? '').trim().isNotEmpty
              ? user!['affiliate']['name'].toString().trim()
              : 'Cabang Utama');
    final branchAddress = (user?['affiliate']?['address']?.toString() ??
            bizState.resolvedBranchAddress)
        .trim();
    final branchPhone = (user?['affiliate']?['phone']?.toString() ??
            bizState.resolvedBranchPhone)
        .trim();
    final cashierName =
        (activeShift?['cashier_name'] ??
                activeShift?['opened_by_name'] ??
                activeShift?['cashier']?['name'] ??
                user?['name'] ??
                'Kasir Bertugas')
            .toString();
    final totalRev = CurrencyFormatter.parse(data['total_revenue']);
    final totalTx =
        int.tryParse(data['total_transactions']?.toString() ?? '0') ?? 0;

    final breakdownMap = <String, double>{};
    if (data['breakdown_by_method'] is Map) {
      final breakdown = data['breakdown_by_method'] as Map;
      breakdown.forEach((k, v) {
        if (v is Map) {
          final amt = CurrencyFormatter.parse(v['total_amount'] ?? v['total']);
          breakdownMap[k.toString()] = amt;
        }
      });
    }

    final dateStr = DateTime.now().toLocal().toString().substring(0, 16);
    final shiftNum = activeShift?['shift_number']?.toString();
    final openingFloat = CurrencyFormatter.parse(recon['opening_cash_float']);
    final netCash = CurrencyFormatter.parse(recon['net_cash_revenue']);
    final cashExpenses = CurrencyFormatter.parse(
      recon['cash_drawer_expenses'] ?? data['cash_drawer_expenses'],
    );
    final expectedDrawerCash = recon.containsKey('expected_cash_in_drawer')
        ? CurrencyFormatter.parse(recon['expected_cash_in_drawer'])
        : null;

    final printerService = ThermalPrinterService();
    final printerSettings = ref.read(printerProvider).settings;
    final paperWidth = printerSettings.paperWidth;
    final escposBytes = printerService.buildClosingShiftSlipBytes(
      branchName: branchName,
      cashierName: cashierName,
      date: dateStr,
      totalTransactions: totalTx,
      totalRevenue: totalRev,
      paymentBreakdown: breakdownMap,
      paperWidth: paperWidth,
      openingCashFloat: openingFloat > 0 ? openingFloat : null,
      netCashRevenue: netCash,
      cashDrawerExpenses: cashExpenses > 0 ? cashExpenses : null,
      expectedCashInDrawer: expectedDrawerCash,
      shiftNumber: shiftNum,
      shopName: shopName.isNotEmpty ? shopName : null,
      branchAddress: branchAddress.isNotEmpty ? branchAddress : null,
      branchPhone: branchPhone.isNotEmpty ? branchPhone : null,
      settings: printerSettings,
    );

    showDialog(
      context: context,
      builder: (ctx) => ThermalReceiptPreviewDialog(
        title: 'Preview Closing Kasir',
        shopName: shopName.isNotEmpty ? shopName : null,
        branchName: branchName,
        branchAddress: branchAddress.isNotEmpty ? branchAddress : null,
        branchPhone: branchPhone.isNotEmpty ? branchPhone : null,
        escposBytes: escposBytes,
        content: Column(
          children: [
            const Text(
              'LAPORAN CLOSING SHIFT',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            if (shiftNum != null)
              Text(
                'Shift: #$shiftNum',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
            Text('Kasir: $cashierName', style: const TextStyle(fontSize: 11)),
            Text(
              'Waktu: $dateStr',
              style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
            const Divider(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Total Transaksi:', style: TextStyle(fontSize: 11)),
                Text(
                  '$totalTx',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total Omset:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                Text(
                  CurrencyFormatter.format(totalRev),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            if (expectedDrawerCash != null) ...[
              const Divider(height: 16),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'REKONSILIASI KAS LACI',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 10,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              if (openingFloat > 0)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Modal Awal Laci:',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      CurrencyFormatter.format(openingFloat),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Kas Masuk Bersih:',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    CurrencyFormatter.format(netCash),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.success,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              if (cashExpenses > 0)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Beban Kas Laci:',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      '-${CurrencyFormatter.format(cashExpenses)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.danger,
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'FISIK KAS LACI:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    CurrencyFormatter.format(expectedDrawerCash),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.obsidian,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
