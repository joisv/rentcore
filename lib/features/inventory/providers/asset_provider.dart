import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/business_provider.dart';
import '../data/asset_repository.dart';

final assetRepositoryProvider = Provider<AssetRepository>((ref) {
  return AssetRepository();
});

/// Sorts physical assets by newest created first (`created_at DESC`, fallback `id DESC`).
List<Map<String, dynamic>> sortAssetsNewestFirst(List<Map<String, dynamic>> items) {
  final sorted = List<Map<String, dynamic>>.from(items);
  sorted.sort((a, b) {
    final aCreated = DateTime.tryParse(a['created_at']?.toString() ?? '');
    final bCreated = DateTime.tryParse(b['created_at']?.toString() ?? '');
    if (aCreated != null && bCreated != null) {
      final cmp = bCreated.compareTo(aCreated);
      if (cmp != 0) return cmp;
    } else if (bCreated != null) {
      return 1;
    } else if (aCreated != null) {
      return -1;
    }
    final aId = int.tryParse(a['id']?.toString() ?? '') ?? 0;
    final bId = int.tryParse(b['id']?.toString() ?? '') ?? 0;
    return bId.compareTo(aId);
  });
  return sorted;
}

class AssetStatusFilterNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(businessProvider.select((s) => s.activeBusinessId));
    return null;
  }

  void setFilter(String? status) {
    state = status;
  }
}

final selectedAssetStatusFilterProvider = NotifierProvider<AssetStatusFilterNotifier, String?>(
  AssetStatusFilterNotifier.new,
);

class AssetCategoryFilterNotifier extends Notifier<int?> {
  @override
  int? build() {
    ref.watch(businessProvider.select((s) => s.activeBusinessId));
    return null;
  }

  void setFilter(int? categoryId) {
    state = categoryId;
  }
}

final selectedAssetCategoryFilterProvider = NotifierProvider<AssetCategoryFilterNotifier, int?>(
  AssetCategoryFilterNotifier.new,
);

class AssetSearchQueryNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(businessProvider.select((s) => s.activeBusinessId));
    return '';
  }

  void setSearch(String query) {
    state = query;
  }
}

final assetSearchQueryProvider = NotifierProvider<AssetSearchQueryNotifier, String>(
  AssetSearchQueryNotifier.new,
);

class CatalogSearchQueryNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(businessProvider.select((s) => s.activeBusinessId));
    return '';
  }

  void setSearch(String query) {
    state = query;
  }
}

final catalogSearchQueryProvider = NotifierProvider<CatalogSearchQueryNotifier, String>(
  CatalogSearchQueryNotifier.new,
);

final categoriesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final activeBusinessId = ref.watch(
    businessProvider.select((s) => s.activeBusinessId),
  );
  if (activeBusinessId == null) {
    return [];
  }
  final repo = ref.watch(assetRepositoryProvider);
  return repo.fetchCategories();
});

final productsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final (activeBusinessId, activeBranchId, _) = ref.watch(
    businessProvider.select(
      (s) => (s.activeBusinessId, s.activeBranchId, s.businesses.isEmpty),
    ),
  );
  if (activeBusinessId == null) {
    return [];
  }
  final repo = ref.watch(assetRepositoryProvider);
  final categoryId = ref.watch(selectedAssetCategoryFilterProvider);
  final search = ref.watch(catalogSearchQueryProvider);
  final cancelToken = CancelToken();
  ref.onDispose(() {
    if (!cancelToken.isCancelled) {
      cancelToken.cancel('Superseded by newer catalog query');
    }
  });

  return repo.fetchProducts(
    categoryId: categoryId,
    search: search.isEmpty ? null : search,
    branchId: activeBranchId,
    allBranches: activeBranchId == null,
    cancelToken: cancelToken,
  );
});

final inventoryListProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final (activeBusinessId, activeBranchId, _) = ref.watch(
    businessProvider.select(
      (s) => (s.activeBusinessId, s.activeBranchId, s.businesses.isEmpty),
    ),
  );
  if (activeBusinessId == null) {
    return [];
  }
  final repo = ref.watch(assetRepositoryProvider);
  final status = ref.watch(selectedAssetStatusFilterProvider);
  final categoryId = ref.watch(selectedAssetCategoryFilterProvider);
  final search = ref.watch(assetSearchQueryProvider);
  final cancelToken = CancelToken();
  ref.onDispose(() {
    if (!cancelToken.isCancelled) {
      cancelToken.cancel('Superseded by newer inventory query');
    }
  });

  try {
    final list = await repo.fetchAssets(
      status: status,
      categoryId: categoryId,
      search: search.isEmpty ? null : search,
      branchId: activeBranchId,
      allBranches: activeBranchId == null,
      cancelToken: cancelToken,
    );
    final seenIds = <dynamic>{};
    final deduped = list.where((item) {
      final id = item['id'];
      return id == null || seenIds.add(id);
    }).toList();
    return sortAssetsNewestFirst(deduped);
  } catch (e) {
    rethrow;
  }
});

final catalogModelsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final (activeBusinessId, activeBranchId, isConsolidated) = ref.watch(
    businessProvider.select(
      (s) => (s.activeBusinessId, s.activeBranchId, s.isConsolidated),
    ),
  );
  if (activeBusinessId == null) {
    return [];
  }
  final repo = ref.watch(assetRepositoryProvider);
  final categoryId = ref.watch(selectedAssetCategoryFilterProvider);
  return repo.fetchModels(
    categoryId: categoryId,
    branchId: activeBranchId,
    allBranches: isConsolidated,
  );
});

final allCatalogModelsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final (activeBusinessId, activeBranchId, isConsolidated) = ref.watch(
    businessProvider.select(
      (s) => (s.activeBusinessId, s.activeBranchId, s.isConsolidated),
    ),
  );
  if (activeBusinessId == null) {
    return [];
  }
  final repo = ref.watch(assetRepositoryProvider);
  return repo.fetchModels(
    branchId: activeBranchId,
    allBranches: isConsolidated,
  );
});

/// Parses booleans (`true`/`false`, `1`/`0`, `'true'`/`'false'`, `'1'`/`'0'`),
/// strictly defaulting to [defaultValue] (`false`).
bool parseBoolFlag(dynamic value, {bool defaultValue = false}) {
  if (value == null) return defaultValue;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    if (normalized == 'true' || normalized == '1') return true;
    if (normalized == 'false' || normalized == '0' || normalized.isEmpty) {
      return false;
    }
  }
  return defaultValue;
}

/// Reliably determines whether an inventory unit payload is marked as an add-on.
/// Checks top-level `is_addon` first, then nested `model`/`product_model`/`asset_model`
/// `is_addon`, defaulting strictly to `false` (never falling back to category flags).
bool parseUnitIsAddon(dynamic unit) {
  if (unit is! Map) return false;
  if (unit.containsKey('is_addon') && unit['is_addon'] != null) {
    return parseBoolFlag(unit['is_addon']);
  }
  final model = unit['model'] ?? unit['product_model'] ?? unit['asset_model'];
  if (model is Map && model['is_addon'] != null) {
    return parseBoolFlag(model['is_addon']);
  }
  return false;
}

/// Reliably determines whether a product model payload is marked as an add-on.
bool parseModelIsAddon(dynamic model) {
  if (model is! Map) return false;
  return parseBoolFlag(model['is_addon']);
}

