import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../auth/providers/business_provider.dart';
import '../data/voucher_repository.dart';

final voucherRepositoryProvider = Provider<VoucherRepository>((ref) => VoucherRepository());

class VoucherState {
  final bool isLoading;
  final bool isSubmitting;
  final List<Map<String, dynamic>> vouchers;
  final String statusFilter; // 'all', 'active', 'inactive', 'expired'
  final String searchQuery;
  final dynamic selectedBranchId;
  final String? error;

  const VoucherState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.vouchers = const [],
    this.statusFilter = 'all',
    this.searchQuery = '',
    this.selectedBranchId,
    this.error,
  });

  VoucherState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    List<Map<String, dynamic>>? vouchers,
    String? statusFilter,
    String? searchQuery,
    dynamic selectedBranchId,
    bool clearBranch = false,
    String? error,
  }) {
    return VoucherState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      vouchers: vouchers ?? this.vouchers,
      statusFilter: statusFilter ?? this.statusFilter,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedBranchId: clearBranch ? null : (selectedBranchId ?? this.selectedBranchId),
      error: error,
    );
  }
}

class VoucherNotifier extends Notifier<VoucherState> {
  VoucherRepository get _repository => ref.read(voucherRepositoryProvider);
  Timer? _searchDebounce;
  int _loadSeq = 0;
  bool _hasStartedLoad = false;

  @override
  VoucherState build() {
    final activeBusinessId = ref.watch(
      businessProvider.select((s) => s.activeBusinessId),
    );
    _hasStartedLoad = false;
    ref.onDispose(() {
      _searchDebounce?.cancel();
      _searchDebounce = null;
    });
    if (activeBusinessId != null) {
      Future.microtask(() {
        if (ref.mounted && !_hasStartedLoad) {
          loadVouchers();
        }
      });
    }
    return const VoucherState();
  }

  Future<void> loadVouchers() async {
    if (!ref.mounted) return;
    _hasStartedLoad = true;
    final seq = ++_loadSeq;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final list = await _repository.fetchVouchers(
        status: state.statusFilter,
        search: state.searchQuery,
        branchId: state.selectedBranchId,
      );
      if (!ref.mounted || seq != _loadSeq) return;
      state = state.copyWith(isLoading: false, vouchers: list);
    } catch (e) {
      if (!ref.mounted || seq != _loadSeq) return;
      state = state.copyWith(
        isLoading: false,
        error: e.toString().replaceAll('Exception: ', ''),
      );
    }
  }

  void setStatusFilter(String status) {
    if (state.statusFilter == status) return;
    state = state.copyWith(statusFilter: status);
    loadVouchers();
  }

  void setSearchQuery(String query) {
    if (state.searchQuery == query) return;
    state = state.copyWith(searchQuery: query);
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      loadVouchers();
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (ref.mounted) {
        loadVouchers();
      }
    });
  }

  void setBranchFilter(dynamic branchId) {
    state = state.copyWith(selectedBranchId: branchId, clearBranch: branchId == null);
    loadVouchers();
  }

  Future<bool> createVoucher(Map<String, dynamic> payload) async {
    state = state.copyWith(isSubmitting: true);
    try {
      await _repository.createVoucher(payload);
      if (!ref.mounted) return true;
      await loadVouchers();
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false);
      return true;
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(
          isSubmitting: false,
          error: ApiClient.extractErrorMessage(e),
        );
      }
      rethrow;
    }
  }

  Future<bool> updateVoucher(int id, Map<String, dynamic> payload) async {
    state = state.copyWith(isSubmitting: true);
    try {
      await _repository.updateVoucher(id, payload);
      if (!ref.mounted) return true;
      await loadVouchers();
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false);
      return true;
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(
          isSubmitting: false,
          error: ApiClient.extractErrorMessage(e),
        );
      }
      rethrow;
    }
  }

  Future<bool> toggleStatus(int id) async {
    try {
      await _repository.toggleVoucherStatus(id);
      if (!ref.mounted) return true;
      await loadVouchers();
      return true;
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(
          error: ApiClient.extractErrorMessage(e),
        );
      }
      rethrow;
    }
  }

  Future<bool> deleteVoucher(int id) async {
    try {
      await _repository.deleteVoucher(id);
      if (!ref.mounted) return true;
      await loadVouchers();
      return true;
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(
          error: ApiClient.extractErrorMessage(e),
        );
      }
      rethrow;
    }
  }

  void reset() {
    state = const VoucherState();
  }
}

final voucherProvider = NotifierProvider<VoucherNotifier, VoucherState>(VoucherNotifier.new);
