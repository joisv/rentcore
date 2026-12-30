import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/string_formatter.dart';
import '../../../../shared/widgets/business_selector_sheet.dart';
import '../../../auth/presentation/user_profile_screen.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../cashier/providers/cashier_provider.dart';

class HomeAccountDrawer extends ConsumerWidget {
  final Map<String, dynamic>? user;
  final BusinessState businessState;

  const HomeAccountDrawer({
    super.key,
    required this.user,
    required this.businessState,
  });

  String _formatRoleLabel(String role, bool isSuperAdmin) {
    if (isSuperAdmin) return 'Super Admin';
    switch (role.toLowerCase()) {
      case 'owner':
        return 'Owner';
      case 'admin':
        return 'Admin';
      case 'staff':
      case 'cashier':
      default:
        return 'Kasir';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userName = user?['name']?.toString() ?? 'Kasir';
    final isSuperAdmin =
        user?['is_platform_admin'] == true || user?['role'] == 'super_admin';
    final activeRole =
        businessState.currentBusiness?['role']?.toString() ??
        user?['role']?.toString() ??
        'staff';
    final roleSubtitle = _formatRoleLabel(activeRole, isSuperAdmin);
    final branchSubtitle = businessState.resolvedStoreName.isNotEmpty
        ? (businessState.resolvedBranchName.isNotEmpty
              ? '${businessState.resolvedStoreName} • ${StringFormatters.titleCase(businessState.resolvedBranchName)}'
              : businessState.resolvedStoreName)
        : null;

    final isConsolidated = businessState.isConsolidated;
    final shiftAsync = (isConsolidated || businessState.activeBranchId == null)
        ? const AsyncValue<Map<String, dynamic>>.data(<String, dynamic>{})
        : ref.watch(currentShiftByBranchProvider(businessState.activeBranchId));
    final shiftData = shiftAsync.value;
    final shiftObj = shiftData?['shift'] ?? shiftData?['data']?['shift'];
    final hasActiveShift =
        !isConsolidated &&
        (shiftData?['has_active_shift'] == true ||
            shiftData?['is_active'] == true ||
            (shiftObj is Map &&
                (shiftObj['status'] == 'open' || shiftObj['is_active'] == true)));
    final shiftNumber = shiftObj is Map
        ? shiftObj['shift_number']?.toString()
        : null;
    final shiftEnforced =
        isShiftEnforcementEnabledFromPayload(shiftData) ??
        businessState.shiftEnforcementEnabled;

    return Drawer(
      width: (MediaQuery.sizeOf(context).width * 0.78).clamp(280.0, 360.0),
      backgroundColor: const Color(0xFFFFFFFF),
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(16)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: const BoxDecoration(
                            color: Color(0xFF0F172A),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            StringFormatters.initials(
                              userName,
                              fallback: 'RC',
                              twoLettersForSingleWord: true,
                            ),
                            style: const TextStyle(
                              color: Color(0xFFFFFFFF),
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                userName,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                roleSubtitle,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF64748B),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: isConsolidated
                                  ? const Color(0xFF64748B)
                                  : hasActiveShift
                                  ? const Color(0xFF10B981)
                                  : !shiftEnforced
                                  ? const Color(0xFF64748B)
                                  : const Color(0xFFF59E0B),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isConsolidated
                                  ? 'Mode Semua Cabang'
                                  : hasActiveShift
                                  ? 'Shift Aktif${shiftNumber != null ? ' • $shiftNumber' : ''}'
                                  : !shiftEnforced
                                  ? 'Mode Kasir Langsung'
                                  : 'Shift Kasir Belum Dibuka',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: hasActiveShift
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                    const SizedBox(height: 8),
                    if (businessState.hasMultipleBranches)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: const Icon(
                          Icons.storefront_outlined,
                          size: 20,
                          color: Color(0xFF0F172A),
                        ),
                        title: const Text(
                          'Ganti Usaha / Cabang',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        subtitle: branchSubtitle != null
                            ? Text(
                                branchSubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF64748B),
                                ),
                              )
                            : null,
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: Color(0xFF94A3B8),
                        ),
                        onTap: () {
                          final parentNavigatorContext = Navigator.of(
                            context,
                          ).context;
                          Navigator.pop(context);
                          BusinessSelectorSheet.show(parentNavigatorContext);
                        },
                      ),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: const Icon(
                        Icons.person_outline_rounded,
                        size: 20,
                        color: Color(0xFF0F172A),
                      ),
                      title: const Text(
                        'Profil Pengguna',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: Color(0xFF94A3B8),
                      ),
                      onTap: () {
                        final nav = Navigator.of(context);
                        nav.pop();
                        nav.push(
                          MaterialPageRoute(
                            builder: (_) => const UserProfileScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(
                  Icons.logout_rounded,
                  size: 20,
                  color: Color(0xFFDC2626),
                ),
                title: const Text(
                  'Keluar Akun',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFDC2626),
                  ),
                ),
                onTap: () async {
                  final authNotifier = ref.read(authProvider.notifier);
                  Navigator.pop(context);
                  await authNotifier.logout();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
