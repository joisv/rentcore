import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/business_provider.dart';
import '../data/cashier_repository.dart';

final cashierRepositoryProvider = Provider<CashierRepository>(
  (ref) => CashierRepository(),
);

/// Filter for POS Branch Selection:
/// null = follow businessProvider.activeBranchId (default)
/// -1 = force consolidated (all branches)
/// > 0 = specific branch ID
class PosFilterBranchIdNotifier extends Notifier<int?> {
  @override
  int? build() {
    // Reset local POS override whenever the active business or branch changes.
    ref.watch(businessProvider.select((s) => (s.activeBusinessId, s.activeBranchId)));
    return null;
  }

  void setBranchId(int? branchId) => state = branchId;
}

final posFilterBranchIdProvider =
    NotifierProvider<PosFilterBranchIdNotifier, int?>(
      PosFilterBranchIdNotifier.new,
    );

class PosDateRangeState {
  final String label;
  final String? startDate;
  final String? endDate;

  const PosDateRangeState({required this.label, this.startDate, this.endDate});
}

class PosDateRangeNotifier extends Notifier<PosDateRangeState> {
  PosDateRangeState _defaultRange() {
    final nowStr = DateTime.now().toIso8601String().substring(0, 10);
    return PosDateRangeState(
      label: 'Hari Ini',
      startDate: nowStr,
      endDate: nowStr,
    );
  }

  @override
  PosDateRangeState build() {
    ref.watch(businessProvider.select((s) => s.activeBusinessId));
    return _defaultRange();
  }

  void setDateRange({
    required String label,
    String? startDate,
    String? endDate,
  }) {
    state = PosDateRangeState(
      label: label,
      startDate: startDate,
      endDate: endDate,
    );
  }

  void reset() => state = _defaultRange();
}

/// Resolves a concrete branch ID for branch-scoped cashier/shift operations.
/// In consolidated mode (`activeBranchId == null`) with no explicit branch chosen yet,
/// falls back to the first active branch instead of sending `null`.
int? resolveEffectiveCashierBranchId(
  BusinessState bizState,
  int? posBranchFilter,
) {
  if (posBranchFilter != null && posBranchFilter > 0) {
    return posBranchFilter;
  }
  if (bizState.activeBranchId != null) {
    return bizState.activeBranchId;
  }
  final branches = bizState.activeBranches;
  if (branches.isNotEmpty) {
    return parseEntityIntId(branches.first['id']);
  }
  return null;
}

final posDateRangeProvider =
    NotifierProvider<PosDateRangeNotifier, PosDateRangeState>(
      PosDateRangeNotifier.new,
    );

/// Single-branch, today-only closing summary exclusively for the Kasir shift tab.
/// Never reads `posDateRangeProvider` or `all_branches` so Omset filters cannot leak into drawer reconciliation.
final cashierShiftSummaryProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int?>((ref, branchId) async {
      final bizId = ref.watch(businessProvider.select((s) => s.activeBusinessId));
      if (bizId == null || branchId == null) return const <String, dynamic>{};
      final repo = ref.watch(cashierRepositoryProvider);
      final todayStr = DateTime.now().toIso8601String().substring(0, 10);
      return repo.fetchClosingSummary(
        branchId: branchId,
        allBranches: false,
        startDate: todayStr,
        endDate: todayStr,
      );
    });

final closingSummaryProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) async {
    final (activeBusinessId, activeBranchId) = ref.watch(
      businessProvider.select((s) => (s.activeBusinessId, s.activeBranchId)),
    );
    if (activeBusinessId == null) return const <String, dynamic>{};
    final posBranchFilter = ref.watch(posFilterBranchIdProvider);
    final dateRange = ref.watch(posDateRangeProvider);
    final repo = ref.watch(cashierRepositoryProvider);

    final bool isConsolidated =
        posBranchFilter == -1 ||
        (posBranchFilter == null && activeBranchId == null);
    final int? effectiveBranchId = isConsolidated
        ? null
        : (posBranchFilter ?? activeBranchId);

    return repo.fetchClosingSummary(
      branchId: effectiveBranchId,
      allBranches: isConsolidated,
      startDate: dateRange.startDate,
      endDate: dateRange.endDate,
    );
  },
);

final paymentMethodsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final (activeBusinessId, activeBranchId) = ref.watch(
        businessProvider.select((s) => (s.activeBusinessId, s.activeBranchId)),
      );
      if (activeBusinessId == null) return const <Map<String, dynamic>>[];
      final repo = ref.watch(cashierRepositoryProvider);
      final posBranchFilter = ref.watch(posFilterBranchIdProvider);
      final branchId = posBranchFilter == -1
          ? null
          : (posBranchFilter ?? activeBranchId);
      return repo.fetchPaymentMethods(branchId: branchId);
    });

final paymentMethodsForBranchProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, int?>((ref, branchId) async {
      ref.watch(businessProvider.select((s) => s.activeBusinessId));
      final repo = ref.watch(cashierRepositoryProvider);
      return repo.fetchPaymentMethods(branchId: branchId);
    });

final paymentSettingsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int?>((ref, branchId) async {
      ref.watch(businessProvider.select((s) => s.activeBusinessId));
      final repo = ref.watch(cashierRepositoryProvider);
      return repo.fetchPaymentSettings(branchId: branchId);
    });

final bookingDetailProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, dynamic>((ref, bookingId) async {
      ref.watch(businessProvider.select((s) => s.activeBusinessId));
      final repo = ref.watch(cashierRepositoryProvider);
      return repo.fetchBookingDetail(bookingId);
    });

final bookingDetailByBranchProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, ({dynamic bookingId, int? branchId})>(
      (ref, args) async {
        ref.watch(businessProvider.select((s) => s.activeBusinessId));
        final repo = ref.watch(cashierRepositoryProvider);
        return repo.fetchBookingDetail(args.bookingId, branchId: args.branchId);
      },
    );

final cashierExpensesProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
      final (activeBusinessId, activeBranchId) = ref.watch(
        businessProvider.select((s) => (s.activeBusinessId, s.activeBranchId)),
      );
      if (activeBusinessId == null) return const <String, dynamic>{};
      final posBranchFilter = ref.watch(posFilterBranchIdProvider);
      final dateRange = ref.watch(posDateRangeProvider);
      final repo = ref.watch(cashierRepositoryProvider);

      final bool isConsolidated =
          posBranchFilter == -1 ||
          (posBranchFilter == null && activeBranchId == null);
      final int? effectiveBranchId = isConsolidated
          ? null
          : (posBranchFilter ?? activeBranchId);

      return repo.fetchExpenses(
        branchId: effectiveBranchId,
        allBranches: isConsolidated,
        startDate: dateRange.startDate,
        endDate: dateRange.endDate,
      );
    });

final currentShiftProvider = FutureProvider.autoDispose<Map<String, dynamic>>((
  ref,
) async {
  final posBranchFilter = ref.watch(posFilterBranchIdProvider);
  final (activeBusinessId, effectiveBranchId) = ref.watch(
    businessProvider.select(
      (s) => (
        s.activeBusinessId,
        resolveEffectiveCashierBranchId(s, posBranchFilter),
      ),
    ),
  );
  if (activeBusinessId == null || effectiveBranchId == null) {
    return const <String, dynamic>{};
  }
  final repo = ref.watch(cashierRepositoryProvider);

  return repo.fetchCurrentShift(branchId: effectiveBranchId);
});

/// Extracts whether cashier shift enforcement is enabled for the active branch/business.
/// Returns `null` when absent or explicitly `null` so callers fall back to `BusinessState.shiftEnforcementEnabled`.
bool? isShiftEnforcementEnabledFromPayload(Map<String, dynamic>? data) {
  if (data == null) return null;
  final raw = data['shift_enforcement_enabled'] ??
      (data['data'] is Map ? (data['data'] as Map)['shift_enforcement_enabled'] : null);
  if (raw == null) return null;
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) return raw.toLowerCase() != 'false' && raw != '0';
  return null;
}

final currentShiftByBranchProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, int?>((
  ref,
  branchId,
) async {
  ref.watch(businessProvider.select((s) => s.activeBusinessId));
  if (branchId == null) return const <String, dynamic>{};
  final repo = ref.watch(cashierRepositoryProvider);
  return repo.fetchCurrentShift(branchId: branchId);
});

class ShiftHistoryDateRangeState {
  final String label;
  final String? startDate;
  final String? endDate;

  const ShiftHistoryDateRangeState({
    required this.label,
    this.startDate,
    this.endDate,
  });
}

class ShiftHistoryDateRangeNotifier
    extends Notifier<ShiftHistoryDateRangeState> {
  ShiftHistoryDateRangeState _defaultRange() {
    final now = DateTime.now();
    final sevenDaysAgo = now.subtract(const Duration(days: 6));
    final startStr = sevenDaysAgo.toIso8601String().substring(0, 10);
    final endStr = now.toIso8601String().substring(0, 10);
    return ShiftHistoryDateRangeState(
      label: '7 Hari Terakhir',
      startDate: startStr,
      endDate: endStr,
    );
  }

  @override
  ShiftHistoryDateRangeState build() {
    ref.watch(businessProvider.select((s) => s.activeBusinessId));
    return _defaultRange();
  }

  void setDateRange({
    required String label,
    String? startDate,
    String? endDate,
  }) {
    state = ShiftHistoryDateRangeState(
      label: label,
      startDate: startDate,
      endDate: endDate,
    );
  }

  void reset() => state = _defaultRange();
}

final shiftHistoryDateRangeProvider =
    NotifierProvider<ShiftHistoryDateRangeNotifier, ShiftHistoryDateRangeState>(
      ShiftHistoryDateRangeNotifier.new,
    );

final shiftHistoryProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final (activeBusinessId, activeBranchId) = ref.watch(
        businessProvider.select((s) => (s.activeBusinessId, s.activeBranchId)),
      );
      if (activeBusinessId == null) return const <Map<String, dynamic>>[];
      final posBranchFilter = ref.watch(posFilterBranchIdProvider);
      final dateRange = ref.watch(shiftHistoryDateRangeProvider);
      final repo = ref.watch(cashierRepositoryProvider);

      final bool isConsolidated =
          posBranchFilter == -1 ||
          (posBranchFilter == null && activeBranchId == null);
      final int? effectiveBranchId = isConsolidated
          ? null
          : (posBranchFilter ?? activeBranchId);

      return repo.fetchShiftHistory(
        branchId: effectiveBranchId,
        allBranches: isConsolidated,
        startDate: dateRange.startDate,
        endDate: dateRange.endDate,
      );
    });

final shiftScheduleProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int?>((ref, branchId) async {
      ref.watch(businessProvider.select((s) => s.activeBusinessId));
      final repo = ref.watch(cashierRepositoryProvider);
      return repo.fetchShiftSchedule(branchId: branchId);
    });
