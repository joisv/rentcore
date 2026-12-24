import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../../shared/widgets/unit_thumbnail.dart';
import '../../auth/providers/business_provider.dart';
import '../data/trash_repository.dart';

/// Displays a SnackBar with a "Pulihkan" (Undo) action right after soft-deleting an item.
/// Uses a pre-captured [ProviderContainer] and [ScaffoldMessengerState] so it stays safe
/// even after a bottom sheet or dialog unmounts.
void showTrashedUndoSnackBar({
  required ScaffoldMessengerState messenger,
  required ProviderContainer container,
  required String message,
  required String type,
  required int id,
  int? branchId,
  VoidCallback? onRestored,
}) {
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: AppColors.obsidian,
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: 'Pulihkan',
        textColor: Colors.white,
        onPressed: () async {
          try {
            final trashRepo = container.read(trashRepositoryProvider);
            final res = await trashRepo.restoreItem(
              type: type,
              id: id,
              branchId: branchId,
              allBranches: branchId == null,
            );
            TrashRepository.invalidateAfterMutation(container, type: type);
            onRestored?.call();
            messenger.hideCurrentSnackBar();
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  res['message']?.toString() ?? 'Item berhasil dipulihkan.',
                ),
                backgroundColor: AppColors.success,
              ),
            );
          } catch (e) {
            messenger.hideCurrentSnackBar();
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  ApiClient.extractErrorMessage(
                    e,
                    fallback: 'Gagal memulihkan item dari Sampah.',
                  ),
                ),
                backgroundColor: AppColors.danger,
              ),
            );
          }
        },
      ),
    ),
  );
}

class _TrashTabSpec {
  final String type;
  final String label;
  final IconData icon;

  const _TrashTabSpec({
    required this.type,
    required this.label,
    required this.icon,
  });
}

class TrashScreen extends ConsumerStatefulWidget {
  final String initialType;

  const TrashScreen({super.key, this.initialType = 'assets'});

  @override
  ConsumerState<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends ConsumerState<TrashScreen> {
  static const List<_TrashTabSpec> _tabs = [
    _TrashTabSpec(type: 'assets', label: 'Unit', icon: Icons.devices_other_rounded),
    _TrashTabSpec(type: 'models', label: 'Model', icon: Icons.inventory_2_outlined),
    _TrashTabSpec(type: 'categories', label: 'Kategori', icon: Icons.category_outlined),
    _TrashTabSpec(type: 'vouchers', label: 'Voucher', icon: Icons.confirmation_number_outlined),
  ];

  late String _activeType;
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];
  final Set<String> _busyKeys = <String>{};
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _activeType = _tabs.any((t) => t.type == widget.initialType)
        ? widget.initialType
        : 'assets';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadTrash();
    });
  }

  Future<void> _loadTrash() async {
    final seq = ++_loadSeq;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final bizState = ref.read(businessProvider);
    final isConsolidated = bizState.isConsolidated;
    final activeBranchId = bizState.activeBranchId;

    try {
      final repo = ref.read(trashRepositoryProvider);
      final items = await repo.fetchTrash(
        type: _activeType,
        branchId: isConsolidated ? null : activeBranchId?.toString(),
        allBranches: isConsolidated,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _items = items;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _items = const [];
        _isLoading = false;
        _error = ApiClient.extractErrorMessage(
          e,
          fallback: 'Gagal memuat data Sampah.',
        );
      });
    }
  }

  void _selectTab(String type) {
    if (_activeType == type) return;
    setState(() => _activeType = type);
    _loadTrash();
  }

  int? _parseId(dynamic raw) {
    if (raw is int) return raw;
    return int.tryParse(raw?.toString() ?? '');
  }

  Future<void> _handleRestore(Map<String, dynamic> item) async {
    final id = _parseId(item['id']);
    if (id == null) return;
    final busyKey = '$_activeType:$id';
    if (_busyKeys.contains(busyKey)) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final bizState = ref.read(businessProvider);
    final itemBranchId = _parseId(item['branch_id']);

    setState(() => _busyKeys.add(busyKey));
    try {
      final repo = container.read(trashRepositoryProvider);
      final res = await repo.restoreItem(
        type: _activeType,
        id: id,
        branchId: _activeType == 'assets'
            ? (itemBranchId ?? bizState.activeBranchId)
            : null,
        allBranches: bizState.isConsolidated && itemBranchId == null,
      );
      TrashRepository.invalidateAfterMutation(container, type: _activeType);
      if (!mounted) return;
      setState(() {
        _busyKeys.remove(busyKey);
        _items = _items.where((it) => _parseId(it['id']) != id).toList();
      });
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            res['message']?.toString() ?? 'Item berhasil dipulihkan.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyKeys.remove(busyKey));
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Gagal memulihkan item.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _confirmForceDelete(Map<String, dynamic> item) async {
    final id = _parseId(item['id']);
    if (id == null) return;
    final busyKey = '$_activeType:$id';
    if (_busyKeys.contains(busyKey)) return;

    final title = item['title']?.toString() ?? 'Item ini';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppColors.canvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
        ),
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: AppColors.danger,
              size: 22,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Hapus Permanen?',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkPrimary,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Anda akan menghapus "$title" secara permanen.\n\n'
          'Tindakan ini tidak dapat dibatalkan dan data beserta foto terkait akan dihapus selamanya dari sistem.',
          style: const TextStyle(
            fontSize: 13,
            height: 1.45,
            color: AppColors.inkSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text(
              'Batal',
              style: TextStyle(color: AppColors.inkMuted),
            ),
          ),
          ElevatedButton(
            key: const Key('confirm_force_delete_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Hapus Permanen'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final bizState = ref.read(businessProvider);
    final itemBranchId = _parseId(item['branch_id']);

    setState(() => _busyKeys.add(busyKey));
    try {
      final repo = container.read(trashRepositoryProvider);
      final res = await repo.forceDeleteItem(
        type: _activeType,
        id: id,
        branchId: _activeType == 'assets'
            ? (itemBranchId ?? bizState.activeBranchId)
            : null,
        allBranches: bizState.isConsolidated && itemBranchId == null,
      );
      TrashRepository.invalidateAfterMutation(container, type: _activeType);
      if (!mounted) return;
      setState(() {
        _busyKeys.remove(busyKey);
        _items = _items.where((it) => _parseId(it['id']) != id).toList();
      });
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            res['message']?.toString() ?? 'Item berhasil dihapus permanen.',
          ),
          backgroundColor: AppColors.obsidian,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyKeys.remove(busyKey));
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Gagal menghapus item secara permanen.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  IconData _fallbackIconForType(String type) {
    switch (type) {
      case 'assets':
        return Icons.devices_other_rounded;
      case 'models':
        return Icons.inventory_2_outlined;
      case 'categories':
        return Icons.category_outlined;
      case 'vouchers':
        return Icons.confirmation_number_outlined;
      default:
        return Icons.delete_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bizState = ref.watch(businessProvider);
    final isOwner = bizState.isCurrentUserOwner;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: RentCoreAppBar(
        title: 'Sampah & Pemulihan',
        actions: [
          IconButton(
            tooltip: 'Muat Ulang',
            onPressed: _isLoading ? null : _loadTrash,
            icon: const Icon(
              Icons.refresh_rounded,
              size: 20,
              color: AppColors.inkPrimary,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: const BoxDecoration(
              color: AppColors.canvas,
              border: Border(
                bottom: BorderSide(color: AppColors.hairlineBorder),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(color: AppColors.hairlineBorder),
                  ),
                  child: Row(
                    children: _tabs.map((tab) {
                      final selected = _activeType == tab.type;
                      return Expanded(
                        child: InkWell(
                          key: Key('trash_tab_${tab.type}'),
                          onTap: () => _selectTab(tab.type),
                          borderRadius: BorderRadius.circular(9),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.accent
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              tab.label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: selected
                                    ? Colors.white
                                    : AppColors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Item di Sampah tetap aman untuk riwayat transaksi & laporan, dan dapat dipulihkan kapan saja.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.inkMuted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _buildBody(isOwner: isOwner),
          ),
        ],
      ),
    );
  }

  Widget _buildBody({required bool isOwner}) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: AppColors.accent,
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 36,
                color: AppColors.inkMuted,
              ),
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.inkSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _loadTrash,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadTrash,
        color: AppColors.accent,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
          children: const [
            Icon(
              Icons.delete_sweep_outlined,
              size: 44,
              color: AppColors.inkMuted,
            ),
            SizedBox(height: 12),
            Text(
              'Sampah Kosong',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.inkPrimary,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Belum ada item yang dipindahkan ke Sampah pada kategori ini.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.inkMuted,
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadTrash,
      color: AppColors.accent,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, index) => _buildTrashCard(
          _items[index],
          isOwner: isOwner,
        ),
      ),
    );
  }

  Widget _buildTrashCard(Map<String, dynamic> item, {required bool isOwner}) {
    final id = _parseId(item['id']) ?? 0;
    final busyKey = '$_activeType:$id';
    final isBusy = _busyKeys.contains(busyKey);
    final title = item['title']?.toString() ?? '-';
    final subtitle = item['subtitle']?.toString() ?? '';
    final branchName = item['branch_name']?.toString();
    final imageUrl = item['image_url']?.toString();
    final deletedAtRaw = item['deleted_at']?.toString();
    final deletedByName = item['deleted_by_name']?.toString();
    final canForceDelete = isOwner && item['can_force_delete'] == true;

    final formattedDeletedAt = deletedAtRaw != null && deletedAtRaw.isNotEmpty
        ? DateFormatter.formatShort(deletedAtRaw)
        : '-';
    final metaParts = <String>[
      'Dihapus $formattedDeletedAt',
      if (deletedByName != null && deletedByName.trim().isNotEmpty)
        'oleh ${deletedByName.trim()}',
    ];

    return Container(
      key: Key('trash_item_${_activeType}_$id'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UnitThumbnail(
                imageUrl: imageUrl,
                fallbackIcon: _fallbackIconForType(_activeType),
                size: 44,
                borderRadius: 10,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (branchName != null && branchName.trim().isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(AppRadius.badge),
                              border: Border.all(color: AppColors.hairlineBorder),
                            ),
                            child: Text(
                              branchName.trim(),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.inkSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      metaParts.join(' '),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: Key('trash_restore_${_activeType}_$id'),
                  onPressed: isBusy ? null : () => _handleRestore(item),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.accent,
                    side: const BorderSide(color: AppColors.accentBorder),
                    backgroundColor: AppColors.accentSoft,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                    ),
                  ),
                  icon: isBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        )
                      : const Icon(Icons.restore_rounded, size: 16),
                  label: const Text(
                    'Pulihkan',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (canForceDelete) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: Key('trash_force_delete_${_activeType}_$id'),
                  onPressed: isBusy ? null : () => _confirmForceDelete(item),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: BorderSide(
                      color: AppColors.danger.withValues(alpha: 0.4),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                    ),
                  ),
                  icon: const Icon(Icons.delete_forever_outlined, size: 16),
                  label: const Text(
                    'Hapus Permanen',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ],
          ),
          if (isOwner && item['can_force_delete'] == false) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 13,
                  color: AppColors.inkMuted,
                ),
                SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Tidak dapat dihapus permanen demi menjaga riwayat transaksi & laporan.',
                    style: TextStyle(fontSize: 11, color: AppColors.inkMuted),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
