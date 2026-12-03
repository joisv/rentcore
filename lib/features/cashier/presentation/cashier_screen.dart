import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/business_provider.dart';
import '../providers/cashier_provider.dart';
import 'widgets/cashier_shift_view.dart';
import 'widgets/report_shared_widgets.dart';
import 'widgets/shift_history_view.dart';

export 'widgets/cashier_shift_view.dart';
export 'widgets/shift_history_view.dart';

/// Standalone Cashier & Shift screen with flat top-level `Kasir` | `Riwayat Shift` tabs.
class CashierScreen extends ConsumerStatefulWidget {
  final int initialTabIndex;

  const CashierScreen({super.key, this.initialTabIndex = 0});

  @override
  ConsumerState<CashierScreen> createState() => _CashierScreenState();
}

class _CashierScreenState extends ConsumerState<CashierScreen>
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureConsolidatedCashierBranch();
    });
  }

  void _ensureConsolidatedCashierBranch() {
    if (!mounted) return;
    final bizState = ref.read(businessProvider);
    final posFilter = ref.read(posFilterBranchIdProvider);
    if (bizState.isConsolidated && (posFilter == null || posFilter == -1)) {
      final firstId = resolveEffectiveCashierBranchId(bizState, posFilter);
      if (firstId != null) {
        ref.read(posFilterBranchIdProvider.notifier).setBranchId(firstId);
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bizState = ref.watch(businessProvider);
    final posFilter = ref.watch(posFilterBranchIdProvider);
    if (bizState.isConsolidated &&
        (posFilter == null || posFilter == -1) &&
        bizState.activeBranches.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ensureConsolidatedCashierBranch();
      });
    }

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
                child: ReportBranchScopePill(allowConsolidated: false),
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
      body: Column(
        children: [
          if (bizState.isConsolidated && bizState.activeBranches.isNotEmpty)
            Container(
              key: const Key('cashier_consolidated_branch_bar'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                border: Border(
                  bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1),
                ),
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
                      'Cabang Operasional Kasir',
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
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [
                CashierShiftView(embedded: false),
                ShiftHistoryView(embedded: false),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Alias for CashierScreen focusing on shift drawer duties.
typedef ShiftScreen = CashierScreen;
