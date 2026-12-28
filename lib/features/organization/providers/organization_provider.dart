import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';
import '../../cashier/providers/cashier_provider.dart';

class OrganizationState {
  final bool isLoading;
  final bool isSubmitting;
  final int? businessId;
  final String? businessName;
  final String? userRole;
  final List<dynamic> branches;
  final List<dynamic> members;
  final List<dynamic> resignationRequests;
  final Map<String, dynamic>? rentalRules;
  final String? error;

  const OrganizationState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.businessId,
    this.businessName,
    this.userRole,
    this.branches = const [],
    this.members = const [],
    this.resignationRequests = const [],
    this.rentalRules,
    this.error,
  });

  bool get isOwner => userRole == 'owner';
  bool get isOwnerOrAdmin => userRole == 'owner' || userRole == 'admin';
  List<dynamic> get pendingResignations => resignationRequests.where((r) => r['status'] == 'pending').toList();
  Map<String, dynamic>? get myActiveResignation => resignationRequests.where((r) => r['status'] == 'pending').firstOrNull;

  OrganizationState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    int? businessId,
    String? businessName,
    String? userRole,
    List<dynamic>? branches,
    List<dynamic>? members,
    List<dynamic>? resignationRequests,
    Map<String, dynamic>? rentalRules,
    String? error,
  }) {
    return OrganizationState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      businessId: businessId ?? this.businessId,
      businessName: businessName ?? this.businessName,
      userRole: userRole ?? this.userRole,
      branches: branches ?? this.branches,
      members: members ?? this.members,
      resignationRequests: resignationRequests ?? this.resignationRequests,
      rentalRules: rentalRules ?? this.rentalRules,
      error: error,
    );
  }
}

class OrganizationNotifier extends Notifier<OrganizationState> {
  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  OrganizationState build() {
    return const OrganizationState();
  }

  Future<void> loadOrganization(int businessId, {String? businessName}) async {
    state = state.copyWith(
      isLoading: true,
      error: null,
      businessId: businessId,
      businessName: businessName,
    );

    try {
      // Determine user role in this business from businessProvider list
      final bizList = ref.read(businessProvider).businesses;
      final targetKey = normalizeEntityId(businessId);
      final matchedBiz = bizList
          .whereType<Map>()
          .where((b) => normalizeEntityId(b['id']) == targetKey)
          .firstOrNull;
      final rawRole = (matchedBiz?['role'] ??
              (matchedBiz?['membership'] is Map
                  ? (matchedBiz!['membership'] as Map)['role']
                  : null))
          ?.toString()
          .trim()
          .toLowerCase();
      final role = (rawRole != null && rawRole.isNotEmpty) ? rawRole : 'staff';

      final branches = await _repository.fetchBranches(businessId);
      final members = await _repository.fetchMembers(businessId);
      final loadErrors = <String>[];
      List<dynamic> resignations = [];
      try {
        resignations = await _repository.fetchResignationRequests(businessId);
      } catch (e) {
        loadErrors.add(
          'Gagal memuat pengajuan resign: ${ApiClient.extractErrorMessage(e)}',
        );
      }
      Map<String, dynamic>? rentalRules;
      try {
        rentalRules = await _repository.fetchRentalRules(businessId);
      } catch (e) {
        loadErrors.add(
          'Gagal memuat aturan sewa: ${ApiClient.extractErrorMessage(e)}',
        );
      }

      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        userRole: role,
        branches: branches,
        members: members,
        resignationRequests: resignations,
        rentalRules: rentalRules,
        error: loadErrors.isEmpty ? null : loadErrors.join('\n'),
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  Future<bool> createBranch({
    int? businessId,
    required String name,
    required String code,
    String? city,
    String? address,
    String? phone,
    bool? shiftEnforcementEnabled,
  }) async {
    final bizId = businessId ?? state.businessId;
    if (bizId == null) return false;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      await _repository.createBranch(
        bizId,
        name: name,
        code: code,
        city: city,
        address: address,
        phone: phone,
        shiftEnforcementEnabled: shiftEnforcementEnabled,
      );

      List<dynamic> branches = state.branches;
      var fetchedBranches = false;
      try {
        branches = await _repository.fetchBranches(bizId);
        fetchedBranches = true;
      } catch (_) {}
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false, branches: branches);

      final activeCount = fetchedBranches
          ? branches.where((b) => b is Map && b['is_active'] != false).length
          : ref.read(businessProvider).activeBranchCount + 1;
      await ref.read(businessProvider.notifier).updateActiveBusinessProfile(
        bizId,
        {
          'active_branch_count': activeCount,
          'shift_enforcement_enabled': ?shiftEnforcementEnabled,
        },
      );
      if (!ref.mounted) return true;
      if (shiftEnforcementEnabled != null) {
        ref.invalidate(currentShiftProvider);
        ref.invalidate(currentShiftByBranchProvider);
      }
      await ref.read(businessProvider.notifier).refreshSilently();
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> updateBranch({
    int? businessId,
    required int branchId,
    required String name,
    required String code,
    String? city,
    String? address,
    String? phone,
  }) async {
    final bizId = businessId ?? state.businessId;
    if (bizId == null) return false;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      final updatedBranch = await _repository.updateBranch(
        bizId,
        branchId,
        name: name,
        code: code,
        city: city,
        address: address,
        phone: phone,
      );

      List<dynamic> branches = state.branches;
      try {
        branches = await _repository.fetchBranches(bizId);
      } catch (_) {}
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false, branches: branches);

      try {
        await ref.read(businessProvider.notifier).updateActiveBranchMetadata(
              branchId,
              name: updatedBranch['name']?.toString() ?? name,
              code: updatedBranch['code']?.toString() ?? code,
              city: updatedBranch['city']?.toString(),
              address: updatedBranch['address']?.toString(),
              phone: updatedBranch['phone']?.toString(),
              updateLocationFields: true,
            );
      } catch (_) {}
      ref.read(businessProvider.notifier).refreshSilently();
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> inviteMember({
    required String email,
    String? name,
    required String role,
    List<int>? branchIds,
  }) async {
    final bizId = state.businessId;
    if (bizId == null) return false;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      await _repository.inviteMember(
        bizId,
        email: email,
        name: name,
        role: role,
        branchIds: branchIds,
      );

      List<dynamic> members = state.members;
      try {
        members = await _repository.fetchMembers(bizId);
      } catch (_) {}
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false, members: members);
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> reassignMemberBranch({
    required int memberId,
    int? fromBranchId,
    required int toBranchId,
    String? reason,
  }) async {
    final bizId = state.businessId;
    if (bizId == null) return false;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      await _repository.reassignMemberBranch(
        bizId,
        memberId,
        fromBranchId: fromBranchId,
        toBranchId: toBranchId,
        reason: reason,
      );

      List<dynamic> members = state.members;
      try {
        members = await _repository.fetchMembers(bizId);
      } catch (_) {}
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false, members: members);
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> removeMember(int memberId) async {
    final bizId = state.businessId;
    if (bizId == null) return false;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      await _repository.removeMember(bizId, memberId);
      List<dynamic> members = state.members;
      try {
        members = await _repository.fetchMembers(bizId);
      } catch (_) {}
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false, members: members);
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> setManagerPin({
    required int memberId,
    required String pin,
    int? branchId,
  }) async {
    final bizId = state.businessId;
    if (bizId == null) return false;
    final effectiveBranchId =
        branchId ?? ref.read(businessProvider).activeBranchId;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      await _repository.setManagerPin(
        bizId,
        memberId,
        pin,
        branchId: effectiveBranchId,
      );
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false);
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> revokeManagerPin(int memberId, {int? branchId}) async {
    final bizId = state.businessId;
    if (bizId == null) return false;
    final effectiveBranchId =
        branchId ?? ref.read(businessProvider).activeBranchId;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      await _repository.revokeManagerPin(
        bizId,
        memberId,
        branchId: effectiveBranchId,
      );
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false);
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> updateRentalRules(Map<String, dynamic> payload) async {
    final bizId = state.businessId;
    if (bizId == null) return false;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      final updated = await _repository.updateRentalRules(bizId, payload);
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false, rentalRules: updated);
      if (ref.read(businessProvider.exists)) {
        ref.read(businessProvider.notifier).refreshSilently();
      }
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e),
      );
      return false;
    }
  }

  Future<void> ensureBusinessResignationsLoaded(int businessId, {String? businessName}) async {
    if (state.businessId != businessId) {
      state = state.copyWith(
        businessId: businessId,
        businessName: businessName ?? state.businessName,
        resignationRequests: const [],
        error: null,
      );
    }
    await loadResignations();
  }

  Future<void> loadResignations() async {
    final bizId = state.businessId;
    if (bizId == null) return;
    try {
      final resignations = await _repository.fetchResignationRequests(bizId);
      if (!ref.mounted) return;
      state = state.copyWith(resignationRequests: resignations);
    } catch (_) {}
  }

  Future<bool> submitResignation({String? reason, int? businessId}) async {
    final bizId = businessId ?? state.businessId;
    if (bizId == null) return false;
    state = state.copyWith(businessId: bizId, isSubmitting: true, error: null);
    try {
      final created = await _repository.submitResignation(bizId, reason: reason);
      List<dynamic> resignations = [];
      try {
        resignations = await _repository.fetchResignationRequests(bizId);
      } catch (_) {}
      if (resignations.isEmpty && created.isNotEmpty) {
        resignations = [created];
      }
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false, resignationRequests: resignations);
      if (ref.read(businessProvider.exists)) {
        ref.read(businessProvider.notifier).refreshSilently();
      }
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e, fallback: 'Gagal mengajukan pengunduran diri.'),
      );
      return false;
    }
  }

  Future<bool> cancelResignation(int requestId, {int? businessId}) async {
    final bizId = businessId ?? state.businessId;
    if (bizId == null) return false;
    state = state.copyWith(businessId: bizId, isSubmitting: true, error: null);
    try {
      await _repository.cancelResignation(bizId, requestId);
      List<dynamic> resignations = state.resignationRequests;
      try {
        resignations = await _repository.fetchResignationRequests(bizId);
      } catch (_) {}
      if (!ref.mounted) return true;
      state = state.copyWith(isSubmitting: false, resignationRequests: resignations);
      if (ref.read(businessProvider.exists)) {
        ref.read(businessProvider.notifier).refreshSilently();
      }
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e, fallback: 'Gagal membatalkan pengajuan.'),
      );
      return false;
    }
  }

  Future<bool> reviewResignation(int requestId, {required bool approve, String? decisionNotes}) async {
    final bizId = state.businessId;
    if (bizId == null) return false;
    state = state.copyWith(isSubmitting: true, error: null);
    try {
      if (approve) {
        await _repository.approveResignation(bizId, requestId, decisionNotes: decisionNotes);
      } else {
        await _repository.rejectResignation(bizId, requestId, decisionNotes: decisionNotes);
      }
      List<dynamic> members = state.members;
      List<dynamic> resignations = state.resignationRequests;
      try {
        members = await _repository.fetchMembers(bizId);
        resignations = await _repository.fetchResignationRequests(bizId);
      } catch (_) {}
      if (!ref.mounted) return true;
      state = state.copyWith(
        isSubmitting: false,
        members: members,
        resignationRequests: resignations,
      );
      if (ref.read(businessProvider.exists)) {
        ref.read(businessProvider.notifier).refreshSilently();
      }
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error: ApiClient.extractErrorMessage(e, fallback: 'Gagal memproses pengajuan resign.'),
      );
      return false;
    }
  }

  Future<void> refresh() async {
    if (state.businessId != null) {
      await loadOrganization(state.businessId!, businessName: state.businessName);
    }
  }

  void reset() {
    state = const OrganizationState();
  }
}

final organizationProvider = NotifierProvider<OrganizationNotifier, OrganizationState>(
  OrganizationNotifier.new,
);
