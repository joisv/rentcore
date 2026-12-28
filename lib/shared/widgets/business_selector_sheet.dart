import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/string_formatter.dart';
import '../../features/auth/providers/business_provider.dart';
import '../../features/onboarding/presentation/business_setup_wizard_screen.dart';
import '../../features/organization/presentation/manage_organization_screen.dart';

class BusinessSelectorSheet extends ConsumerStatefulWidget {
  const BusinessSelectorSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const BusinessSelectorSheet(),
    );
  }

  @override
  ConsumerState<BusinessSelectorSheet> createState() => _BusinessSelectorSheetState();
}

class _BusinessSelectorSheetState extends ConsumerState<BusinessSelectorSheet> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(businessProvider.notifier).refreshSilently();
      }
    });
  }

  void _openOnboardingDialog() {
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const BusinessSetupWizardScreen(),
      ),
    );
  }

  void _openAddBranchSheet(int businessId) {
    final navigator = Navigator.of(context);
    navigator.pop();
    showModalBottomSheet(
      context: navigator.context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddBranchBottomSheet(businessId: businessId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final businessState = ref.watch(businessProvider);
    final businesses = businessState.businesses;

    Map<String, dynamic>? activeBiz;
    if (businesses.isNotEmpty) {
      final activeBizKey = normalizeEntityId(businessState.activeBusinessId);
      if (activeBizKey != null) {
        activeBiz = businesses
            .whereType<Map>()
            .map((b) => Map<String, dynamic>.from(b))
            .firstWhere(
              (b) => normalizeEntityId(b['id']) == activeBizKey,
              orElse: () => Map<String, dynamic>.from(businesses.first as Map),
            );
      } else {
        activeBiz = Map<String, dynamic>.from(businesses.first as Map);
      }
    }
    final activeRole = (activeBiz?['role'] ?? '').toString();
    final activeBizId = parseEntityIntId(activeBiz?['id']);
    final canAddBranch = activeBizId != null &&
        (activeRole == 'owner' || activeRole == 'admin');

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFFFFFF),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: Padding(
            padding: EdgeInsets.only(
              top: 12,
              left: 20,
              right: 20,
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Pilih Cabang',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    if (canAddBranch || businesses.isEmpty) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () {
                          if (canAddBranch) {
                            _openAddBranchSheet(activeBizId);
                          } else {
                            _openOnboardingDialog();
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Text(
                            '+ Tambah',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),

                // Error alert
                if (businessState.error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.dangerLight,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.danger.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.danger,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            businessState.error!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              ref.read(businessProvider.notifier).refresh(),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text(
                            'Coba Lagi',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Business & Branch Flat List
                if (businesses.isEmpty && businessState.error == null)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.storefront_outlined,
                          size: 40,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Belum Terhubung ke Usaha Rental',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Daftarkan bisnis rental Anda sekarang untuk mulai mengelola perangkat dan booking.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: _openOnboardingDialog,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Daftarkan Usaha Baru'),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: businesses.length,
                      separatorBuilder: (_, _) => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Divider(height: 1, color: Color(0xFFF1F5F9)),
                      ),
                      itemBuilder: (context, index) {
                        final biz = businesses[index] as Map<String, dynamic>;
                        return _buildWorkspaceSection(
                          context,
                          biz: biz,
                          businessState: businessState,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  const SizedBox(height: 4),
                  InkWell(
                    onTap: _openOnboardingDialog,
                    borderRadius: BorderRadius.circular(10),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 20,
                            color: Color(0xFF0F172A),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Buat Usaha / Bisnis Baru',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatWorkspaceRole(String role) {
    switch (role.toLowerCase()) {
      case 'owner':
        return 'Owner';
      case 'admin':
        return 'Admin';
      default:
        return 'Staff';
    }
  }

  Widget _buildWorkspaceSection(
    BuildContext context, {
    required Map<String, dynamic> biz,
    required BusinessState businessState,
  }) {
    final isSelected = normalizeEntityId(biz['id']) ==
        normalizeEntityId(businessState.activeBusinessId);
    final role = resolveBusinessRole(biz);
    final branches = (biz['branches'] as List<dynamic>?) ?? [];
    final canManageOrg = role == 'owner' || role == 'admin';
    final rawBizName = (biz['name']?.toString() ?? '').trim();
    final displayBizName = rawBizName.isNotEmpty ? rawBizName : 'Usaha Rental';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Workspace header line
        Row(
          children: [
            Expanded(
              child: Text(
                '$displayBizName • ${branches.length} Cabang',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF64748B),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _formatWorkspaceRole(role),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (role == 'owner' && branches.length > 1)
          _buildBranchRow(
            icon: Icons.corporate_fare_outlined,
            title: 'Semua Cabang (Konsolidasi)',
            tag: 'SEMUA',
            subtitle: 'Laporan & analitik gabungan seluruh cabang',
            isActive: isSelected && businessState.activeBranchId == null,
            onTap: () async {
              final bizNotifier = ref.read(businessProvider.notifier);
              Navigator.pop(context);
              await bizNotifier.selectContext(
                business: biz,
                isConsolidated: true,
              );
            },
          ),

        ...branches.map((b) {
          final branchMap = Map<String, dynamic>.from(b as Map);
          final activeBranchId =
              businessState.activeBranch?['id'] ?? businessState.activeBranchId;
          final isBranchActive = isSelected &&
              normalizeEntityId(branchMap['id']) ==
                  normalizeEntityId(activeBranchId);
          final isCentral = branchMap['is_central'] == true;
          final code = branchMap['code']?.toString().trim() ?? '';
          final city = branchMap['city']?.toString().trim() ?? '';
          final address = branchMap['address']?.toString().trim() ?? '';
          final location = city.isNotEmpty ? city : address;
          final formattedBranchName = formatTitleCase(
            branchMap['name']?.toString() ?? '',
          );

          return _buildBranchRow(
            icon: isCentral ? Icons.hub_outlined : Icons.store_outlined,
            title: formattedBranchName,
            code: code.isNotEmpty ? code : null,
            tag: isCentral ? 'PUSAT' : null,
            subtitle: location.isNotEmpty ? formatTitleCase(location) : null,
            isActive: isBranchActive,
            onTap: () async {
              final bizNotifier = ref.read(businessProvider.notifier);
              Navigator.pop(context);
              await bizNotifier.selectContext(
                business: biz,
                branch: branchMap,
              );
            },
          );
        }),

        if (canManageOrg) ...[
          const SizedBox(height: 6),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          InkWell(
            onTap: () async {
              final targetBizId = parseEntityIntId(biz['id']) ?? 0;
              final nav = Navigator.of(context);
              final bizNotifier = ref.read(businessProvider.notifier);
              nav.pop();
              if (!isSelected && targetBizId > 0) {
                await bizNotifier.selectContext(business: biz);
              }
              nav.push(
                MaterialPageRoute(
                  builder: (_) => ManageOrganizationScreen(
                    businessId: targetBizId,
                    businessName: displayBizName,
                  ),
                ),
              );
            },
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Kelola Tim & Cabang',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: Color(0xFF94A3B8),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMonochromePill(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: Color(0xFF475569),
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Widget _buildBranchRow({
    required IconData icon,
    required String title,
    String? code,
    String? tag,
    String? subtitle,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: 18,
                color: const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      if (code != null && code.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          code,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                      if (tag != null) ...[
                        const SizedBox(width: 6),
                        _buildMonochromePill(tag),
                      ],
                    ],
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (isActive) ...[
              const SizedBox(width: 8),
              const Icon(
                Icons.check_rounded,
                size: 20,
                color: Color(0xFF0F172A),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
