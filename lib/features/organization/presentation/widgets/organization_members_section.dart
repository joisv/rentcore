import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/skeleton_loading.dart';
import '../../../../shared/widgets/airy_settings_widgets.dart';
import '../../../auth/providers/business_provider.dart';
import '../../providers/organization_provider.dart';
import 'organization_branches_section.dart';
import 'organization_resignation_review.dart';

/// Tab 2 of ManageOrganizationScreen: team members, branch reassignment, Manager PIN, and deactivation.
class OrganizationMembersTab extends ConsumerWidget {
  final OrganizationState orgState;

  const OrganizationMembersTab({super.key, required this.orgState});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (orgState.isLoading && orgState.members.isEmpty) {
      return const PhysicalUnitsTabSkeleton(count: 5);
    }

    if (orgState.error != null && orgState.members.isEmpty) {
      return OrganizationTabErrorView(error: orgState.error!);
    }

    if (orgState.members.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AirySettingsColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AirySettingsColors.border),
                ),
                child: const Icon(
                  Icons.group_off_outlined,
                  size: 28,
                  color: AirySettingsColors.inkSecondary,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Belum Ada Anggota Tim',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AirySettingsColors.obsidian,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Undang kasir atau administrator bisnis Anda untuk mulai mengoperasikan counter rental.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AirySettingsColors.inkSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final showBanner =
        orgState.isOwnerOrAdmin && orgState.pendingResignations.isNotEmpty;

    return RefreshIndicator(
      color: AirySettingsColors.obsidian,
      onRefresh: () => ref.read(organizationProvider.notifier).refresh(),
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: orgState.members.length + (showBanner ? 1 : 0),
        separatorBuilder: (_, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: airyHairlineDivider(),
        ),
        itemBuilder: (context, index) {
          if (showBanner && index == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: PendingResignationBanner(
                orgState: orgState,
                onReviewFirst: () {
                  final first =
                      orgState.pendingResignations.first
                          as Map<String, dynamic>;
                  final member =
                      orgState.members
                              .where(
                                (m) => m['id'] == first['business_member_id'],
                              )
                              .firstOrNull
                          as Map<String, dynamic>?;
                  OrganizationResignationActions.showReviewDialog(
                    context,
                    ref,
                    first,
                    member ?? {},
                  );
                },
              ),
            );
          }

          final memberIndex = showBanner ? index - 1 : index;
          final member = orgState.members[memberIndex] as Map<String, dynamic>;
          final user = (member['user'] as Map<String, dynamic>?) ?? {};
          final role = (member['role'] ?? 'staff').toString();
          final name = user['name'] ?? 'Pengguna';
          final email = user['email'] ?? '';
          final branchMembers =
              (member['branch_members'] as List<dynamic>?) ?? [];
          final pendingResignation =
              orgState.pendingResignations
                      .where((r) => r['user_id'] == user['id'])
                      .firstOrNull
                  as Map<String, dynamic>?;

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: pendingResignation != null
                          ? const Color(0xFFB45309)
                          : AirySettingsColors.obsidian,
                      child: Text(
                        (name.isNotEmpty ? name[0] : 'U').toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14.5,
                              color: AirySettingsColors.obsidian,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AirySettingsColors.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _buildRoleBadge(role),
                    if (pendingResignation != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: Key('member_resign_badge_${user['id']}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.hourglass_top_rounded,
                              size: 10,
                              color: Color(0xFFB45309),
                            ),
                            SizedBox(width: 3),
                            Text(
                              'Pengajuan Resign',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFB45309),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (orgState.isOwnerOrAdmin &&
                        role.toLowerCase() != 'owner') ...[
                      const SizedBox(width: 2),
                      PopupMenuButton<String>(
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          size: 20,
                          color: AirySettingsColors.inkSecondary,
                        ),
                        padding: EdgeInsets.zero,
                        onSelected: (val) {
                          if (val == 'review_resignation') {
                            OrganizationResignationActions.showReviewDialog(
                              context,
                              ref,
                              pendingResignation!,
                              member,
                            );
                          } else if (val == 'reassign') {
                            _showReassignBranchDialog(
                              context,
                              ref,
                              member,
                              orgState.branches,
                            );
                          } else if (val == 'pin') {
                            _showSetManagerPinDialog(context, ref, member);
                          } else if (val == 'deactivate') {
                            _confirmDeactivateMember(context, ref, member);
                          }
                        },
                        itemBuilder: (ctx) => [
                          if (pendingResignation != null)
                            const PopupMenuItem(
                              value: 'review_resignation',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.assignment_ind_outlined,
                                    size: 18,
                                    color: Color(0xFFD97706),
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Tinjau Resign',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF92400E),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const PopupMenuItem(
                            value: 'reassign',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 18,
                                  color: AppColors.obsidian,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Pindah Cabang',
                                  style: TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'pin',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.pin_rounded,
                                  size: 18,
                                  color: AppColors.obsidian,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Atur PIN Manager',
                                  style: TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'deactivate',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.person_remove_rounded,
                                  size: 18,
                                  color: AppColors.danger,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Nonaktifkan',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.danger,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(left: 54),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.storefront_outlined,
                        size: 13.5,
                        color: AirySettingsColors.inkSecondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _formatAssignedBranches(role, branchMembers),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AirySettingsColors.inkSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (orgState.isOwnerOrAdmin && pendingResignation != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 54, top: 10),
                    child: InlineResignationCardActions(
                      resignation: pendingResignation,
                      staffName: name,
                      isSubmitting: orgState.isSubmitting,
                      onReject: (requestId) =>
                          OrganizationResignationActions.promptRejectDialog(
                            context,
                            ref,
                            requestId,
                            name,
                          ),
                      onApprove: (requestId) =>
                          OrganizationResignationActions.confirmApproveDialog(
                            context,
                            ref,
                            requestId,
                            name,
                            '',
                          ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  static Widget _buildRoleBadge(String role) {
    Color badgeColor;
    String label;

    switch (role.toLowerCase()) {
      case 'owner':
        badgeColor = Colors.purple;
        label = 'OWNER';
        break;
      case 'admin':
        badgeColor = AppColors.info;
        label = 'ADMIN';
        break;
      default:
        badgeColor = AppColors.success;
        label = 'STAFF';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: badgeColor,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  static String _formatAssignedBranches(
    String role,
    List<dynamic> branchMembers,
  ) {
    if (role.toLowerCase() == 'owner' || role.toLowerCase() == 'admin') {
      return 'Akses Penuh (Semua Cabang)';
    }

    if (branchMembers.isEmpty) {
      return 'Belum Ditugaskan ke Cabang Tertentu';
    }

    final branchNames = branchMembers
        .map((bm) {
          final b = (bm as Map<String, dynamic>)['branch'];
          return b != null ? (b['name'] ?? '') : '';
        })
        .where((n) => n.isNotEmpty)
        .toList();

    return 'Ditugaskan di: ${branchNames.join(', ')}';
  }

  static void _showReassignBranchDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> member,
    List<dynamic> branches,
  ) {
    final memberId = member['id'] as int;
    final user = (member['user'] as Map<String, dynamic>?) ?? {};
    final name = user['name'] ?? 'Staf';
    final branchMembers = (member['branch_members'] as List<dynamic>?) ?? [];
    final currentBranchId = branchMembers.isNotEmpty
        ? (branchMembers.first as Map<String, dynamic>)['affiliate_id'] as int?
        : null;

    int? selectedToBranchId;
    var reasonText = '';

    final availableBranches = branches.where((b) {
      final bId = b['id'] as int?;
      return bId != null && bId != currentBranchId;
    }).toList();

    if (availableBranches.isNotEmpty) {
      selectedToBranchId = availableBranches.first['id'] as int;
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Row(
            children: [
              const Icon(Icons.swap_horiz_rounded, color: AppColors.obsidian),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Pindah Cabang: $name',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pilih cabang tujuan baru untuk staf ini:',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              if (availableBranches.isEmpty)
                const Text(
                  'Tidak ada cabang lain yang tersedia di bisnis ini.',
                  style: TextStyle(color: AppColors.danger, fontSize: 13),
                )
              else
                DropdownButtonFormField<int>(
                  initialValue: selectedToBranchId,
                  decoration: InputDecoration(
                    labelText: 'Cabang Tujuan',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  items: availableBranches.map((b) {
                    final bId = b['id'] as int;
                    final bName = b['name'] ?? 'Cabang #$bId';
                    final bCode = b['code'] ?? '';
                    return DropdownMenuItem<int>(
                      value: bId,
                      child: Text('$bName ($bCode)'),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() => selectedToBranchId = val);
                    }
                  },
                ),
              const SizedBox(height: 14),
              TextField(
                onChanged: (val) => reasonText = val,
                decoration: InputDecoration(
                  labelText: 'Alasan Pemindahan (Opsional)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.obsidian,
                foregroundColor: Colors.white,
              ),
              onPressed: selectedToBranchId == null
                  ? null
                  : () async {
                      Navigator.pop(ctx);
                      final success = await ref
                          .read(organizationProvider.notifier)
                          .reassignMemberBranch(
                            memberId: memberId,
                            fromBranchId: currentBranchId,
                            toBranchId: selectedToBranchId!,
                            reason: reasonText.trim(),
                          );

                      if (context.mounted) {
                        final orgState = ref.read(organizationProvider);
                        if (success) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Penugasan $name berhasil dipindahkan.',
                              ),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        } else if (orgState.error != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(orgState.error!),
                              backgroundColor: AppColors.danger,
                            ),
                          );
                        }
                      }
                    },
              child: const Text('Pindahkan'),
            ),
          ],
        ),
      ),
    );
  }

  static void _showSetManagerPinDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> member,
  ) {
    final memberId = member['id'] as int;
    final user = (member['user'] as Map<String, dynamic>?) ?? {};
    final name = user['name'] ?? 'Staf';
    final branchMembers = (member['branch_members'] as List<dynamic>?) ?? [];
    int? assignedBranchId;
    for (final rawBm in branchMembers) {
      if (rawBm is Map) {
        final nestedBranch = rawBm['branch'] ?? rawBm['affiliate'];
        final rawId =
            rawBm['affiliate_id'] ??
            rawBm['branch_id'] ??
            (nestedBranch is Map ? nestedBranch['id'] : null);
        final parsed = rawId is num
            ? rawId.toInt()
            : int.tryParse(rawId?.toString().trim() ?? '');
        if (parsed != null) {
          assignedBranchId = parsed;
          break;
        }
      }
    }
    assignedBranchId ??= int.tryParse(
      (member['affiliate_id'] ??
              member['branch_id'] ??
              user['affiliate_id'] ??
              user['branch_id'] ??
              '')
          .toString()
          .trim(),
    );
    // Prioritize the staff member's assigned branch so an Owner viewing another
    // branch (e.g. Cabang Pusat) still configures the PIN under the staff's branch.
    final effectiveBranchId =
        assignedBranchId ?? ref.read(businessProvider).activeBranchId;
    var pinText = '';
    String? pinError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          actionsOverflowButtonSpacing: 8,
          title: Row(
            children: [
              const Icon(Icons.pin_rounded, color: AppColors.obsidian),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Atur PIN Manager: $name',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'PIN Manager digunakan untuk otorisasi pengeluaran kas di atas ambang batas dan pembatalan transaksi.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('member_manager_pin_field'),
                  onChanged: (val) {
                    pinText = val;
                    if (pinError != null) {
                      setDialogState(() => pinError = null);
                    }
                  },
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  maxLength: 6,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'PIN 6-Digit Angka',
                    hintText: 'Contoh: 012345',
                    errorText: pinError,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Batal'),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    Navigator.pop(ctx);
                    final success = await ref
                        .read(organizationProvider.notifier)
                        .revokeManagerPin(
                          memberId,
                          branchId: effectiveBranchId,
                        );
                    if (!context.mounted) return;
                    if (success) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('PIN Manager $name berhasil dicabut.'),
                        ),
                      );
                    } else {
                      final err = ref.read(organizationProvider).error;
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(err ?? 'Gagal mencabut PIN Manager.'),
                          backgroundColor: AppColors.danger,
                        ),
                      );
                    }
                  },
                  child: const Text('Cabut PIN'),
                ),
                ElevatedButton(
                  key: const Key('save_member_manager_pin_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.obsidian,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final pin = pinText.trim();
                    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
                      setDialogState(
                        () => pinError = 'PIN harus tepat 6 digit angka.',
                      );
                      return;
                    }
                    Navigator.pop(ctx);
                    final success = await ref
                        .read(organizationProvider.notifier)
                        .setManagerPin(
                          memberId: memberId,
                          pin: pin,
                          branchId: effectiveBranchId,
                        );

                    if (context.mounted) {
                      if (success) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'PIN Manager $name berhasil disimpan.',
                            ),
                            backgroundColor: AppColors.success,
                          ),
                        );
                      } else {
                        final err = ref.read(organizationProvider).error;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(err ?? 'Gagal menyimpan PIN.'),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    }
                  },
                  child: const Text('Simpan PIN'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static void _confirmDeactivateMember(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> member,
  ) {
    final memberId = member['id'] as int;
    final user = (member['user'] as Map<String, dynamic>?) ?? {};
    final name = user['name'] ?? 'Staf';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.danger),
            SizedBox(width: 10),
            Text(
              'Nonaktifkan Staf?',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ],
        ),
        content: Text(
          'Apakah Anda yakin ingin menonaktifkan $name dari bisnis ini? '
          'Staf tidak akan dapat mengakses data bisnis lagi. Riwayat transaksi sebelumnya tetap tersimpan aman.',
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final success = await ref
                  .read(organizationProvider.notifier)
                  .removeMember(memberId);

              if (context.mounted) {
                if (success) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('$name berhasil dinonaktifkan.'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                } else {
                  final err = ref.read(organizationProvider).error;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(err ?? 'Gagal menonaktifkan staf.'),
                      backgroundColor: AppColors.danger,
                    ),
                  );
                }
              }
            },
            child: const Text('Nonaktifkan'),
          ),
        ],
      ),
    );
  }
}

/// Modal bottom sheet for inviting a new staff or admin member.
class InviteMemberBottomSheet extends ConsumerStatefulWidget {
  final int businessId;
  final List<dynamic> branches;

  const InviteMemberBottomSheet({
    super.key,
    required this.businessId,
    required this.branches,
  });

  @override
  ConsumerState<InviteMemberBottomSheet> createState() =>
      _InviteMemberBottomSheetState();
}

class _InviteMemberBottomSheetState
    extends ConsumerState<InviteMemberBottomSheet> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _nameController = TextEditingController();
  String _selectedRole = 'staff';
  final Set<int> _selectedBranchIds = {};
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    for (final b in widget.branches) {
      if (b['id'] != null) {
        _selectedBranchIds.add(b['id'] as int);
      }
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _errorMessage = null);

    final success = await ref
        .read(organizationProvider.notifier)
        .inviteMember(
          email: _emailController.text.trim().toLowerCase(),
          name: _nameController.text.trim().isNotEmpty
              ? _nameController.text.trim()
              : null,
          role: _selectedRole,
          branchIds:
              _selectedRole == 'staff' ? _selectedBranchIds.toList() : null,
        );

    if (mounted) {
      if (success) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Staf berhasil diundang ke bisnis rental!'),
            backgroundColor: AppColors.success,
          ),
        );
      } else {
        final err =
            ref.read(organizationProvider).error ?? 'Gagal mengundang staf.';
        setState(() => _errorMessage = err);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSubmitting = ref.watch(organizationProvider).isSubmitting;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 28,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Row(
                children: [
                  Icon(
                    Icons.person_add_alt_1_rounded,
                    color: AppColors.obsidian,
                    size: 24,
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Undang Anggota / Staf Baru',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.danger,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email Akun Google Staf *',
                  hintText: 'staf@gmail.com',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Email wajib diisi';
                  }
                  if (!val.contains('@') || !val.contains('.')) {
                    return 'Format email tidak valid';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Nama Lengkap (Opsional)',
                  hintText: 'Contoh: Budi Santoso',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Peran & Hak Akses',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _buildRoleChoice(
                      role: 'staff',
                      title: 'Staff Kasir',
                      subtitle: 'Operasional & rental',
                      icon: Icons.point_of_sale_rounded,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildRoleChoice(
                      role: 'admin',
                      title: 'Admin Bisnis',
                      subtitle: 'Katalog & inventaris',
                      icon: Icons.admin_panel_settings_rounded,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_selectedRole == 'staff' && widget.branches.isNotEmpty) ...[
                const Text(
                  'Penugasan Cabang Operasional',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    children: widget.branches.map((b) {
                      final bId = b['id'] as int;
                      final bName = b['name'] ?? '';
                      final isSelected = _selectedBranchIds.contains(bId);

                      return CheckboxListTile(
                        dense: true,
                        activeColor: AppColors.obsidian,
                        title: Text(
                          bName,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        value: isSelected,
                        onChanged: (checked) {
                          setState(() {
                            if (checked == true) {
                              _selectedBranchIds.add(bId);
                            } else {
                              _selectedBranchIds.remove(bId);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.obsidian,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: isSubmitting ? null : _submit,
                child: isSubmitting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'Kirim Undangan Staf',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoleChoice({
    required String role,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final isSelected = _selectedRole == role;

    return InkWell(
      onTap: () => setState(() => _selectedRole = role),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.obsidian : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.obsidian : AppColors.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: isSelected ? Colors.white : AppColors.obsidian,
                ),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: isSelected ? Colors.white : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 10,
                color: isSelected ? Colors.white70 : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
