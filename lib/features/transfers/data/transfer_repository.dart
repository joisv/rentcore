import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/idempotency_helper.dart';

class TransferRepository {
  final ApiClient _client = ApiClient();

  String _resolveKey(String? idempotencyKey) {
    final trimmed = idempotencyKey?.trim();
    return (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : IdempotencyHelper.generateUuidV4();
  }

  Options _mutationOptions(String key, int? branchId) => Options(
    headers: {
      'X-Idempotency-Key': key,
      if (branchId != null) 'X-Branch-Id': branchId.toString(),
    },
  );

  Future<List<Map<String, dynamic>>> fetchTransfers({
    String? direction,
    String? status,
  }) async {
    final queryParams = <String, dynamic>{'per_page': 50};
    if (direction != null && direction.isNotEmpty) queryParams['direction'] = direction;
    if (status != null && status.isNotEmpty) queryParams['status'] = status;

    final response = await _client.dio.get(
      ApiConstants.transfers,
      queryParameters: queryParams,
    );
    final rawData = response.data is Map ? response.data['data'] : null;
    final list = rawData is List
        ? rawData
        : (rawData is Map && rawData['data'] is List
            ? rawData['data'] as List
            : const []);
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchDestinationAffiliates() async {
    final response = await _client.dio.get(ApiConstants.transferDestinations);
    final data = response.data['data'] as List;
    return data.map((e) => e as Map<String, dynamic>).toList();
  }

  Future<List<Map<String, dynamic>>> fetchRecipients(int branchId) async {
    final response = await _client.dio.get(ApiConstants.transferRecipients(branchId));
    final data = response.data['data'] as List;
    return data.map((e) => e as Map<String, dynamic>).toList();
  }

  Future<Map<String, dynamic>> createTransfer({
    required int assetId,
    int? fromBranchId,
    required int toAffiliateId,
    required String recipientId,
    String? notes,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final headers = <String, dynamic>{'X-Idempotency-Key': key};
    if (fromBranchId != null) {
      headers['X-Branch-Id'] = fromBranchId.toString();
    }
    final response = await _client.dio.post(
      ApiConstants.transfers,
      data: {
        'asset_id': assetId,
        if (fromBranchId != null) ...{
          'branch_id': fromBranchId,
          'from_affiliate_id': fromBranchId,
          'from_branch_id': fromBranchId,
        },
        'to_affiliate_id': toAffiliateId,
        'recipient_id': recipientId,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        'idempotency_key': key,
      },
      options: Options(headers: headers),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> approveTransfer(
    int transferId, {
    int? branchId,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final response = await _client.dio.post(
      ApiConstants.approveTransfer(transferId),
      data: {'idempotency_key': key},
      options: _mutationOptions(key, branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> rejectTransfer(
    int transferId,
    String reason, {
    int? branchId,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final response = await _client.dio.post(
      ApiConstants.rejectTransfer(transferId),
      data: {
        'rejection_reason': reason,
        'idempotency_key': key,
      },
      options: _mutationOptions(key, branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> receiveTransfer(
    int transferId, {
    int? branchId,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final response = await _client.dio.post(
      ApiConstants.receiveTransfer(transferId),
      data: {'idempotency_key': key},
      options: _mutationOptions(key, branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> cancelTransfer(
    int transferId, {
    int? branchId,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final response = await _client.dio.post(
      ApiConstants.cancelTransfer(transferId),
      data: {'idempotency_key': key},
      options: _mutationOptions(key, branchId),
    );
    return response.data['data'];
  }
}
