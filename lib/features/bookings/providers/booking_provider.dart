import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/business_provider.dart';
import '../data/booking_repository.dart';

final bookingRepositoryProvider = Provider<BookingRepository>((ref) => BookingRepository());

class BookingFilterNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(businessProvider.select((s) => s.activeBusinessId));
    return 'rented';
  }

  void setFilter(String? status) {
    state = status;
  }
}

final bookingFilterStatusProvider = NotifierProvider<BookingFilterNotifier, String?>(
  BookingFilterNotifier.new,
);

class BookingSearchQueryNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(businessProvider.select((s) => s.activeBusinessId));
    return '';
  }

  void setQuery(String query) {
    state = query;
  }

  void clear() {
    state = '';
  }
}

final bookingSearchQueryProvider = NotifierProvider<BookingSearchQueryNotifier, String>(
  BookingSearchQueryNotifier.new,
);

final bookingsListProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final bizState = ref.watch(businessProvider);
  if (bizState.activeBusinessId == null || bizState.businesses.isEmpty) {
    return [];
  }
  final repo = ref.watch(bookingRepositoryProvider);
  final status = ref.watch(bookingFilterStatusProvider);
  final searchQuery = ref.watch(bookingSearchQueryProvider);
  final cancelToken = CancelToken();
  ref.onDispose(() {
    if (!cancelToken.isCancelled) {
      cancelToken.cancel('Superseded by newer bookings query');
    }
  });
  return repo.fetchBookings(
    status: status == 'all' ? null : status,
    search: searchQuery.trim().isEmpty ? null : searchQuery.trim(),
    branchId: bizState.activeBranchId,
    allBranches: bizState.isConsolidated,
    cancelToken: cancelToken,
  );
});

final readyAssetsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final bizState = ref.watch(businessProvider);
  if (bizState.activeBusinessId == null ||
      bizState.activeBranchId == null ||
      bizState.businesses.isEmpty) {
    return [];
  }
  final repo = ref.watch(bookingRepositoryProvider);
  return repo.fetchReadyAssets(branchId: bizState.activeBranchId);
});

final readyAssetsByBranchProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, int?>((ref, branchId) async {
  final bizState = ref.watch(businessProvider);
  final effectiveBranchId = branchId ?? bizState.activeBranchId;
  if (bizState.activeBusinessId == null ||
      effectiveBranchId == null ||
      bizState.businesses.isEmpty) {
    return [];
  }
  final repo = ref.watch(bookingRepositoryProvider);
  return repo.fetchReadyAssets(branchId: effectiveBranchId);
});

final readyAssetsAllBranchesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final bizState = ref.watch(businessProvider);
  if (bizState.activeBusinessId == null || bizState.businesses.isEmpty) {
    return [];
  }
  final repo = ref.watch(bookingRepositoryProvider);
  return repo.fetchAllReadyAssets();
});

final readyAddonAssetsProvider = FutureProvider.autoDispose.family<
    List<Map<String, dynamic>>,
    ({int? branchId, bool allBranches, String search})>((ref, args) async {
  final bizState = ref.watch(businessProvider);
  if (bizState.activeBusinessId == null || bizState.businesses.isEmpty) {
    return [];
  }
  final effectiveBranchId = args.allBranches
      ? null
      : (args.branchId ?? bizState.activeBranchId);
  if (!args.allBranches && effectiveBranchId == null) {
    return [];
  }
  final repo = ref.watch(bookingRepositoryProvider);
  final cancelToken = CancelToken();
  ref.onDispose(() {
    if (!cancelToken.isCancelled) {
      cancelToken.cancel('Superseded by newer addon query');
    }
  });
  return repo.fetchReadyAddons(
    branchId: effectiveBranchId,
    allBranches: args.allBranches,
    search: args.search.trim().isEmpty ? null : args.search.trim(),
    cancelToken: cancelToken,
  );
});
