import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/models/paginated_result.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/idempotency_helper.dart';

class CashierApiException implements Exception {
  final String message;
  final bool requiresDifferenceReason;

  const CashierApiException(
    this.message, {
    this.requiresDifferenceReason = false,
  });

  @override
  String toString() => message;
}

class CashierRepository {
  final Dio _dio;
  CashierRepository({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  Future<Map<String, dynamic>> fetchClosingSummary({
    int? branchId,
    bool allBranches = false,
    String? date,
    String? startDate,
    String? endDate,
  }) async {
    final queryParams = <String, dynamic>{};
    final headers = <String, dynamic>{};

    if (allBranches) {
      queryParams['all_branches'] = 1;
      headers['X-Branch-Id'] = '';
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
      headers['X-Branch-Id'] = branchId.toString();
    }

    if (startDate != null &&
        startDate.isNotEmpty &&
        endDate != null &&
        endDate.isNotEmpty) {
      queryParams['start_date'] = startDate;
      queryParams['end_date'] = endDate;
    } else if (date != null && date.isNotEmpty) {
      queryParams['date'] = date;
    }
    final response = await _dio.get(
      ApiConstants.closingSummary,
      queryParameters: queryParams.isNotEmpty ? queryParams : null,
      options: headers.isNotEmpty ? Options(headers: headers) : null,
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<List<Map<String, dynamic>>> fetchPaymentMethods({
    int? branchId,
  }) async {
    final queryParams = <String, dynamic>{};
    if (branchId != null) queryParams['branch_id'] = branchId;
    final headers = <String, dynamic>{
      'X-Branch-Id': branchId?.toString() ?? '',
    };
    final response = await _dio.get(
      ApiConstants.paymentMethods,
      queryParameters: queryParams.isNotEmpty ? queryParams : null,
      options: Options(headers: headers),
    );
    final data = response.data['data'];
    if (data is List) {
      return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return [];
  }

  Future<Map<String, dynamic>> fetchPaymentSettings({int? branchId}) async {
    final queryParams = <String, dynamic>{'branch_id': branchId ?? 'all'};
    final headers = <String, dynamic>{
      'X-Branch-Id': branchId?.toString() ?? '',
    };
    final response = await _dio.get(
      ApiConstants.paymentSettings,
      queryParameters: queryParams,
      options: Options(headers: headers),
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> updatePaymentSettings(dynamic payload) async {
    int? branchId;
    if (payload is Map) {
      final raw = payload['branch_id'];
      branchId = raw is num ? raw.toInt() : int.tryParse(raw?.toString() ?? '');
    } else if (payload is FormData) {
      for (final entry in payload.fields) {
        if (entry.key == 'branch_id') {
          branchId = int.tryParse(entry.value);
          break;
        }
      }
    }
    final headers = <String, dynamic>{
      'X-Branch-Id': branchId?.toString() ?? '',
    };
    final queryParams = <String, dynamic>{
      'branch_id': branchId ?? 'all',
    };
    final response = await _dio.request(
      ApiConstants.paymentSettings,
      data: payload,
      queryParameters: queryParams,
      options: Options(
        method: payload is FormData ? 'POST' : 'PUT',
        headers: headers,
      ),
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> processPayment({
    required int bookingId,
    required int? paymentMethodId,
    String? paymentMethodCode,
    double? cashReceived,
    double? amount,
    String? paymentType,
    String? notes,
    String? externalReference,
    String? idempotencyKey,
    bool? frpCleared,
    bool? accountRemoved,
    bool? isHandoverSettlement,
    int? assetUnitId,
    String? collateralType,
    String? collateralTypeId,
    String? collateralTypeName,
    String? collateralStorageSlot,
    double? collateralDepositAmount,
    bool? startNow,
    bool? keepOriginalEndAt,
    int? branchId,
  }) async {
    final payload = <String, dynamic>{
      'booking_id': bookingId,
      'payment_method_id': ?paymentMethodId,
      if (paymentMethodCode != null && paymentMethodCode.trim().isNotEmpty) ...{
        'payment_method': paymentMethodCode.trim().toLowerCase(),
        'payment_channel': paymentMethodCode.trim().toLowerCase(),
      },
    };
    if (cashReceived != null) payload['cash_received'] = cashReceived;
    if (amount != null) payload['amount'] = amount;
    if (paymentType != null) payload['payment_type'] = paymentType;
    if (notes != null) payload['notes'] = notes;
    if (externalReference != null && externalReference.isNotEmpty) {
      payload['external_reference'] = externalReference;
    }
    final effectiveKey =
        (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : IdempotencyHelper.generateUuidV4();
    payload['idempotency_key'] = effectiveKey;
    if (frpCleared != null) payload['frp_cleared'] = frpCleared;
    if (accountRemoved != null) payload['account_removed'] = accountRemoved;
    if (isHandoverSettlement != null) {
      payload['is_handover_settlement'] = isHandoverSettlement;
    }
    if (assetUnitId != null) payload['asset_unit_id'] = assetUnitId;
    if (collateralType != null) payload['collateral_type'] = collateralType;
    if (collateralTypeId != null) {
      payload['collateral_type_id'] = collateralTypeId;
    }
    if (collateralTypeName != null) {
      payload['collateral_type_name'] = collateralTypeName;
    }
    if (collateralStorageSlot != null) {
      payload['collateral_storage_slot'] = collateralStorageSlot;
    }
    if (collateralDepositAmount != null) {
      payload['collateral_deposit_amount'] = collateralDepositAmount;
    }
    if (startNow != null) payload['start_now'] = startNow;
    if (keepOriginalEndAt != null) {
      payload['keep_original_end_at'] = keepOriginalEndAt;
    }

    final headers = <String, dynamic>{
      'X-Idempotency-Key': effectiveKey,
    };
    if (branchId != null) headers['X-Branch-Id'] = branchId.toString();

    final response = await _dio.post(
      ApiConstants.cashierPay,
      data: payload,
      options: headers.isNotEmpty ? Options(headers: headers) : null,
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  String _resolveIdempotencyKey(String? idempotencyKey) {
    return (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : IdempotencyHelper.generateUuidV4();
  }

  Future<Map<String, dynamic>> voidTransaction({
    required int transactionId,
    required String reason,
    String? managerPin,
    String? idempotencyKey,
    int? branchId,
  }) async {
    final effectiveKey = _resolveIdempotencyKey(idempotencyKey);
    final payload = <String, dynamic>{
      'reason': reason,
      'idempotency_key': effectiveKey,
    };
    if (managerPin != null && managerPin.isNotEmpty) {
      payload['manager_pin'] = managerPin;
    }

    final headers = <String, dynamic>{'X-Idempotency-Key': effectiveKey};
    if (branchId != null) headers['X-Branch-Id'] = branchId.toString();

    final response = await _dio.post(
      ApiConstants.voidTransaction(transactionId),
      data: payload,
      options: Options(headers: headers),
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> voidExpense({
    required int expenseId,
    required String reason,
    String? managerPin,
    String? idempotencyKey,
    int? branchId,
  }) async {
    final effectiveKey = _resolveIdempotencyKey(idempotencyKey);
    final payload = <String, dynamic>{
      'reason': reason,
      'idempotency_key': effectiveKey,
    };
    if (managerPin != null && managerPin.isNotEmpty) {
      payload['manager_pin'] = managerPin;
    }

    final headers = <String, dynamic>{'X-Idempotency-Key': effectiveKey};
    if (branchId != null) headers['X-Branch-Id'] = branchId.toString();

    final response = await _dio.post(
      ApiConstants.voidExpense(expenseId),
      data: payload,
      options: Options(headers: headers),
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> fetchReceipt(
    dynamic transactionOrReceiptId, {
    int? branchId,
  }) async {
    final response = await _dio.get(
      ApiConstants.cashierReceipt(transactionOrReceiptId),
      options: branchId != null
          ? Options(headers: {'X-Branch-Id': branchId.toString()})
          : null,
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<List<Map<String, dynamic>>> fetchBookingsForCashier({
    int? branchId,
    bool allBranches = false,
    String? search,
    String? paymentStatus,
  }) async {
    final queryParams = <String, dynamic>{'per_page': 25};
    final headers = <String, dynamic>{};

    if (allBranches) {
      queryParams['all_branches'] = 1;
      headers['X-Branch-Id'] = '';
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
      headers['X-Branch-Id'] = branchId.toString();
    }
    if (search != null && search.isNotEmpty) {
      queryParams['search'] = search;
    }
    if (paymentStatus != null && paymentStatus.isNotEmpty) {
      queryParams['payment_status'] = paymentStatus;
    }
    final response = await _dio.get(
      ApiConstants.bookings,
      queryParameters: queryParams,
      options: headers.isNotEmpty ? Options(headers: headers) : null,
    );
    final data = response.data['data'];
    if (data is Map && data['data'] is List) {
      return (data['data'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    return [];
  }

  Future<Map<String, dynamic>> fetchBookingDetail(
    dynamic bookingId, {
    int? branchId,
  }) async {
    final response = await _dio.get(
      '${ApiConstants.bookings}/$bookingId',
      options: branchId != null
          ? Options(headers: {'X-Branch-Id': branchId.toString()})
          : null,
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> fetchExpenses({
    int? branchId,
    bool allBranches = false,
    String? startDate,
    String? endDate,
  }) async {
    final queryParams = <String, dynamic>{};
    final headers = <String, dynamic>{};

    if (allBranches) {
      queryParams['all_branches'] = 1;
      headers['X-Branch-Id'] = '';
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
      headers['X-Branch-Id'] = branchId.toString();
    }

    if (startDate != null &&
        startDate.isNotEmpty &&
        endDate != null &&
        endDate.isNotEmpty) {
      queryParams['start_date'] = startDate;
      queryParams['end_date'] = endDate;
    }

    final response = await _dio.get(
      ApiConstants.cashierExpenses,
      queryParameters: queryParams.isNotEmpty ? queryParams : null,
      options: headers.isNotEmpty ? Options(headers: headers) : null,
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> createExpense({
    required String title,
    required double amount,
    required String category,
    required String paymentSource,
    int? branchId,
    String? notes,
    String? managerPin,
    String? receiptImageBase64,
    String? idempotencyKey,
  }) async {
    final effectiveKey = _resolveIdempotencyKey(idempotencyKey);
    final payload = <String, dynamic>{
      'title': title,
      'amount': amount,
      'category': category,
      'payment_source': paymentSource,
      'idempotency_key': effectiveKey,
    };
    if (branchId != null) payload['branch_id'] = branchId;
    if (notes != null && notes.isNotEmpty) payload['notes'] = notes;
    if (managerPin != null && managerPin.isNotEmpty) {
      payload['manager_pin'] = managerPin;
    }
    if (receiptImageBase64 != null && receiptImageBase64.isNotEmpty) {
      payload['receipt_image'] = receiptImageBase64;
    }

    final headers = <String, dynamic>{
      'X-Idempotency-Key': effectiveKey,
    };
    if (branchId != null) headers['X-Branch-Id'] = branchId.toString();

    final response = await _dio.post(
      ApiConstants.cashierExpenses,
      data: payload,
      options: Options(headers: headers),
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async {
    final headers = <String, dynamic>{};
    if (branchId != null) headers['X-Branch-Id'] = branchId.toString();

    final response = await _dio.get(
      ApiConstants.currentShift,
      options: headers.isNotEmpty ? Options(headers: headers) : null,
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> openShift({
    required double openingCashFloat,
    int? branchId,
    String? notes,
    String? idempotencyKey,
  }) async {
    final effectiveKey = _resolveIdempotencyKey(idempotencyKey);
    final payload = <String, dynamic>{
      'opening_cash_float': openingCashFloat,
      'idempotency_key': effectiveKey,
    };
    if (branchId != null) payload['branch_id'] = branchId;
    if (notes != null) payload['notes'] = notes;

    final headers = <String, dynamic>{
      'X-Idempotency-Key': effectiveKey,
    };
    if (branchId != null) headers['X-Branch-Id'] = branchId.toString();

    try {
      final response = await _dio.post(
        ApiConstants.openShift,
        data: payload,
        options: Options(headers: headers),
      );
      final data = response.data['data'];
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return {};
    } on DioException catch (e) {
      throw CashierApiException(
        ApiClient.extractErrorMessage(
          e,
          fallback: 'Gagal membuka shift kasir.',
        ),
      );
    }
  }

  Future<Map<String, dynamic>> closeShift({
    required double actualCashCounted,
    int? shiftId,
    String? differenceReason,
    String? closingNotes,
    int? branchId,
    String? idempotencyKey,
  }) async {
    final effectiveKey =
        (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : IdempotencyHelper.generateUuidV4();
    final payload = <String, dynamic>{
      'actual_cash_counted': actualCashCounted,
      'idempotency_key': effectiveKey,
    };
    if (shiftId != null) payload['shift_id'] = shiftId;
    if (branchId != null) payload['branch_id'] = branchId;
    if (differenceReason != null && differenceReason.isNotEmpty) {
      payload['difference_reason'] = differenceReason;
    }
    if (closingNotes != null && closingNotes.isNotEmpty) {
      payload['closing_notes'] = closingNotes;
    }

    final headers = <String, dynamic>{
      'X-Idempotency-Key': effectiveKey,
    };
    if (branchId != null) headers['X-Branch-Id'] = branchId.toString();

    try {
      final response = await _dio.post(
        ApiConstants.closeShift,
        data: payload,
        options: headers.isNotEmpty ? Options(headers: headers) : null,
      );
      final data = response.data['data'];
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return {};
    } on DioException catch (e) {
      final resData = e.response?.data;
      final bool needsReason =
          resData is Map &&
          (resData['requires_difference_reason'] == true ||
              (resData['errors'] is Map &&
                  (resData['errors'] as Map).containsKey('difference_reason')));
      final cleanMessage = ApiClient.extractErrorMessage(
        e,
        fallback: 'Gagal menutup shift kasir.',
      );
      throw CashierApiException(
        cleanMessage,
        requiresDifferenceReason: needsReason,
      );
    }
  }

  Future<List<Map<String, dynamic>>> fetchShiftHistory({
    int? branchId,
    bool allBranches = false,
    String? startDate,
    String? endDate,
    int page = 1,
    int perPage = 50,
  }) async {
    final res = await fetchShiftHistoryPaginated(
      branchId: branchId,
      allBranches: allBranches,
      startDate: startDate,
      endDate: endDate,
      page: page,
      perPage: perPage,
    );
    return res.items;
  }

  Future<PaginatedResult<Map<String, dynamic>>> fetchShiftHistoryPaginated({
    int? branchId,
    bool allBranches = false,
    String? startDate,
    String? endDate,
    int page = 1,
    int perPage = 50,
  }) async {
    final cappedPerPage = perPage.clamp(1, 50);
    final queryParams = <String, dynamic>{
      'page': page,
      'per_page': cappedPerPage,
    };
    final headers = <String, dynamic>{};

    if (allBranches) {
      queryParams['all_branches'] = 1;
      headers['X-Branch-Id'] = '';
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
      headers['X-Branch-Id'] = branchId.toString();
    }

    if (startDate != null &&
        startDate.isNotEmpty &&
        endDate != null &&
        endDate.isNotEmpty) {
      queryParams['start_date'] = startDate;
      queryParams['end_date'] = endDate;
    }

    PaginatedResult<Map<String, dynamic>> parseResponse(
      dynamic rawResponseData,
    ) {
      final data = rawResponseData is Map ? rawResponseData['data'] : null;
      if (data is Map && data['data'] is List) {
        final items = (data['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final currentPage = (data['current_page'] as num?)?.toInt() ?? page;
        final lastPage = (data['last_page'] as num?)?.toInt() ?? currentPage;
        final total = (data['total'] as num?)?.toInt() ?? items.length;
        final actualPerPage =
            (data['per_page'] as num?)?.toInt() ?? cappedPerPage;
        return PaginatedResult(
          items: items,
          currentPage: currentPage,
          lastPage: lastPage,
          total: total,
          perPage: actualPerPage,
          hasMore: currentPage < lastPage,
        );
      }
      if (data is List) {
        final items = data
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        return PaginatedResult(
          items: items,
          currentPage: page,
          lastPage: items.length >= cappedPerPage ? page + 1 : page,
          total: items.length,
          perPage: cappedPerPage,
          hasMore: items.length >= cappedPerPage,
        );
      }
      return PaginatedResult.empty();
    }

    try {
      final response = await _dio.get(
        ApiConstants.shiftHistory,
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
        options: headers.isNotEmpty ? Options(headers: headers) : null,
      );
      return parseResponse(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      final response = await _dio.get(
        ApiConstants.shifts,
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
        options: headers.isNotEmpty ? Options(headers: headers) : null,
      );
      return parseResponse(response.data);
    }
  }

  Future<Map<String, dynamic>> fetchShiftSchedule({int? branchId}) async {
    final queryParams = <String, dynamic>{};
    final headers = <String, dynamic>{};
    if (branchId != null) {
      queryParams['branch_id'] = branchId;
      headers['X-Branch-Id'] = branchId.toString();
    }

    final response = await _dio.get(
      ApiConstants.shiftSchedule,
      queryParameters: queryParams.isNotEmpty ? queryParams : null,
      options: headers.isNotEmpty ? Options(headers: headers) : null,
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<Map<String, dynamic>> updateShiftSchedule(
    Map<String, dynamic> payload, {
    int? branchId,
  }) async {
    final rawBranchId = branchId ?? payload['branch_id'];
    final effectiveBranchId = rawBranchId is num
        ? rawBranchId.toInt()
        : int.tryParse(rawBranchId?.toString().trim() ?? '');
    final response = await _dio.put(
      ApiConstants.shiftSchedule,
      data: payload,
      options: effectiveBranchId != null
          ? Options(headers: {'X-Branch-Id': effectiveBranchId.toString()})
          : null,
    );
    final data = response.data['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }
}
