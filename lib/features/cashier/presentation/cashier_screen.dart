import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/thermal_printer_service.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../shared/widgets/dock_aware_scaffold.dart';
import '../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';
import '../../printer/providers/printer_provider.dart';
import '../providers/cashier_provider.dart';
import 'widgets/add_branch_expense_modal.dart';
import 'widgets/cash_drawer_shift_modal.dart';
import 'widgets/report_shared_widgets.dart';

/// Standalone Cashier & Shift screen with flat top-level `Kasir` | `Riwayat Shift` tabs.
class CashierScreen extends StatefulWidget {
  final int initialTabIndex;

  const CashierScreen({super.key, this.initialTabIndex = 0});

  @override
  State<CashierScreen> createState() => _CashierScreenState();
}

class _CashierScreenState extends State<CashierScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 16,
        title: const Row(
          children: [
            Text(
              'Kasir & Shift',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: Color(0xFF0F172A),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ReportBranchScopePill(),
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: Color(0xFFF1F5F9), width: 1),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: Container(
              height: 40,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFE2E8F0),
                  width: 1,
                ),
              ),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFE2E8F0),
                    width: 1,
                  ),
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                labelColor: const Color(0xFF0F172A),
                unselectedLabelColor: const Color(0xFF64748B),
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 12.5,
                ),
                tabs: const [
                  Tab(text: 'Kasir'),
                  Tab(text: 'Riwayat Shift'),
                ],
              ),
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          CashierShiftView(embedded: false),
          ShiftHistoryView(embedded: false),
        ],
      ),
    );
  }
}

/// Alias for CashierScreen focusing on shift drawer duties.
typedef ShiftScreen = CashierScreen;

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
      final closingAsync = ref.read(closingSummaryProvider);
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

  List<SpotlightStep> _buildCashierSpotlightSteps() {
    return [
      SpotlightStep(
        targetKey: _shiftStatusSpotlightKey,
        title: 'Buka & Pantau Saldo Shift',
        description:
            'Mulai shift kasir dengan mencatat modal kas awal di laci dan pantau saldo tunai maupun non-tunai secara real-time.',
      ),
      SpotlightStep(
        targetKey: _expenseActionSpotlightKey,
        title: 'Catat Pengeluaran Operasional',
        description:
            'Ambil uang dari laci kasir untuk biaya operasional cabang? Catat di sini agar perhitungan kas akhir shift tetap akurat.',
      ),
      SpotlightStep(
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
        steps: _buildCashierSpotlightSteps(),
        force: true,
      );
      return;
    }
    ScreenTourManager.maybeStartTour(
      context,
      screenKey: ScreenTourManager.cashierKey,
      expectedGenerationId: expectedGen,
      steps: _buildCashierSpotlightSteps(),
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
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddBranchExpenseModal(
        branchId: branchId,
        onExpenseCreated: () {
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
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CashDrawerShiftModal(
        activeShift: activeShift,
        expectedDrawerCash: expectedCash,
        branchId: branchId,
        onShiftUpdated: () {
          ref.invalidate(closingSummaryProvider);
          ref.invalidate(currentShiftProvider);
          ref.invalidate(shiftHistoryProvider);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final closingAsync = ref.watch(closingSummaryProvider);
    final currentShiftAsync = ref.watch(currentShiftProvider);
    final authState = ref.watch(authProvider);
    final bizState = ref.watch(businessProvider);
    final posBranchFilter = ref.watch(posFilterBranchIdProvider);
    final int? effBranch = posBranchFilter != -1
        ? (posBranchFilter ?? bizState.activeBranchId)
        : bizState.activeBranchId;

    _maybeScheduleCashierSpotlightTour(hasData: closingAsync.hasValue);

    return ColoredBox(
      color: Colors.white,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(closingSummaryProvider);
          ref.invalidate(currentShiftProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            0,
            16,
            0,
            104 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                          onPressed: () => ref.refresh(closingSummaryProvider),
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

                  final cashTotal = _calcCashTotal(breakdown);
                  final nonCashTotal = _calcNonCashTotal(breakdown);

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

                  final cashExp = CurrencyFormatter.parse(
                    data['cash_drawer_expenses'],
                  );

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
                    expectedCash =
                        (cashTotal - cashExp > 0 ? cashTotal - cashExp : 0.0) +
                            openingFloat;
                  }

                  final cashierName = effectiveShift?['cashier_name'] ??
                      effectiveShift?['cashier']?['name'] ??
                      authState.user?['name'] ??
                      'Kasir Bertugas';
                  final rawBranchName = (effectiveShift?['branch_name'] ??
                          effectiveShift?['affiliate']?['name'] ??
                          (bizState.resolvedBranchName.isNotEmpty
                              ? bizState.resolvedBranchName
                              : 'Cabang'))
                      .toString();
                  final branchName = formatReportBranchName(rawBranchName);
                  final openedAt = effectiveShift?['opened_at'] ??
                      effectiveShift?['created_at'];

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. SHIFT SESSION STATUS CARD
                      ReportHairlineCard(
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
                                    const Text(
                                      'Laci kasir belum memiliki sesi shift aktif. Buka shift kasir untuk memasukkan modal awal kas laci.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF64748B),
                                        height: 1.4,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    SizedBox(
                                      height: 48,
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.accent,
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
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // 2. CLEAN DRAWER RECONCILIATION CARD
                      const ReportSectionHeader(
                        title: 'Rekonsiliasi Kas Laci & Beban',
                      ),
                      ReportHairlineCard(
                        child: isBlindClose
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
                                    CurrencyFormatter.format(cashTotal),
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
                      ),

                      // 3. OPEN-SHIFT ONLY ACTIONS (+ Catat Kas Keluar & Tutup Shift / Cetak Struk)
                      if (hasActiveShift) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: SizedBox(
                            key: _expenseActionSpotlightKey,
                            height: 46,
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
                                  borderRadius: BorderRadius.circular(12),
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
                        ),
                        const SizedBox(height: 10),
                        KeyedSubtree(
                          key: _closeShiftActionSpotlightKey,
                          child: _buildOpenShiftBottomActions(
                            context: context,
                            data: data,
                            effectiveShift: effectiveShift,
                            expectedCash: expectedCash,
                            branchId: effBranch,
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
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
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
                onPressed: () => _printClosingReceipt(context, ref, data),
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

  double _calcCashTotal(Map<String, dynamic> breakdown) {
    double total = 0.0;
    breakdown.forEach((k, v) {
      final kStr = k.toString().toLowerCase();
      if (kStr.contains('tunai') || kStr == 'cash') {
        if (v is Map) {
          total += CurrencyFormatter.parse(v['total'] ?? v['total_amount']);
        }
      }
    });
    return total;
  }

  double _calcNonCashTotal(Map<String, dynamic> breakdown) {
    double total = 0.0;
    breakdown.forEach((k, v) {
      final kStr = k.toString().toLowerCase();
      if (!kStr.contains('tunai') && kStr != 'cash') {
        if (v is Map) {
          total += CurrencyFormatter.parse(v['total'] ?? v['total_amount']);
        }
      }
    });
    return total;
  }

  void _printClosingReceipt(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> data,
  ) {
    final authState = ref.read(authProvider);
    final bizState = ref.read(businessProvider);
    final user = authState.user;
    final shopName = bizState.resolvedStoreName;
    final rawBranch = (user?['affiliate']?['name']?.toString() ??
            bizState.resolvedBranchName)
        .trim();
    final branchName = rawBranch.isNotEmpty ? rawBranch : 'Cabang Utama';
    final branchAddress = (user?['affiliate']?['address']?.toString() ??
            bizState.resolvedBranchAddress)
        .trim();
    final branchPhone = (user?['affiliate']?['phone']?.toString() ??
            bizState.resolvedBranchPhone)
        .trim();
    final cashierName = user?['name'] ?? 'Kasir Bertugas';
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
    final recon = data['cash_reconciliation'] is Map
        ? (data['cash_reconciliation'] as Map)
        : {};
    final activeShift = recon['active_shift'] is Map
        ? (recon['active_shift'] as Map)
        : null;
    final shiftNum = activeShift?['shift_number']?.toString();
    final openingFloat = CurrencyFormatter.parse(recon['opening_cash_float']);
    final netCash = CurrencyFormatter.parse(recon['net_cash_revenue']);
    final cashExpenses = CurrencyFormatter.parse(recon['cash_drawer_expenses']);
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

/// Top-level Shift Audit History view (`Riwayat Shift` tab).
///
/// Renders full untruncated shift codes, spacious 2×2 tabular metric grids,
/// and clean icon-free secondary actions (`Lihat Rekap` & `Cetak Ulang Struk`).
class ShiftHistoryView extends ConsumerStatefulWidget {
  final bool embedded;

  const ShiftHistoryView({super.key, this.embedded = false});

  @override
  ConsumerState<ShiftHistoryView> createState() => _ShiftHistoryViewState();
}

class _ShiftHistoryViewState extends ConsumerState<ShiftHistoryView> {
  @override
  Widget build(BuildContext context) {
    final shiftHistoryAsync = ref.watch(shiftHistoryProvider);

    return ColoredBox(
      color: Colors.white,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(shiftHistoryProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            0,
            12,
            0,
            widget.embedded ? kDockHeight + 24 : 100,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildShiftHistoryDateFilterChips(),
              const SizedBox(height: 14),
              shiftHistoryAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: ShiftHistoryTabSkeleton(count: 4),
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
                          'Gagal memuat riwayat shift:\n$e',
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
                          onPressed: () => ref.refresh(shiftHistoryProvider),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (shifts) {
                  if (shifts.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Container(
                        padding: const EdgeInsets.all(32),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: const Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 36,
                                color: Color(0xFF94A3B8),
                              ),
                              SizedBox(height: 10),
                              Text(
                                'Belum ada riwayat shift yang ditutup untuk rentang waktu ini.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: shifts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      return _buildShiftHistoryCard(shifts[index]);
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildShiftHistoryCard(Map<String, dynamic> shift) {
    final shiftNum = shift['shift_number'] ?? 'SHF-${shift['id'] ?? ''}';
    final cashier =
        shift['cashier_name'] ?? shift['cashier']?['name'] ?? 'Kasir';
    final openedAtStr = shift['opened_at'] ?? shift['created_at'];
    final closedAtStr = shift['closed_at'] ?? shift['updated_at'];
    final openedAt = DateFormatter.parseLocal(openedAtStr);
    final closedAt = DateFormatter.parseLocal(closedAtStr);

    final String openedDateTimeStr;
    if (openedAt != null && closedAt != null) {
      openedDateTimeStr =
          '${DateFormatter.formatIndonesianShort(openedAt)}, ${DateFormatter.formatTime(openedAt)} - ${DateFormatter.formatTime(closedAt)}';
    } else if (openedAt != null) {
      openedDateTimeStr =
          '${DateFormatter.formatIndonesianShort(openedAt)}, ${DateFormatter.formatTime(openedAt)}';
    } else {
      openedDateTimeStr = '-';
    }

    final openingFloat = CurrencyFormatter.parse(shift['opening_cash_float']);
    final totalSales = CurrencyFormatter.parse(
      shift['total_sales'] ?? shift['cash_inflow'] ?? shift['total_revenue'],
    );
    final actual = CurrencyFormatter.parse(shift['actual_cash_counted']);
    final expected = CurrencyFormatter.parse(
      shift['expected_cash_total'] ??
          shift['expected_cash_at_close'] ??
          shift['expected_cash'],
    );
    final diff = CurrencyFormatter.parse(
      shift['cash_difference'] ?? shift['variance'] ?? (actual - expected),
    );

    final isSesuai = diff.abs() < 1;
    final isKurang = diff < -1;

    final String statusLabel;
    final Color statusColor;
    final Color statusBg;
    final Color statusBorder;
    if (isSesuai) {
      statusLabel = 'Sesuai';
      statusColor = const Color(0xFF047857);
      statusBg = const Color(0xFFECFDF5);
      statusBorder = const Color(0xFFA7F3D0);
    } else if (isKurang) {
      statusLabel = 'Kurang: ${CurrencyFormatter.format(diff.abs())}';
      statusColor = const Color(0xFFB91C1C);
      statusBg = const Color(0xFFFEF2F2);
      statusBorder = const Color(0xFFFECACA);
    } else {
      statusLabel = 'Lebih: ${CurrencyFormatter.format(diff)}';
      statusColor = const Color(0xFFC2410C);
      statusBg = const Color(0xFFFFF7ED);
      statusBorder = const Color(0xFFFED7AA);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Full untruncated Shift Code + Status Badge
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  'Shift #$shiftNum',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: statusBorder, width: 1),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Kasir: $cashier • $openedDateTimeStr',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 12),

          // Spacious 2×2 Metric Grid (Row 1: Modal Awal & Penjualan; Row 2: Kas Terhitung & Selisih)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
            ),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildMetricCell(
                        label: 'Modal Awal',
                        value: CurrencyFormatter.format(openingFloat),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildMetricCell(
                        label: 'Penjualan',
                        value: CurrencyFormatter.format(totalSales),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildMetricCell(
                        label: 'Kas Terhitung',
                        value: CurrencyFormatter.format(actual),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildMetricCell(
                        label: 'Selisih',
                        value: CurrencyFormatter.format(diff),
                        valueColor: isSesuai
                            ? const Color(0xFF059669)
                            : (isKurang
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFC2410C)),
                        isBold: true,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Clean Icon-Free Secondary Actions: Lihat Rekap & Cetak Ulang Struk
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                    onPressed: () => _showShiftDetailModal(context, shift),
                    child: const Text(
                      'Lihat Rekap',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                        _reprintShiftClosingReceipt(context, shift),
                    child: const Text(
                      'Cetak Ulang Struk',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCell({
    required String label,
    required String value,
    Color? valueColor,
    bool isBold = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
            fontSize: 13.5,
            color: valueColor ?? const Color(0xFF0F172A),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  void _showShiftDetailModal(BuildContext context, Map<String, dynamic> shift) {
    final shiftNum = shift['shift_number'] ?? 'SHF-${shift['id'] ?? ''}';
    final cashier =
        shift['cashier_name'] ?? shift['cashier']?['name'] ?? 'Kasir';
    final branch =
        shift['branch_name'] ?? shift['affiliate']?['name'] ?? 'Cabang';
    final openedAtStr = shift['opened_at'] ?? shift['created_at'];
    final closedAtStr = shift['closed_at'] ?? shift['updated_at'];
    final openedAt = DateFormatter.parseLocal(openedAtStr);
    final closedAt = DateFormatter.parseLocal(closedAtStr);

    final openingFloat = CurrencyFormatter.parse(shift['opening_cash_float']);
    final totalSales = CurrencyFormatter.parse(
      shift['total_sales'] ?? shift['cash_inflow'] ?? shift['total_revenue'],
    );
    final expenses = CurrencyFormatter.parse(
      shift['cash_expenses'] ?? shift['cash_drawer_expenses'],
    );
    final actual = CurrencyFormatter.parse(shift['actual_cash_counted']);
    final expected = CurrencyFormatter.parse(
      shift['expected_cash_total'] ??
          shift['expected_cash_at_close'] ??
          shift['expected_cash'],
    );
    final diff = CurrencyFormatter.parse(
      shift['cash_difference'] ?? shift['variance'] ?? (actual - expected),
    );
    final reason = shift['difference_reason']?.toString();
    final notes = shift['closing_notes']?.toString();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'AUDIT REKAP SHIFT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: AppColors.textMuted,
                          ),
                        ),
                        Text(
                          'Shift #$shiftNum',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.obsidian,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    _buildDetailRow('Kasir', cashier),
                    const SizedBox(height: 8),
                    _buildDetailRow('Cabang', branch),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Waktu Buka',
                      openedAt != null
                          ? DateFormatter.formatFull(openedAt)
                          : '-',
                    ),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Waktu Tutup',
                      closedAt != null
                          ? DateFormatter.formatFull(closedAt)
                          : '-',
                    ),
                    const Divider(height: 20),
                    _buildDetailRow(
                      'Modal Awal Kas Laci',
                      CurrencyFormatter.format(openingFloat),
                    ),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Kas Masuk Penjualan',
                      CurrencyFormatter.format(totalSales),
                      valueColor: AppColors.success,
                    ),
                    if (expenses > 0) ...[
                      const SizedBox(height: 8),
                      _buildDetailRow(
                        'Pengeluaran Kas Laci',
                        '-${CurrencyFormatter.format(expenses)}',
                        valueColor: AppColors.danger,
                      ),
                    ],
                    const Divider(height: 20),
                    _buildDetailRow(
                      'Fisik Kas Wajib Ada',
                      CurrencyFormatter.format(expected),
                      isBold: true,
                    ),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Fisik Kas Hasil Hitung',
                      CurrencyFormatter.format(actual),
                      isBold: true,
                    ),
                    const SizedBox(height: 8),
                    _buildDetailRow(
                      'Selisih Kas (Variance)',
                      CurrencyFormatter.format(diff),
                      isBold: true,
                      valueColor: diff == 0
                          ? AppColors.success
                          : (diff < 0 ? AppColors.danger : Colors.deepOrange),
                    ),
                  ],
                ),
              ),
              if (reason != null && reason.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Alasan Selisih Kas:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                          color: AppColors.danger,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        reason,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Catatan Closing:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        notes,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  _reprintShiftClosingReceipt(context, shift);
                },
                child: const Text(
                  'Cetak Ulang Struk Closing',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isBold ? AppColors.obsidian : AppColors.textSecondary,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.normal,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: isBold ? 12 : 11,
            color: valueColor ?? AppColors.obsidian,
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    );
  }

  void _reprintShiftClosingReceipt(
    BuildContext context,
    Map<String, dynamic> shift,
  ) {
    final shiftNum = shift['shift_number'] ?? 'SHF-${shift['id'] ?? ''}';
    final cashierName =
        shift['cashier_name'] ?? shift['cashier']?['name'] ?? 'Kasir Bertugas';
    final bizState = ref.read(businessProvider);
    final shopName = bizState.resolvedStoreName;
    final rawBranch = (shift['branch_name']?.toString() ??
            shift['affiliate']?['name']?.toString() ??
            bizState.resolvedBranchName)
        .trim();
    final branchName = rawBranch.isNotEmpty ? rawBranch : 'Cabang Utama';
    final branchAddress = (shift['affiliate']?['address']?.toString() ??
            bizState.resolvedBranchAddress)
        .trim();
    final branchPhone = (shift['affiliate']?['phone']?.toString() ??
            bizState.resolvedBranchPhone)
        .trim();
    final openedAtStr = shift['opened_at'] ?? shift['created_at'];
    final closedAtStr = shift['closed_at'] ?? shift['updated_at'];
    final openedAt = DateFormatter.parseLocal(openedAtStr);
    final closedAt = DateFormatter.parseLocal(closedAtStr);

    final dateStr = (openedAt != null && closedAt != null)
        ? '${DateFormatter.formatIndonesianShort(openedAt)} (${DateFormatter.formatTime(openedAt)} - ${DateFormatter.formatTime(closedAt)})'
        : (openedAt != null
            ? DateFormatter.formatFull(openedAt)
            : DateTime.now().toString().substring(0, 16));

    final actual = CurrencyFormatter.parse(shift['actual_cash_counted']);
    final expected = CurrencyFormatter.parse(
      shift['expected_cash_total'] ??
          shift['expected_cash_at_close'] ??
          shift['expected_cash'],
    );
    final diff = CurrencyFormatter.parse(
      shift['cash_difference'] ?? shift['variance'] ?? (actual - expected),
    );
    final openingFloat = CurrencyFormatter.parse(shift['opening_cash_float']);
    final netCash = CurrencyFormatter.parse(
      shift['cash_inflow'] ?? shift['net_cash_revenue'] ?? shift['total_sales'],
    );
    final cashExpenses = CurrencyFormatter.parse(
      shift['cash_expenses'] ?? shift['cash_drawer_expenses'],
    );
    final totalTx =
        int.tryParse(shift['total_transactions']?.toString() ?? '0') ?? 1;

    final breakdownMap = <String, double>{
      'Modal Awal': openingFloat,
      'Kas Masuk': netCash,
      if (cashExpenses > 0) 'Beban Laci': -cashExpenses,
      'Fisik Kas Dihitung': actual,
    };

    final printerService = ThermalPrinterService();
    final printerSettings = ref.read(printerProvider).settings;
    final escposBytes = printerService.buildClosingShiftSlipBytes(
      branchName: branchName,
      cashierName: cashierName,
      date: dateStr,
      totalTransactions: totalTx,
      totalRevenue: actual,
      paymentBreakdown: breakdownMap,
      openingCashFloat: openingFloat > 0 ? openingFloat : null,
      netCashRevenue: netCash,
      cashDrawerExpenses: cashExpenses > 0 ? cashExpenses : null,
      expectedCashInDrawer: expected,
      shiftNumber: shiftNum.toString(),
      shopName: shopName.isNotEmpty ? shopName : null,
      branchAddress: branchAddress.isNotEmpty ? branchAddress : null,
      branchPhone: branchPhone.isNotEmpty ? branchPhone : null,
      settings: printerSettings,
    );

    showDialog(
      context: context,
      builder: (ctx) => ThermalReceiptPreviewDialog(
        title: 'Preview Cetak Struk Closing',
        shopName: shopName.isNotEmpty ? shopName : null,
        branchName: branchName,
        branchAddress: branchAddress.isNotEmpty ? branchAddress : null,
        branchPhone: branchPhone.isNotEmpty ? branchPhone : null,
        isReprint: true,
        escposBytes: escposBytes,
        content: Column(
          children: [
            const Text(
              'LAPORAN CLOSING SHIFT',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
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
                const Expanded(
                  child: Text(
                    'Fisik Dihitung:',
                    style: TextStyle(fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CurrencyFormatter.format(actual),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Ekspektasi Sistem:',
                    style: TextStyle(fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CurrencyFormatter.format(expected),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Selisih Kas:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CurrencyFormatter.format(diff),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: diff == 0
                          ? AppColors.success
                          : (diff < 0 ? AppColors.danger : Colors.deepOrange),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShiftHistoryDateFilterChips() {
    final dateState = ref.watch(shiftHistoryDateRangeProvider);
    final activeLabel = dateState.label;

    return SizedBox(
      height: 34,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            ReportFilterPill(
              label: '7 Hari Terakhir',
              isSelected: activeLabel == '7 Hari Terakhir',
              onTap: () {
                final now = DateTime.now();
                final start = now
                    .subtract(const Duration(days: 6))
                    .toIso8601String()
                    .substring(0, 10);
                final end = now.toIso8601String().substring(0, 10);
                ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                      label: '7 Hari Terakhir',
                      startDate: start,
                      endDate: end,
                    );
              },
            ),
            const SizedBox(width: 8),
            ReportFilterPill(
              label: 'Hari Ini',
              isSelected: activeLabel == 'Hari Ini',
              onTap: () {
                final nowStr = DateTime.now().toIso8601String().substring(0, 10);
                ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                      label: 'Hari Ini',
                      startDate: nowStr,
                      endDate: nowStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            ReportFilterPill(
              label: 'Kemarin',
              isSelected: activeLabel == 'Kemarin',
              onTap: () {
                final now = DateTime.now();
                final yesterday = DateTime(now.year, now.month, now.day - 1);
                final yStr = yesterday.toIso8601String().substring(0, 10);
                ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                      label: 'Kemarin',
                      startDate: yStr,
                      endDate: yStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            ReportFilterPill(
              label: 'Bulan Ini',
              isSelected: activeLabel == 'Bulan Ini',
              onTap: () {
                final now = DateTime.now();
                final startOfMonth = DateTime(
                  now.year,
                  now.month,
                  1,
                ).toIso8601String().substring(0, 10);
                final todayStr = now.toIso8601String().substring(0, 10);
                ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                      label: 'Bulan Ini',
                      startDate: startOfMonth,
                      endDate: todayStr,
                    );
              },
            ),
            const SizedBox(width: 8),
            _buildCustomShiftHistoryDateFilterChip(activeLabel),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomShiftHistoryDateFilterChip(String activeLabel) {
    final isCustom = activeLabel != '7 Hari Terakhir' &&
        activeLabel != 'Hari Ini' &&
        activeLabel != 'Kemarin' &&
        activeLabel != 'Bulan Ini';
    return ReportFilterPill(
      label: isCustom ? activeLabel : 'Kustom',
      isSelected: isCustom,
      leadingIcon: Icons.date_range_outlined,
      onTap: () async {
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2024),
          lastDate: DateTime.now().add(const Duration(days: 30)),
          builder: (context, child) {
            return Theme(
              data: Theme.of(context).copyWith(
                colorScheme: const ColorScheme.light(
                  primary: Color(0xFF0F172A),
                  onPrimary: Colors.white,
                  surface: Colors.white,
                  onSurface: Color(0xFF0F172A),
                ),
              ),
              child: child!,
            );
          },
        );
        if (picked != null) {
          final startStr = picked.start.toIso8601String().substring(0, 10);
          final endStr = picked.end.toIso8601String().substring(0, 10);
          ref.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
                label: DateFormatter.formatIndonesianRange(
                  picked.start,
                  picked.end,
                ),
                startDate: startStr,
                endDate: endStr,
              );
        }
      },
    );
  }
}
