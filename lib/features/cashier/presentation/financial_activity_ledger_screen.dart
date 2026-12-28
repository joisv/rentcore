import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/idempotency_helper.dart';
import '../../../core/widgets/skeleton_loading.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../auth/providers/business_provider.dart';
import '../../bookings/presentation/rental_queue_actions.dart';
import '../providers/cashier_provider.dart';
import '../utils/shift_recovery_helper.dart';
import 'pos_transaction_detail_sheet.dart';

class FinancialActivityLedgerScreen extends ConsumerStatefulWidget {
  const FinancialActivityLedgerScreen({super.key});

  @override
  ConsumerState<FinancialActivityLedgerScreen> createState() =>
      _FinancialActivityLedgerScreenState();
}

class _FinancialActivityLedgerScreenState
    extends ConsumerState<FinancialActivityLedgerScreen> {
  final _searchController = TextEditingController();
  String _searchFilter = '';
  String _selectedType = 'all'; // all, inflow, expense, refund, void

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final closingAsync = ref.watch(closingSummaryProvider);
    final expensesAsync = ref.watch(cashierExpensesProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: const RentCoreAppBar(title: 'Buku Aktivitas Keuangan (Ledger)'),
        body: Column(
          children: [
            // Search & Filter Bar
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              color: AppColors.canvas,
              child: Column(
                children: [
                  TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Cari kode TX / Struk / Booking / Catatan...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchFilter = '');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: AppColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        borderSide: const BorderSide(
                          color: AppColors.hairlineBorder,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    onChanged: (val) => setState(
                      () => _searchFilter = val.trim().toLowerCase(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildDateFilterRow(),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: 16),
                    child: Row(
                      children: [
                        _buildFilterChip('all', 'Semua Aktivitas'),
                        _buildFilterChip('inflow', 'Pemasukan (In)'),
                        _buildFilterChip('expense', 'Beban Cabang (Out)'),
                        _buildFilterChip('refund', 'Refund Deposit (Out)'),
                        _buildFilterChip('void', 'Dibatalkan (Void)'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.hairlineBorder),

            // Ledger Activity List
            Expanded(
              child: closingAsync.when(
                loading: () => const PhysicalUnitsTabSkeleton(count: 5),
                error: (e, _) => Center(
                  child: Text(
                    'Gagal memuat buku kas: ${ApiClient.extractErrorMessage(e)}',
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
                data: (closingData) {
                  final recentTx =
                      (closingData['recent_transactions'] as List?) ?? [];
                  final expensesList =
                      (expensesAsync.value?['expenses'] as List?) ?? [];

                  // Combine transactions & expenses into a unified ledger stream
                  final ledgerItems = <Map<String, dynamic>>[];

                  for (final tx in recentTx) {
                    if (tx is Map) {
                      final txMap = Map<String, dynamic>.from(tx);
                      txMap['item_kind'] = 'transaction';
                      ledgerItems.add(txMap);
                    }
                  }

                  for (final exp in expensesList) {
                    if (exp is Map) {
                      final expMap = Map<String, dynamic>.from(exp);
                      expMap['item_kind'] = 'expense';
                      expMap['transacted_at'] =
                          exp['disbursed_at'] ?? exp['created_at'];
                      ledgerItems.add(expMap);
                    }
                  }

                  // Precompute timestamps once (O(n)) before sorting descending
                  final keyedItems = ledgerItems
                      .map((item) => (
                            item: item,
                            dt: DateFormatter.parseLocal(item['transacted_at']),
                            raw: item['transacted_at']?.toString() ?? '',
                          ))
                      .toList();
                  keyedItems.sort((a, b) {
                    if (a.dt != null && b.dt != null) {
                      return b.dt!.compareTo(a.dt!);
                    }
                    if (b.dt != null) return 1;
                    if (a.dt != null) return -1;
                    return b.raw.compareTo(a.raw);
                  });
                  final sortedLedgerItems =
                      keyedItems.map((e) => e.item).toList();

                  // Apply Search & Type Filtering
                  final filtered = sortedLedgerItems.where((item) {
                    final kind = item['item_kind'];
                    final isTx = kind == 'transaction';
                    final txType = item['type']?.toString().toLowerCase();
                    final direction = item['direction']
                        ?.toString()
                        .toLowerCase();
                    final status = item['status']?.toString().toLowerCase();
                    final isVoidStatus = status == 'void' || status == 'voided';

                    // Type Filter
                    if (_selectedType == 'inflow') {
                      if (!isTx ||
                          direction == 'outflow' ||
                          txType == 'refund' ||
                          isVoidStatus) {
                        return false;
                      }
                    } else if (_selectedType == 'expense') {
                      if (kind != 'expense') return false;
                    } else if (_selectedType == 'refund') {
                      if (!isTx ||
                          (txType != 'refund' && direction != 'outflow')) {
                        return false;
                      }
                    } else if (_selectedType == 'void') {
                      if (!isVoidStatus) return false;
                    }

                    // Search Filter
                    if (_searchFilter.isNotEmpty) {
                      final code =
                          (item['transaction_code'] ??
                                  item['expense_number'] ??
                                  '')
                              .toString()
                              .toLowerCase();
                      final receipt = (item['receipt_number'] ?? '')
                          .toString()
                          .toLowerCase();
                      final title =
                          (item['title'] ?? item['booking_code'] ?? '')
                              .toString()
                              .toLowerCase();
                      final customer =
                          (item['customer_name'] ??
                                  item['requested_by_name'] ??
                                  '')
                              .toString()
                              .toLowerCase();

                      return code.contains(_searchFilter) ||
                          receipt.contains(_searchFilter) ||
                          title.contains(_searchFilter) ||
                          customer.contains(_searchFilter);
                    }

                    return true;
                  }).toList();

                  return Column(
                    children: [
                      if (expensesAsync.hasError)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.dangerLight,
                            borderRadius: BorderRadius.circular(AppRadius.control),
                            border: Border.all(
                              color: AppColors.danger.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: AppColors.danger,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Data pengeluaran gagal dimuat: ${ApiClient.extractErrorMessage(expensesAsync.error!)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    ref.invalidate(cashierExpensesProvider),
                                child: const Text('Coba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                        child: _buildSummaryStrip(ledgerItems),
                      ),
                      Expanded(
                        child: filtered.isEmpty
                            ? const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(32),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.receipt_long_outlined,
                                        size: 48,
                                        color: AppColors.inkMuted,
                                      ),
                                      SizedBox(height: 12),
                                      Text(
                                        'Tidak ada aktivitas keuangan yang cocok.',
                                        style: TextStyle(
                                          color: AppColors.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(16),
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (ctx, idx) =>
                                    _buildLedgerTile(ctx, filtered[idx]),
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryStrip(List<Map<String, dynamic>> items) {
    var income = 0.0;
    var expense = 0.0;
    for (final item in items) {
      final status = (item['status'] ?? '').toString().toLowerCase();
      if (status == 'void' || status == 'voided') continue;
      if (item['item_kind'] == 'expense' &&
          (status == 'pending' ||
              status == 'pending_approval' ||
              status == 'rejected')) {
        continue;
      }
      final amount = CurrencyFormatter.parse(item['amount']);
      final isOutflow =
          item['item_kind'] == 'expense' ||
          item['type'] == 'refund' ||
          item['direction'] == 'outflow';
      if (isOutflow) {
        expense += amount.abs();
      } else {
        income += amount;
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Row(
        children: [
          _buildSummaryItem('Pemasukan', income, AppColors.success),
          const _SummaryDivider(),
          _buildSummaryItem('Pengeluaran', expense, AppColors.danger),
          const _SummaryDivider(),
          _buildSummaryItem(
            'Selisih Bersih',
            income - expense,
            AppColors.inkPrimary,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryItem(String label, double value, Color color) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: AppColors.inkMuted,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                CurrencyFormatter.format(value),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final isSelected = _selectedType == key;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: isSelected,
        showCheckmark: false,
        selectedColor: AppColors.accentSoft,
        backgroundColor: AppColors.canvas,
        side: BorderSide(
          color: isSelected ? AppColors.accentBorder : AppColors.hairlineBorder,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          color: isSelected ? AppColors.accent : AppColors.inkSecondary,
        ),
        onSelected: (sel) {
          if (sel) setState(() => _selectedType = key);
        },
      ),
    );
  }

  Widget _buildDateFilterRow() {
    final dateState = ref.watch(posDateRangeProvider);
    final activeLabel = dateState.label;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildDateChip('Hari Ini', activeLabel == 'Hari Ini', () {
            final nowStr = DateTime.now().toIso8601String().substring(0, 10);
            ref
                .read(posDateRangeProvider.notifier)
                .setDateRange(
                  label: 'Hari Ini',
                  startDate: nowStr,
                  endDate: nowStr,
                );
          }),
          const SizedBox(width: 8),
          _buildDateChip('Kemarin', activeLabel == 'Kemarin', () {
            final now = DateTime.now();
            final yesterday = DateTime(now.year, now.month, now.day - 1);
            final yStr = yesterday.toIso8601String().substring(0, 10);
            ref
                .read(posDateRangeProvider.notifier)
                .setDateRange(label: 'Kemarin', startDate: yStr, endDate: yStr);
          }),
          const SizedBox(width: 8),
          _buildDateChip('Bulan Ini', activeLabel == 'Bulan Ini', () {
            final now = DateTime.now();
            final startOfMonth = DateTime(
              now.year,
              now.month,
              1,
            ).toIso8601String().substring(0, 10);
            final todayStr = now.toIso8601String().substring(0, 10);
            ref
                .read(posDateRangeProvider.notifier)
                .setDateRange(
                  label: 'Bulan Ini',
                  startDate: startOfMonth,
                  endDate: todayStr,
                );
          }),
          const SizedBox(width: 8),
          Builder(
            builder: (_) {
              final isCustom =
                  activeLabel != 'Hari Ini' &&
                  activeLabel != 'Kemarin' &&
                  activeLabel != 'Bulan Ini';
              return ActionChip(
                avatar: Icon(
                  Icons.date_range_rounded,
                  size: 14,
                  color: isCustom ? AppColors.accent : AppColors.inkSecondary,
                ),
                label: Text(isCustom ? activeLabel : 'Rentang Kustom'),
                labelStyle: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isCustom ? AppColors.accent : AppColors.inkSecondary,
                ),
                backgroundColor: isCustom
                    ? AppColors.accentSoft
                    : AppColors.canvas,
                side: BorderSide(
                  color: isCustom
                      ? AppColors.accentBorder
                      : AppColors.hairlineBorder,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                ),
                onPressed: () async {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2024),
                    lastDate: DateTime.now().add(const Duration(days: 30)),
                  );
                  if (!mounted || picked == null) return;
                  final startStr = picked.start.toIso8601String().substring(
                    0,
                    10,
                  );
                  final endStr = picked.end.toIso8601String().substring(
                    0,
                    10,
                  );
                  ref
                      .read(posDateRangeProvider.notifier)
                      .setDateRange(
                        label: '$startStr s/d $endStr',
                        startDate: startStr,
                        endDate: endStr,
                      );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDateChip(String label, bool isSelected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      showCheckmark: false,
      selectedColor: AppColors.accentSoft,
      backgroundColor: AppColors.canvas,
      side: BorderSide(
        color: isSelected ? AppColors.accentBorder : AppColors.hairlineBorder,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      labelStyle: TextStyle(
        fontSize: 11,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected ? AppColors.accent : AppColors.inkSecondary,
      ),
      onSelected: (_) => onTap(),
    );
  }

  void _showExpenseOptionsDialog(
    BuildContext context,
    Map<String, dynamic> item,
  ) {
    final expenseId = item['id'] as int;
    final expNum = item['expense_number'] ?? 'EXP';
    final title = item['title'] ?? 'Beban';
    final amount = CurrencyFormatter.format(item['amount']);
    final branchId =
        (item['affiliate_id'] as num?)?.toInt() ??
        (item['branch_id'] as num?)?.toInt();
    final expenseStatus = (item['status'] ?? '').toString().toLowerCase();
    final isPendingApproval =
        expenseStatus == 'pending' || expenseStatus == 'pending_approval';

    var reasonText = '';
    var pinText = '';
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final role = container.read(businessProvider).currentUserRole;
    final canApprove =
        isPendingApproval && (role == 'owner' || role == 'admin');
    String? submittingAction;
    String? attemptKey;
    String? approveAttemptKey;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isSubmitting = submittingAction != null;
          return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Row(
            children: [
              const Icon(Icons.receipt_long_rounded, color: AppColors.obsidian),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$expNum • $amount',
                  style: const TextStyle(
                    fontSize: 15,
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
              Text(
                'Item: $title',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Batalkan Pengeluaran (Void)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: AppColors.danger,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                enabled: !isSubmitting,
                onChanged: (v) => reasonText = v,
                decoration: InputDecoration(
                  labelText: 'Alasan Pembatalan (Wajib)',
                  hintText: 'Contoh: Salah input nominal',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                enabled: !isSubmitting,
                onChanged: (v) => pinText = v,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: 'PIN Manager (Jika Staf)',
                  hintText: '6 digit angka',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  counterText: '',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
            if (canApprove)
              ElevatedButton(
                key: const Key('approve_expense_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        setDialogState(() => submittingAction = 'approve');
                        approveAttemptKey ??=
                            IdempotencyHelper.generateUuidV4();
                        try {
                          final repo =
                              container.read(cashierRepositoryProvider);
                          await runWithShiftRecovery<Map<String, dynamic>>(
                            context: ctx,
                            container: container,
                            branchId: branchId,
                            onModalVisibilityChanged: (isModalOpen) {
                              if (ctx.mounted) {
                                setDialogState(
                                  () => submittingAction =
                                      isModalOpen ? null : 'approve',
                                );
                              }
                            },
                            action: () => repo.approveExpense(
                              expenseId: expenseId,
                              branchId: branchId,
                              idempotencyKey: approveAttemptKey,
                            ),
                          );
                          approveAttemptKey = null;

                          container.invalidate(closingSummaryProvider);
                          container.invalidate(cashierShiftSummaryProvider);
                          container.invalidate(cashierExpensesProvider);
                          container.invalidate(currentShiftProvider);
                          container.invalidate(currentShiftByBranchProvider);
                          container.invalidate(shiftHistoryProvider);

                          if (ctx.mounted) Navigator.pop(ctx);
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Pengeluaran $expNum berhasil disetujui.',
                              ),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        } on ShiftRecoveryCancelledException {
                          if (ctx.mounted) {
                            setDialogState(() => submittingAction = null);
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            setDialogState(() => submittingAction = null);
                          }
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Gagal menyetujui pengeluaran: ${ApiClient.extractErrorMessage(e)}',
                              ),
                              backgroundColor: AppColors.danger,
                            ),
                          );
                        }
                      },
                child: submittingAction == 'approve'
                    ? const SizedBox(
                        key: Key('approve_expense_spinner'),
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Setujui'),
              ),
            ElevatedButton(
              key: const Key('void_expense_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: isSubmitting
                  ? null
                  : () async {
                      final reason = reasonText.trim();
                      final pin = pinText.trim();
                      if (reason.length < 5) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Alasan pembatalan minimal 5 karakter.',
                            ),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                        return;
                      }
                      setDialogState(() => submittingAction = 'void');
                      attemptKey ??= IdempotencyHelper.generateUuidV4();
                      try {
                        final repo = container.read(cashierRepositoryProvider);
                        await runWithShiftRecovery<void>(
                          context: ctx,
                          container: container,
                          branchId: branchId,
                          onModalVisibilityChanged: (isModalOpen) {
                            if (ctx.mounted) {
                              setDialogState(
                                () => submittingAction =
                                    isModalOpen ? null : 'void',
                              );
                            }
                          },
                          action: () => repo.voidExpense(
                            expenseId: expenseId,
                            reason: reason,
                            managerPin: pin.isNotEmpty ? pin : null,
                            idempotencyKey: attemptKey,
                            branchId: branchId,
                          ),
                        );
                        attemptKey = null;

                        container.invalidate(closingSummaryProvider);
                        container.invalidate(cashierShiftSummaryProvider);
                        container.invalidate(cashierExpensesProvider);
                        container.invalidate(currentShiftProvider);
                        container.invalidate(currentShiftByBranchProvider);
                        container.invalidate(shiftHistoryProvider);

                        if (ctx.mounted) Navigator.pop(ctx);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Pengeluaran $expNum berhasil dibatalkan (void).',
                            ),
                            backgroundColor: AppColors.success,
                          ),
                        );
                      } on ShiftRecoveryCancelledException {
                        if (ctx.mounted) {
                          setDialogState(() => submittingAction = null);
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          setDialogState(() => submittingAction = null);
                        }
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Gagal membatalkan pengeluaran: ${ApiClient.extractErrorMessage(e)}',
                            ),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    },
              child: submittingAction == 'void'
                  ? const SizedBox(
                      key: Key('void_expense_spinner'),
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Void Pengeluaran'),
            ),
          ],
        );
        },
      ),
    );
  }

  Widget _buildLedgerTile(BuildContext context, Map<String, dynamic> item) {
    final isExpense = item['item_kind'] == 'expense';
    final amount = CurrencyFormatter.parse(item['amount']);
    final status = (item['status'] ?? 'completed').toString().toLowerCase();
    final isVoid = status == 'void' || status == 'voided';
    final isPendingExpense =
        isExpense && (status == 'pending' || status == 'pending_approval');
    final isRefund =
        !isExpense &&
        (item['type'] == 'refund' || item['direction'] == 'outflow');

    final code = isExpense
        ? (item['expense_number'] ?? 'EXP')
        : (item['transaction_code'] ?? 'TX');
    final title = isExpense
        ? (item['title'] ?? 'Beban Operasional')
        : (item['customer_name'] != null
              ? '${item['customer_name']} • ${item['items_summary'] ?? item['booking_code'] ?? ''}'
                    .trim()
              : '${item['type_label'] ?? item['type']} • ${item['booking_code'] ?? ''}');
    final sub = isExpense
        ? 'Sumber: ${item['payment_source'] == 'cash_drawer' ? 'Kas Laci' : 'Transfer'} • Oleh: ${item['requested_by_name'] ?? 'Staff'}'
        : 'Metode: ${(item['payment_method'] is Map ? item['payment_method']['name'] : item['payment_method']) ?? 'Tunai'} • Oleh: ${(item['cashier_name'] is Map ? item['cashier_name']['name'] : item['cashier_name']) ?? 'Kasir'}';
    final timeStr = _formatLedgerTime(item['transacted_at']);

    final isOutflow = isExpense || isRefund;
    final color = isVoid
        ? AppColors.inkMuted
        : (isOutflow ? AppColors.danger : AppColors.success);

    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.card),
      onTap: () {
        if (!isExpense && item['booking_id'] != null) {
          PosTransactionDetailSheet.show(
            context,
            booking: item,
            onPaymentRequested: (activeBooking) {
              RentalQueueActions.openPosPaymentModal(
                context,
                ref,
                activeBooking,
              );
            },
          );
        } else if (isExpense && !isVoid) {
          _showExpenseOptionsDialog(context, item);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.hairlineBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: isVoid
                    ? AppColors.surfaceMuted
                    : (isOutflow
                          ? AppColors.dangerLight
                          : AppColors.successLight),
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
              child: Icon(
                isVoid
                    ? Icons.block_rounded
                    : (isExpense
                          ? Icons.shopping_bag_outlined
                          : (isRefund
                                ? Icons.assignment_return_rounded
                                : Icons.payments_outlined)),
                size: 20,
                color: color,
              ),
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
                          code,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: AppColors.inkPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (timeStr.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          timeStr,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.inkMuted,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: isVoid ? AppColors.inkMuted : AppColors.inkPrimary,
                      decoration: isVoid ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${isOutflow ? '-' : '+'}${CurrencyFormatter.format(amount)}',
                            maxLines: 1,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: color,
                              decoration: isVoid
                                  ? TextDecoration.lineThrough
                                  : null,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isVoid
                                  ? AppColors.surfaceMuted
                                  : (isPendingExpense
                                        ? AppColors.warningLight
                                        : (isOutflow
                                              ? AppColors.dangerLight
                                              : AppColors.successLight)),
                              borderRadius: BorderRadius.circular(
                                AppRadius.badge,
                              ),
                            ),
                            child: Text(
                              isVoid
                                  ? 'VOID'
                                  : (isPendingExpense
                                        ? 'MENUNGGU'
                                        : (isExpense
                                              ? 'DISETUJUI'
                                              : 'BERHASIL')),
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: isPendingExpense
                                    ? AppColors.warning
                                    : color,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatLedgerTime(dynamic value) {
    final dt = DateFormatter.parseLocal(value);
    if (dt == null) return '';
    final now = DateTime.now();
    final isToday =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final time = DateFormatter.formatTime(dt);
    return isToday ? '$time WIB' : '${DateFormatter.formatDayMonth(dt)}, $time';
  }
}

class _SummaryDivider extends StatelessWidget {
  const _SummaryDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 28, color: AppColors.hairlineBorder);
  }
}
