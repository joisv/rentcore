import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/debounced_search_controller.dart';
import '../../../core/utils/idempotency_helper.dart';
import '../../../core/utils/string_formatter.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../shared/widgets/airy_filter_pill.dart';
import '../../../shared/widgets/branch_target_dropdown.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';
import '../../bookings/presentation/rental_queue_actions.dart';
import '../../bookings/providers/booking_provider.dart';
import '../providers/transfer_provider.dart';

part 'widgets/transfer_initiate_sheets.dart';

String _formatBranchDisplayName(String? raw, {String fallback = 'Pusat'}) {
  final trimmed = (raw ?? '').trim();
  if (trimmed.isEmpty) return fallback;
  return StringFormatters.titleCase(trimmed);
}

class TransfersScreen extends ConsumerStatefulWidget {
  const TransfersScreen({super.key});

  @override
  ConsumerState<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends ConsumerState<TransfersScreen> {
  static const int _pageSize = 50;

  final List<Map<String, dynamic>> _extraTransfers = [];
  int _currentPage = 1;
  bool? _hasMore;
  bool _isLoadingMore = false;
  String? _lastScopeKey;

  void _resetPagination() {
    _extraTransfers.clear();
    _currentPage = 1;
    _hasMore = null;
    _isLoadingMore = false;
  }

  void _invalidateAllInventoryAndTransfers() {
    _resetPagination();
    ref.invalidate(transfersListProvider);
    RentalQueueActions.invalidatePostTransactionProviders(ref);
  }

  Future<void> _loadMoreTransfers(
    List<Map<String, dynamic>> pageOneTransfers,
  ) async {
    if (_isLoadingMore || _hasMore == false) return;
    final requestScopeKey = _lastScopeKey;
    setState(() => _isLoadingMore = true);
    try {
      final bizState = ref.read(businessProvider);
      final direction = ref.read(selectedTransferDirectionProvider);
      final status = ref.read(selectedTransferStatusProvider);
      final repo = ref.read(transferRepositoryProvider);

      final nextPage = _currentPage + 1;
      final res = await repo.fetchTransfersPaginated(
        direction: direction == 'all' ? null : direction,
        status: status,
        branchId: bizState.activeBranchId,
        allBranches: bizState.isConsolidated,
        page: nextPage,
        perPage: _pageSize,
      );
      if (!mounted || _lastScopeKey != requestScopeKey) return;

      final existingIds = <dynamic>{
        for (final t in pageOneTransfers)
          if (t['id'] != null) t['id'],
        for (final t in _extraTransfers)
          if (t['id'] != null) t['id'],
      };
      final uniqueNew = res.items.where((item) {
        final id = item['id'];
        return id == null || existingIds.add(id);
      }).toList();

      setState(() {
        _currentPage = nextPage;
        _hasMore = res.hasMore && uniqueNew.isNotEmpty;
        _extraTransfers.addAll(uniqueNew);
        _isLoadingMore = false;
      });
    } catch (e) {
      if (!mounted || _lastScopeKey != requestScopeKey) return;
      setState(() => _isLoadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Gagal memuat mutasi lainnya: ${ApiClient.extractErrorMessage(e)}',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedDirection = ref.watch(selectedTransferDirectionProvider);
    final selectedStatus = ref.watch(selectedTransferStatusProvider);
    final bizState = ref.watch(businessProvider);
    final scopeKey =
        '${bizState.activeBusinessId}|${bizState.activeBranchId}|$selectedDirection|$selectedStatus';
    if (_lastScopeKey != null && _lastScopeKey != scopeKey) {
      _resetPagination();
    }
    _lastScopeKey = scopeKey;

    final transfersAsync = ref.watch(transfersListProvider);

    final authState = ref.watch(authProvider);
    final currentUserId = authState.user?['id']?.toString();
    final currentBiz = bizState.businesses
        .whereType<Map>()
        .where(
          (b) =>
              normalizeEntityId(b['id']) ==
              normalizeEntityId(bizState.activeBusinessId),
        )
        .firstOrNull;
    final userRole = currentBiz?['role']?.toString() ?? authState.user?['role']?.toString() ?? 'staff';
    final isOwner = userRole == 'owner';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: RentCoreAppBar(
        backgroundColor: Colors.white,
        title: 'Mutasi Unit Antar Cabang',
        actions: [
          IconButton(
            key: const Key('transfers_refresh_button'),
            icon: const Icon(
              Icons.refresh_rounded,
              color: Color(0xFF475569),
              size: 22,
            ),
            tooltip: 'Segarkan',
            onPressed: () {
              setState(_resetPagination);
              ref.invalidate(transfersListProvider);
            },
          ),
        ],
      ),
      floatingActionButton: _buildPrimaryActionButton(context),
      body: Column(
        children: [
          // Direction Segmented Pill Switcher
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  _buildDirectionSegment('all', 'Semua', selectedDirection),
                  _buildDirectionSegment('inbound', 'Masuk', selectedDirection),
                  _buildDirectionSegment('outbound', 'Keluar', selectedDirection),
                ],
              ),
            ),
          ),

          // Status Filter Row
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildStatusChip(null, 'Semua', selectedStatus),
                  const SizedBox(width: 8),
                  _buildStatusChip('pending', 'Menunggu', selectedStatus),
                  const SizedBox(width: 8),
                  _buildStatusChip('in_transit', 'Dikirim', selectedStatus),
                  const SizedBox(width: 8),
                  _buildStatusChip('received', 'Diterima', selectedStatus),
                  const SizedBox(width: 8),
                  _buildStatusChip('rejected', 'Ditolak', selectedStatus),
                  const SizedBox(width: 8),
                  _buildStatusChip('cancelled', 'Dibatalkan', selectedStatus),
                ],
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),

          // Content List
          Expanded(
            child: transfersAsync.when(
              loading: () => const PhysicalUnitsTabSkeleton(count: 5),
              error: (err, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline_rounded, size: 48, color: AppColors.danger),
                      const SizedBox(height: 12),
                      Text('Gagal memuat mutasi: $err', textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () => ref.invalidate(transfersListProvider),
                        child: const Text('Coba Lagi'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (transfers) {
                if (transfers.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: const Icon(
                              Icons.swap_horiz_rounded,
                              size: 32,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Belum Ada Mutasi Unit',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Gunakan tombol "Kirim Unit" di bawah untuk memindahkan stok siap sewa ke cabang lain.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final seenIds = <dynamic>{};
                final allTransfers = <Map<String, dynamic>>[];
                for (final t in [...transfers, ..._extraTransfers]) {
                  final id = t['id'];
                  if (id == null || seenIds.add(id)) {
                    allTransfers.add(t);
                  }
                }
                final showLoadMore =
                    _hasMore == true ||
                    (_hasMore == null && transfers.length >= _pageSize);

                return RefreshIndicator(
                  onRefresh: () async {
                    setState(_resetPagination);
                    ref.invalidate(transfersListProvider);
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                    itemCount: allTransfers.length + (showLoadMore ? 1 : 0),
                    separatorBuilder: (_, index) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      if (index == allTransfers.length) {
                        return OutlinedButton(
                          key: const Key('transfers_load_more_button'),
                          onPressed: _isLoadingMore
                              ? null
                              : () => _loadMoreTransfers(transfers),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(double.infinity, 44),
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0F172A),
                            side: const BorderSide(color: Color(0xFFE2E8F0)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: _isLoadingMore
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFF0F172A),
                                  ),
                                )
                              : const Text(
                                  'Muat Lebih Banyak',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        );
                      }
                      final item = allTransfers[index];
                      return _buildTransferCard(context, item, currentUserId, isOwner);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrimaryActionButton(BuildContext context) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F0F172A),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('transfer_kirim_unit_button'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showInitiateTransferSheet(context),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, color: Colors.white, size: 20),
                SizedBox(width: 8),
                Text(
                  'Kirim Unit',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    letterSpacing: -0.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDirectionSegment(String value, String label, String currentValue) {
    final isActive = value == currentValue;
    return Expanded(
      child: GestureDetector(
        key: Key('transfer_direction_$value'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          ref.read(selectedTransferDirectionProvider.notifier).setDirection(value);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          decoration: BoxDecoration(
            color: isActive ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: isActive
                ? Border.all(color: const Color(0xFFE2E8F0), width: 1)
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
              color: isActive
                  ? const Color(0xFF0F172A)
                  : const Color(0xFF64748B),
              letterSpacing: -0.1,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusChip(String? value, String label, String? currentValue) {
    return AiryFilterPill(
      key: Key('transfer_status_${value ?? 'all'}'),
      label: label,
      isSelected: value == currentValue,
      onTap: () {
        ref.read(selectedTransferStatusProvider.notifier).setStatus(value);
      },
    );
  }

  Widget _buildTransferStatusPill(int transferId, String status) {
    final (String label, Color bg, Color text) = switch (status.toLowerCase()) {
      'received' => (
        'Diterima',
        const Color(0xFFECFDF5),
        const Color(0xFF047857),
      ),
      'pending' => (
        'Menunggu',
        const Color(0xFFFFFBEB),
        const Color(0xFFB45309),
      ),
      'in_transit' => (
        'Dikirim',
        const Color(0xFFEFF6FF),
        const Color(0xFF1D4ED8),
      ),
      'rejected' => (
        'Ditolak',
        const Color(0xFFFEF2F2),
        const Color(0xFFBE123C),
      ),
      _ => (
        'Dibatalkan',
        const Color(0xFFF1F5F9),
        const Color(0xFF475569),
      ),
    };

    return Container(
      key: Key('transfer_card_status_$transferId'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: text,
        ),
      ),
    );
  }

  Widget _buildTransferCard(BuildContext context, Map<String, dynamic> item, String? currentUserId, bool isOwner) {
    final id = item['id'] as int;
    final code = item['transfer_code']?.toString() ?? 'TRF-UNKNOWN';
    final status = item['status']?.toString() ?? 'pending';
    final asset = item['asset'] as Map<String, dynamic>?;
    final model = asset?['model'] as Map<String, dynamic>?;
    final fromAffiliate = item['from_affiliate'] as Map<String, dynamic>?;
    final toAffiliate = item['to_affiliate'] as Map<String, dynamic>?;
    final fromBranchId = parseEntityIntId(
      item['from_affiliate_id'] ??
          fromAffiliate?['id'] ??
          item['branch_id'] ??
          item['affiliate_id'],
    );
    final toBranchId = parseEntityIntId(
      item['to_affiliate_id'] ?? toAffiliate?['id'],
    );
    final sender = item['sender'] as Map<String, dynamic>?;
    final receiver = item['receiver'] as Map<String, dynamic>?;
    final recipient = item['recipient'] as Map<String, dynamic>?;
    final approver = item['approver'] as Map<String, dynamic>?;
    final rejecter = item['rejecter'] as Map<String, dynamic>?;
    final notes = item['notes'] as String?;
    final rejectionReason = item['rejection_reason'] as String?;

    final recipientId = item['recipient_id']?.toString() ?? recipient?['id']?.toString();
    final senderId = item['sent_by']?.toString() ?? sender?['id']?.toString();

    // Strict Permissions:
    // Only the explicitly assigned recipient may receive!
    final isAssignedRecipient = currentUserId != null && currentUserId == recipientId;
    final isSender = currentUserId != null && currentUserId == senderId;
    final canCancel = (status == 'pending' || status == 'in_transit') && (isOwner || isSender);

    final auditParts = <String>[
      'Diajukan: ${sender?['name'] ?? 'Staff'}',
      if (approver != null) 'Disetujui: ${approver['name']}',
      if (rejecter != null) 'Ditolak: ${rejecter['name']}',
      if (receiver != null) 'Diterima: ${receiver['name']}',
    ];

    return Container(
      key: Key('transfer_card_$id'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Code & Status Pill
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  code,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: Color(0xFF0F172A),
                    letterSpacing: 0.2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              _buildTransferStatusPill(id, status),
            ],
          ),
          const SizedBox(height: 12),

          // Asset Summary Box
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.inventory_2_outlined,
                    size: 20,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        model?['name']?.toString() ?? 'Unit Inventaris',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: Color(0xFF0F172A),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Kode: ${asset?['asset_code'] ?? '-'} • SN: ${asset?['serial_number'] ?? '-'}',
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Clean Branch Transfer Route: Asal -> Tujuan
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Cabang Asal',
                      style: TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatBranchDisplayName(fromAffiliate?['name']?.toString()),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: Color(0xFF0F172A),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 32,
                height: 32,
                decoration: const BoxDecoration(
                  color: Color(0xFFF1F5F9),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.arrow_forward_rounded,
                  size: 16,
                  color: Color(0xFF475569),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      'Cabang Tujuan',
                      style: TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatBranchDisplayName(toAffiliate?['name']?.toString()),
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: Color(0xFF0F172A),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Subtle Assigned Receiver Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.person_outline_rounded,
                  size: 16,
                  color: Color(0xFF334155),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Penerima: ${recipient?['name'] ?? 'Belum ditentukan'}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF334155),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isAssignedRecipient) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFA7F3D0), width: 1),
                    ),
                    child: const Text(
                      'Anda',
                      style: TextStyle(
                        color: Color(0xFF047857),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          if (notes != null && notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Catatan: $notes',
              style: const TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: Color(0xFF64748B),
              ),
            ),
          ],

          if (rejectionReason != null && rejectionReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECDD3), width: 1),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 15, color: AppColors.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Alasan Ditolak: $rejectionReason',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Compact Audit Trail Footer
          const SizedBox(height: 10),
          Text(
            auditParts.join(' • '),
            style: const TextStyle(
              fontSize: 11.5,
              color: Color(0xFF94A3B8),
              height: 1.4,
            ),
          ),

          // Action Buttons:
          // 1. Pending Approval Actions (Owner only can approve / reject)
          if (status == 'pending') ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            const SizedBox(height: 12),
            if (isOwner)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        foregroundColor: AppColors.danger,
                        side: const BorderSide(color: Color(0xFFFECDD3), width: 1),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _showRejectTransferDialog(id, code, fromBranchId),
                      child: const Text('Tolak', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        backgroundColor: AppColors.success,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _confirmApproveTransfer(id, code, fromBranchId),
                      child: const Text('Setujui', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Menunggu persetujuan dari Business Owner.',
                      style: TextStyle(fontSize: 12, color: Color(0xFFB45309), fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (canCancel)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                      onPressed: () => _confirmCancelTransfer(id, code, fromBranchId),
                      child: const Text('Batalkan', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                ],
              ),
          ],

          // 2. In Transit Actions (Only the assigned recipient can confirm receipt!)
          if (status == 'in_transit') ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            const SizedBox(height: 12),
            Row(
              children: [
                if (canCancel)
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        foregroundColor: AppColors.danger,
                        side: const BorderSide(color: Color(0xFFFECDD3), width: 1),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _confirmCancelTransfer(id, code, fromBranchId),
                      child: const Text('Batalkan', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                  ),
                if (canCancel && isAssignedRecipient) const SizedBox(width: 10),
                if (isAssignedRecipient)
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        backgroundColor: AppColors.success,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _confirmReceiveTransfer(id, code, toBranchId),
                      child: const Text('Terima Unit', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                  )
                else if (!canCancel)
                  Expanded(
                    child: Text(
                      'Menunggu penerimaan oleh ${recipient?['name'] ?? 'staf yang ditugaskan'}.',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontStyle: FontStyle.italic),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _confirmApproveTransfer(int id, String code, int? branchId) {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    var isSubmitting = false;
    String? attemptKey;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Setujui Mutasi Unit?'),
          content: Text('Konfirmasi persetujuan mutasi $code. Unit akan segera masuk ke status Dalam Pengiriman.'),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
              onPressed: isSubmitting
                  ? null
                  : () async {
                      setDialogState(() => isSubmitting = true);
                      attemptKey ??= IdempotencyHelper.generateUuidV4();
                      try {
                        final repo = container.read(transferRepositoryProvider);
                        await repo.approveTransfer(id, idempotencyKey: attemptKey, branchId: branchId);
                        attemptKey = null;
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) _invalidateAllInventoryAndTransfers();
                        messenger.showSnackBar(
                          SnackBar(content: Text('Mutasi $code berhasil disetujui!'), backgroundColor: AppColors.success),
                        );
                      } catch (e) {
                        if (ctx.mounted) setDialogState(() => isSubmitting = false);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              ApiClient.extractErrorMessage(
                                e,
                                fallback: 'Gagal menyetujui mutasi.',
                              ),
                            ),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Setujui Mutasi'),
            ),
          ],
        ),
      ),
    );
  }

  void _showRejectTransferDialog(int id, String code, int? branchId) {
    var reasonText = '';
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    var isSubmitting = false;
    String? attemptKey;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Tolak Mutasi Unit'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Masukkan alasan penolakan mutasi $code. Unit akan dikembalikan ke status Siap Sewa di cabang asal:'),
              const SizedBox(height: 10),
              TextField(
                enabled: !isSubmitting,
                onChanged: (v) => reasonText = v,
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: 'Misal: Perangkat sedang disiapkan untuk booking offline...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
              onPressed: isSubmitting
                  ? null
                  : () async {
                      final reason = reasonText.trim();
                      if (reason.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('Alasan penolakan wajib diisi!'), backgroundColor: AppColors.danger),
                        );
                        return;
                      }
                      setDialogState(() => isSubmitting = true);
                      attemptKey ??= IdempotencyHelper.generateUuidV4();
                      try {
                        final repo = container.read(transferRepositoryProvider);
                        await repo.rejectTransfer(id, reason, idempotencyKey: attemptKey, branchId: branchId);
                        attemptKey = null;
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) _invalidateAllInventoryAndTransfers();
                        messenger.showSnackBar(
                          SnackBar(content: Text('Mutasi $code telah ditolak.'), backgroundColor: AppColors.obsidian),
                        );
                      } catch (e) {
                        if (ctx.mounted) setDialogState(() => isSubmitting = false);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              ApiClient.extractErrorMessage(
                                e,
                                fallback: 'Gagal menolak mutasi.',
                              ),
                            ),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Tolak Mutasi'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmReceiveTransfer(int id, String code, int? branchId) {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    var isSubmitting = false;
    String? attemptKey;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Terima Mutasi Unit?'),
          content: Text('Konfirmasi penerimaan unit untuk kode transfer $code. Status perangkat akan diubah menjadi Siap Sewa di cabang Anda.'),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success, foregroundColor: Colors.white),
              onPressed: isSubmitting
                  ? null
                  : () async {
                      setDialogState(() => isSubmitting = true);
                      attemptKey ??= IdempotencyHelper.generateUuidV4();
                      try {
                        final repo = container.read(transferRepositoryProvider);
                        await repo.receiveTransfer(id, idempotencyKey: attemptKey, branchId: branchId);
                        attemptKey = null;
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) _invalidateAllInventoryAndTransfers();
                        messenger.showSnackBar(
                          SnackBar(content: Text('Unit transfer $code berhasil diterima!'), backgroundColor: AppColors.success),
                        );
                      } catch (e) {
                        if (ctx.mounted) setDialogState(() => isSubmitting = false);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              ApiClient.extractErrorMessage(
                                e,
                                fallback: 'Gagal menerima unit.',
                              ),
                            ),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Terima Unit'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmCancelTransfer(int id, String code, int? branchId) {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    var isSubmitting = false;
    String? attemptKey;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Batalkan Mutasi Unit?'),
          content: Text('Apakah Anda yakin ingin membatalkan mutasi $code? Perangkat akan dikembalikan ke status Siap Sewa di cabang asal.'),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Kembali'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
              onPressed: isSubmitting
                  ? null
                  : () async {
                      setDialogState(() => isSubmitting = true);
                      attemptKey ??= IdempotencyHelper.generateUuidV4();
                      try {
                        final repo = container.read(transferRepositoryProvider);
                        await repo.cancelTransfer(id, idempotencyKey: attemptKey, branchId: branchId);
                        attemptKey = null;
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) _invalidateAllInventoryAndTransfers();
                        messenger.showSnackBar(
                          SnackBar(content: Text('Mutasi $code berhasil dibatalkan.'), backgroundColor: AppColors.obsidian),
                        );
                      } catch (e) {
                        if (ctx.mounted) setDialogState(() => isSubmitting = false);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              ApiClient.extractErrorMessage(
                                e,
                                fallback: 'Gagal membatalkan mutasi.',
                              ),
                            ),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Batalkan Mutasi'),
            ),
          ],
        ),
      ),
    );
  }

  void _showInitiateTransferSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _InitiateTransferForm(
        onSuccess: () {
          Navigator.pop(ctx);
          if (!mounted) return;
          _invalidateAllInventoryAndTransfers();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Pengajuan mutasi unit berhasil dikirim!'),
              backgroundColor: AppColors.success,
            ),
          );
        },
      ),
    );
  }
}

