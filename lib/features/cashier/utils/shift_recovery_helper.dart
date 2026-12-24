import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../presentation/widgets/quick_open_shift_modal.dart';
import '../providers/cashier_provider.dart';

/// Thrown by [runWithShiftRecovery] when the user cancels [QuickOpenShiftModal].
class ShiftRecoveryCancelledException implements Exception {
  const ShiftRecoveryCancelledException();
}

/// Returns true when [error] represents HTTP `422` with `code == 'SHIFT_NOT_ACTIVE'`.
bool isShiftNotActiveError(Object error) {
  final code = ApiClient.extractErrorCode(error);
  if (code == 'SHIFT_NOT_ACTIVE') {
    if (error is ApiException &&
        error.statusCode != null &&
        error.statusCode != 422) {
      return false;
    }
    if (error is DioException &&
        error.response?.statusCode != null &&
        error.response?.statusCode != 422) {
      return false;
    }
    return true;
  }

  final int? statusCode = error is ApiException
      ? error.statusCode
      : (error is DioException ? error.response?.statusCode : null);
  if (statusCode != 422) return false;

  Object? codeErrors;
  if (error is ApiException) {
    codeErrors = error.validationErrors?['code'];
  } else if (error is DioException && error.response?.data is Map) {
    final errors = (error.response!.data as Map)['errors'];
    if (errors is Map) codeErrors = errors['code'];
  }
  return codeErrors is List &&
      codeErrors.any(
        (e) => e.toString().trim().toUpperCase() == 'SHIFT_NOT_ACTIVE',
      );
}

typedef ShiftModalOpener = Future<bool?> Function(
  BuildContext context,
  int? branchId,
  String? branchName,
);

/// Executes [action] and, if the backend returns `422 SHIFT_NOT_ACTIVE`,
/// opens [QuickOpenShiftModal] so the cashier can open a shift in 1 tap,
/// refreshes shift providers, and retries [action] ONCE (preserving the
/// caller's sticky `X-Idempotency-Key`).
///
/// - If the user dismisses the modal, throws [ShiftRecoveryCancelledException].
/// - Never loops: any error from the single retry is rethrown directly.
Future<T> runWithShiftRecovery<T>({
  required BuildContext context,
  WidgetRef? ref,
  ProviderContainer? container,
  required int? branchId,
  String? branchName,
  required Future<T> Function() action,
  ValueChanged<bool>? onModalVisibilityChanged,
  ShiftModalOpener? openShiftModal,
}) async {
  assert(
    ref != null || container != null,
    'Either ref or container must be provided to runWithShiftRecovery.',
  );
  final effectiveContainer =
      container ?? ProviderScope.containerOf(context, listen: false);

  try {
    return await action();
  } catch (e) {
    if (!isShiftNotActiveError(e) || !context.mounted) rethrow;

    onModalVisibilityChanged?.call(true);
    final opened = await (openShiftModal != null
        ? openShiftModal(context, branchId, branchName)
        : QuickOpenShiftModal.show(
            context,
            branchId: branchId,
            branchName: branchName,
            showSuccessSnackBar: false,
            invalidateShiftProviders: false,
          ));

    if (opened != true) {
      throw const ShiftRecoveryCancelledException();
    }

    onModalVisibilityChanged?.call(false);
    effectiveContainer.invalidate(currentShiftProvider);
    if (branchId != null) {
      effectiveContainer.invalidate(currentShiftByBranchProvider(branchId));
    } else {
      effectiveContainer.invalidate(currentShiftByBranchProvider);
    }

    // Single retry only: any error here surfaces directly without reopening the modal.
    return await action();
  }
}
