import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/responsive_layout.dart';
import 'revenue_report_screen.dart';
import 'widgets/cashier_shift_view.dart';
import 'widgets/report_shared_widgets.dart';
import 'widgets/shift_history_view.dart';

/// Tab 2 ("Laporan") Hub Screen consolidating Daily Revenue, Active Cashier Drawer,
/// and Shift Audit History under 3 flat top-level tabs (`Omset` | `Kasir` | `Riwayat Shift`).
class FinancialHubScreen extends ConsumerStatefulWidget {
  final int initialTabIndex;

  const FinancialHubScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  @override
  ConsumerState<FinancialHubScreen> createState() => _FinancialHubScreenState();
}

class _FinancialHubScreenState extends ConsumerState<FinancialHubScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Widget _buildSegmentedTabs({required bool compact}) {
    return Container(
      key: compact ? const Key('financial_hub_tablet_tabs') : null,
      height: compact ? 40 : 42,
      padding: EdgeInsets.all(compact ? 3 : 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(compact ? 11 : 12),
        border: Border.all(
          color: AppColors.hairlineBorder,
          width: 1,
        ),
      ),
      child: TabBar(
        controller: _tabController,
        isScrollable: compact,
        tabAlignment: compact ? TabAlignment.center : TabAlignment.fill,
        indicator: BoxDecoration(
          color: AppColors.canvas,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: AppColors.hairlineBorder,
            width: 1,
          ),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelPadding: EdgeInsets.symmetric(horizontal: compact ? 14 : 4),
        labelColor: AppColors.inkPrimary,
        unselectedLabelColor: AppColors.inkMuted,
        labelStyle: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: compact ? 13 : 12.5,
        ),
        unselectedLabelStyle: TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: compact ? 13 : 12.5,
        ),
        tabs: const [
          Tab(text: 'Omset'),
          Tab(text: 'Kasir'),
          Tab(text: 'Riwayat Shift'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = context.isTablet;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        automaticallyImplyLeading: false,
        titleSpacing: isTablet ? 28 : 16,
        toolbarHeight: kToolbarHeight,
        title: isTablet
            ? Row(
                children: [
                  const Expanded(
                    child: Row(
                      children: [
                        Text(
                          'Laporan',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                        SizedBox(width: 10),
                        Flexible(child: ReportBranchScopePill()),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _buildSegmentedTabs(compact: true),
                ],
              )
            : const Row(
                children: [
                  Text(
                    'Laporan',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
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
        bottom: isTablet
            ? const PreferredSize(
                preferredSize: Size.fromHeight(1),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: AppColors.borderSubtle,
                ),
              )
            : PreferredSize(
                preferredSize: const Size.fromHeight(56),
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFF1F5F9), width: 1),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                  child: _buildSegmentedTabs(compact: false),
                ),
              ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          RevenueReportView(embedded: true),
          CashierShiftView(embedded: true),
          ShiftHistoryView(embedded: true),
        ],
      ),
    );
  }
}
