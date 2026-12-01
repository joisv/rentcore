import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_text_styles.dart';
import '../../../shared/widgets/airy_settings_widgets.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../auth/providers/business_provider.dart';
import '../providers/organization_provider.dart';
import 'widgets/organization_branches_section.dart';
import 'widgets/organization_members_section.dart';
import 'widgets/organization_rental_rules_tab.dart';

export 'widgets/organization_branches_section.dart' show AddBranchBottomSheet;

class ManageOrganizationScreen extends ConsumerStatefulWidget {
  final int businessId;
  final String businessName;
  final int initialTabIndex;

  const ManageOrganizationScreen({
    super.key,
    required this.businessId,
    required this.businessName,
    this.initialTabIndex = 0,
  });

  @override
  ConsumerState<ManageOrganizationScreen> createState() =>
      _ManageOrganizationScreenState();
}

class _ManageOrganizationScreenState
    extends ConsumerState<ManageOrganizationScreen>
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
    Future.microtask(() {
      ref
          .read(organizationProvider.notifier)
          .loadOrganization(
            widget.businessId,
            businessName: widget.businessName,
          );
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _openAddBranchSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddBranchBottomSheet(businessId: widget.businessId),
    );
  }

  void _openEditBranchSheet(
    BuildContext context,
    Map<String, dynamic> branch,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddBranchBottomSheet(
        businessId: widget.businessId,
        branchToEdit: branch,
      ),
    );
  }

  void _openInviteMemberSheet(BuildContext context, List<dynamic> branches) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => InviteMemberBottomSheet(
        businessId: widget.businessId,
        branches: branches,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final orgState = ref.watch(organizationProvider);
    final bizState = ref.watch(businessProvider);
    final isOwnerOrAdmin = orgState.isOwnerOrAdmin;
    final liveStoreName =
        (normalizeEntityId(bizState.activeBusinessId) ==
                    normalizeEntityId(widget.businessId) &&
                bizState.resolvedStoreName.isNotEmpty)
            ? bizState.resolvedStoreName
            : widget.businessName;

    return Scaffold(
      backgroundColor: AirySettingsColors.canvas,
      appBar: RentCoreAppBar(
        showBottomBorder: true,
        titleWidget: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(liveStoreName, style: AppTextStyles.pageHeader),
            const Text(
              'Kelola Cabang & Tim',
              style: TextStyle(
                color: AirySettingsColors.inkSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.refresh_rounded,
              color: AirySettingsColors.obsidian,
            ),
            tooltip: 'Segarkan',
            onPressed: () => ref.read(organizationProvider.notifier).refresh(),
          ),
        ],
      ),
      body: Column(
        children: [
          // Segmented Pill Tab Control
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Container(
              height: 40,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AirySettingsColors.pillSurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: AnimatedBuilder(
                animation: _tabController,
                builder: (context, _) {
                  final tabs = [
                    'Cabang (${orgState.branches.length})',
                    'Tim & Staf (${orgState.members.length})',
                    'Kebijakan',
                  ];
                  return Row(
                    children: List.generate(tabs.length, (index) {
                      final isSelected = _tabController.index == index;
                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _tabController.animateTo(index),
                          child: Container(
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AirySettingsColors.canvas
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                              boxShadow: isSelected
                                  ? const [
                                      BoxShadow(
                                        color: Color(0x140F172A),
                                        blurRadius: 4,
                                        offset: Offset(0, 1),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Text(
                              tabs[index],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: isSelected
                                    ? AirySettingsColors.obsidian
                                    : AirySettingsColors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
            ),
          ),
          airyHairlineDivider(),

          // If restricted staff: show view-only notice
          if (!isOwnerOrAdmin && !orgState.isLoading)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: Color(0xFFB45309),
                      size: 18,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Mode Lihat: Penambahan cabang, staf, dan perubahan kebijakan hanya dapat dilakukan oleh Owner atau Admin.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF92400E),
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Main Tabs
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                OrganizationBranchesTab(
                  orgState: orgState,
                  onEditBranch: _openEditBranchSheet,
                ),
                OrganizationMembersTab(orgState: orgState),
                OrganizationRentalRulesTab(
                  businessId: widget.businessId,
                  initialRules: orgState.rentalRules,
                  isOwnerOrAdmin: isOwnerOrAdmin,
                  isOwner: orgState.userRole == 'owner',
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: isOwnerOrAdmin
          ? AnimatedBuilder(
              animation: _tabController,
              builder: (context, _) {
                if (_tabController.index == 2) {
                  return const SizedBox.shrink();
                }
                final isBranchesTab = _tabController.index == 0;
                return airyStickyFooter(
                  child: airyPrimaryCta(
                    height: 46,
                    label: isBranchesTab ? '+ Tambah Cabang' : '+ Undang Staf',
                    onPressed: () {
                      if (isBranchesTab) {
                        _openAddBranchSheet(context);
                      } else {
                        _openInviteMemberSheet(context, orgState.branches);
                      }
                    },
                  ),
                );
              },
            )
          : null,
    );
  }
}
