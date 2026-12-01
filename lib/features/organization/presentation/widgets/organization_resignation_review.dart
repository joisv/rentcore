import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../shared/widgets/airy_settings_widgets.dart';
import '../../../notifications/providers/notification_provider.dart';
import '../../providers/organization_provider.dart';

/// Banner alerting Owners/Admins of pending staff resignation requests.
class PendingResignationBanner extends StatelessWidget {
  final OrganizationState orgState;
  final VoidCallback onReviewFirst;

  const PendingResignationBanner({
    super.key,
    required this.orgState,
    required this.onReviewFirst,
  });

  @override
  Widget build(BuildContext context) {
    final count = orgState.pendingResignations.length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.notification_important_rounded,
            color: Color(0xFFB45309),
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count Permohonan Resign Menunggu Peninjauan',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Tinjau dan proses permohonan pengunduran diri staf.',
                  style: TextStyle(fontSize: 11, color: Color(0xFF92400E)),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: onReviewFirst,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              elevation: 0,
            ),
            child: const Text(
              'Tinjau',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline Approve / Reject action strip rendered on a member row with a pending resignation.
class InlineResignationCardActions extends StatelessWidget {
  final Map<String, dynamic> resignation;
  final String staffName;
  final bool isSubmitting;
  final void Function(int requestId) onReject;
  final void Function(int requestId) onApprove;

  const InlineResignationCardActions({
    super.key,
    required this.resignation,
    required this.staffName,
    required this.isSubmitting,
    required this.onReject,
    required this.onApprove,
  });

  @override
  Widget build(BuildContext context) {
    final requestId = (resignation['id'] as num?)?.toInt();
    if (requestId == null) return const SizedBox.shrink();
    final reason = (resignation['reason'] ?? '').toString().trim();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AirySettingsColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AirySettingsColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reason.isNotEmpty) ...[
            Text(
              'Alasan: "$reason"',
              style: const TextStyle(
                fontSize: 12,
                color: AirySettingsColors.inkSecondary,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: OutlinedButton(
                    key: Key('member_reject_resign_$requestId'),
                    onPressed: isSubmitting ? null : () => onReject(requestId),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AirySettingsColors.obsidian,
                      side: const BorderSide(color: AirySettingsColors.border),
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Tolak',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: ElevatedButton(
                    key: Key('member_approve_resign_$requestId'),
                    onPressed: isSubmitting ? null : () => onApprove(requestId),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AirySettingsColors.obsidian,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Setujui',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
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
}

/// Dialog & submission coordinator for reviewing staff resignation requests.
class OrganizationResignationActions {
  const OrganizationResignationActions._();

  static Future<void> executeReview(
    BuildContext context,
    WidgetRef ref, {
    required int requestId,
    required String staffName,
    required bool approve,
    String? decisionNotes,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final success = await ref
        .read(organizationProvider.notifier)
        .reviewResignation(
          requestId,
          approve: approve,
          decisionNotes: decisionNotes,
        );
    if (!context.mounted) return;
    if (success) {
      if (ref.exists(notificationProvider)) {
        ref
            .read(notificationProvider.notifier)
            .fetchNotifications(refresh: true);
        ref.read(notificationProvider.notifier).fetchUnreadCountOnly();
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'Pengajuan resign $staffName berhasil disetujui'
                : 'Pengajuan resign $staffName ditolak',
          ),
          backgroundColor:
              approve ? AppColors.success : AirySettingsColors.obsidian,
        ),
      );
    } else {
      final err =
          ref.read(organizationProvider).error ??
          'Gagal memproses permohonan resign.';
      messenger.showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.danger),
      );
    }
  }

  static void promptRejectDialog(
    BuildContext context,
    WidgetRef ref,
    int requestId,
    String staffName,
  ) {
    final reasonController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Tolak Resign $staffName',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        content: TextField(
          controller: reasonController,
          maxLines: 2,
          decoration: InputDecoration(
            labelText: 'Catatan Penolakan (Opsional)',
            hintText: 'Contoh: Masih dibutuhkan untuk periode akhir pekan...',
            filled: true,
            fillColor: AirySettingsColors.surfaceSubtle,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AirySettingsColors.border),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Batal',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AirySettingsColors.inkSecondary,
              ),
            ),
          ),
          ElevatedButton(
            key: const Key('confirm_reject_resignation_button'),
            onPressed: () async {
              final notes = reasonController.text.trim();
              Navigator.pop(ctx);
              await executeReview(
                context,
                ref,
                requestId: requestId,
                staffName: staffName,
                approve: false,
                decisionNotes: notes,
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AirySettingsColors.obsidian,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Tolak Resign',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  static void showReviewDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> resignation,
    Map<String, dynamic> member,
  ) {
    final user =
        (member['user'] as Map<String, dynamic>?) ??
        (resignation['user'] as Map<String, dynamic>?) ??
        {};
    final name = user['name'] ?? 'Staf';
    final email = user['email'] ?? '';
    final reason = resignation['reason'] ?? 'Tidak ada alasan dicantumkan.';
    final decisionNotesController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.assignment_late_outlined,
                color: Color(0xFFB45309),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Tinjau Permohonan Resign',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Alasan Pengunduran Diri:',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '"$reason"',
                      style: const TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: decisionNotesController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Catatan Keputusan (Opsional)',
                  hintText: 'Pesan untuk staf...',
                  hintStyle: const TextStyle(fontSize: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Menyetujui resign akan mencabut seluruh akses cabang staf ini secara permanen. '
                'Riwayat transaksi terdahulu tetap tersimpan.',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Tutup',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          OutlinedButton(
            onPressed: () async {
              final notes = decisionNotesController.text.trim();
              Navigator.pop(ctx);
              await executeReview(
                context,
                ref,
                requestId: resignation['id'] as int,
                staffName: name,
                approve: false,
                decisionNotes: notes,
              );
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.danger,
              side: const BorderSide(color: AppColors.danger),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Tolak'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              confirmApproveDialog(
                context,
                ref,
                resignation['id'] as int,
                name,
                decisionNotesController.text.trim(),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              elevation: 0,
            ),
            child: const Text(
              'Setujui Resign',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  static void confirmApproveDialog(
    BuildContext context,
    WidgetRef ref,
    int requestId,
    String staffName,
    String decisionNotes,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: AppColors.danger,
              size: 22,
            ),
            SizedBox(width: 8),
            Text(
              'Konfirmasi Persetujuan',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ],
        ),
        content: Text(
          'Apakah Anda yakin ingin menyetujui pengunduran diri $staffName? '
          'Akses staf ke seluruh cabang rental akan langsung dicabut seketika.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Batal',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await executeReview(
                context,
                ref,
                requestId: requestId,
                staffName: staffName,
                approve: true,
                decisionNotes: decisionNotes,
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              elevation: 0,
            ),
            child: const Text(
              'Ya, Setujui & Cabut Akses',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
