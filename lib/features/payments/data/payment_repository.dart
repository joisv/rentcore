import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/idempotency_helper.dart';
import '../../bookings/data/booking_repository.dart';
import '../../bookings/providers/booking_provider.dart';
import '../../cashier/data/cashier_repository.dart';
import '../../cashier/providers/cashier_provider.dart';
import '../models/payment_context.dart';

final paymentRepositoryProvider = Provider<PaymentRepository>((ref) {
  return PaymentRepository(
    cashierRepo: ref.watch(cashierRepositoryProvider),
    bookingRepo: ref.watch(bookingRepositoryProvider),
  );
});

class PaymentRepository {
  final CashierRepository _cashierRepo;
  final BookingRepository _bookingRepo;

  PaymentRepository({
    CashierRepository? cashierRepo,
    BookingRepository? bookingRepo,
  })  : _cashierRepo = cashierRepo ?? CashierRepository(),
        _bookingRepo = bookingRepo ?? BookingRepository();

  Future<List<Map<String, dynamic>>> fetchPaymentMethods() async {
    return _cashierRepo.fetchPaymentMethods();
  }

  Future<PaymentResult> executePayment({
    required PaymentContext context,
    required int? paymentMethodId,
    required String paymentMethodCode,
    required String paymentMethodName,
    required double amountToPay,
    required double cashReceived,
    String? notes,
    String? externalReference,
    String? idempotencyKey,
  }) async {
    final normalizedCode = paymentMethodCode.trim().toLowerCase();
    final isCash = normalizedCode == 'cash';
    final effectiveIdempotencyKey =
        (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : ((context.idempotencyKey != null &&
                  context.idempotencyKey!.trim().isNotEmpty)
              ? context.idempotencyKey!.trim()
              : IdempotencyHelper.generateUuidV4());

    switch (context.transactionType) {
      case PaymentTransactionType.booking:
        final payload = Map<String, dynamic>.from(context.extraPayload ?? {});
        if (context.branchId != null) {
          payload['branch_id'] ??= context.branchId;
          payload['affiliate_id'] ??= context.branchId;
        }
        if (paymentMethodId != null) {
          payload['payment_method_id'] = paymentMethodId;
        }
        if (normalizedCode.isNotEmpty) {
          payload['payment_method'] = normalizedCode;
          payload['payment_channel'] = normalizedCode;
        }
        payload['cash_received'] = isCash ? cashReceived : amountToPay;
        if (!isCash && externalReference != null && externalReference.trim().isNotEmpty) {
          payload['external_reference'] = externalReference.trim();
        }
        if (context.isDownPayment) {
          payload['paid_amount'] ??= amountToPay;
          payload['dp_amount'] ??= amountToPay;
        }

        final data = await _bookingRepo.createRental(
          payload,
          idempotencyKey: effectiveIdempotencyKey,
        );
        final change = isCash ? (cashReceived - amountToPay).clamp(0.0, double.infinity) : 0.0;
        final payments = (data['payments'] as List?) ?? [];
        final latestPayment = payments.isNotEmpty ? payments.last as Map? : null;
        final isPartial = context.isDownPayment ||
            data['payment_status']?.toString().toLowerCase() == 'partial';

        return PaymentResult(
          status: isPartial ? PaymentStatus.partial : PaymentStatus.completed,
          transactionCode: latestPayment?['transaction_code'] ?? data['booking_code'],
          receiptNumber: latestPayment?['receipt_number'] ?? data['booking_code'],
          amountPaid: amountToPay,
          cashReceived: isCash ? cashReceived : amountToPay,
          cashChange: change,
          paymentMethodCode: paymentMethodCode,
          paymentMethodName: paymentMethodName,
          responseData: data,
        );

      case PaymentTransactionType.extension:
        final extra = context.extraPayload ?? {};
        final bookingItemId = (extra['booking_item_id'] as num?)?.toInt();
        final extensionSubtotal =
            (extra['extension_subtotal'] as num?)?.toDouble();
        final voucherCode = extra['voucher_code']?.toString();
        final voucherId = (extra['voucher_id'] as num?)?.toInt();
        final effectiveExternalRef = (!isCash &&
                externalReference != null &&
                externalReference.trim().isNotEmpty)
            ? externalReference.trim()
            : null;
        final data = bookingItemId != null
            ? await _bookingRepo.adjustDuration(
                bookingId: context.bookingId ?? 0,
                bookingItemId: bookingItemId,
                direction: 'increase',
                hoursDelta: context.additionalHours ?? 6,
                additionalFee: amountToPay,
                extensionSubtotal: extensionSubtotal,
                voucherCode: voucherCode,
                voucherId: voucherId,
                paymentMethodId: paymentMethodId,
                paymentMethodCode: paymentMethodCode,
                cashReceived: isCash ? cashReceived : amountToPay,
                externalReference: effectiveExternalRef,
                notes: notes,
                idempotencyKey: effectiveIdempotencyKey,
                branchId: context.branchId,
              )
            : await _bookingRepo.extendRental(
                context.bookingId ?? 0,
                context.additionalHours ?? 6,
                fee: amountToPay,
                extensionSubtotal: extensionSubtotal,
                voucherCode: voucherCode,
                voucherId: voucherId,
                paymentMethodId: paymentMethodId,
                paymentMethodCode: paymentMethodCode,
                cashReceived: isCash ? cashReceived : amountToPay,
                externalReference: effectiveExternalRef,
                notes: notes,
                idempotencyKey: effectiveIdempotencyKey,
                branchId: context.branchId,
              );

        final payment = data['payment'] as Map?;
        final change = (payment?['cash_change'] != null)
            ? CurrencyFormatter.parse(payment!['cash_change'])
            : (isCash ? (cashReceived - amountToPay).clamp(0.0, double.infinity) : 0.0);

        return PaymentResult(
          status: PaymentStatus.completed,
          transactionCode: payment?['transaction_code'] ?? data['adjustment']?['id']?.toString() ?? data['extension']?['id']?.toString(),
          receiptNumber: payment?['receipt_number'] ?? data['receipt_number'],
          amountPaid: amountToPay,
          cashReceived: isCash ? cashReceived : amountToPay,
          cashChange: change,
          paymentMethodCode: paymentMethodCode,
          paymentMethodName: paymentMethodName,
          responseData: data,
        );

      case PaymentTransactionType.exchange:
        final exchangePayload = Map<String, dynamic>.from(
          (context.extraPayload?['exchange_payload'] as Map?) ?? {},
        );
        if (paymentMethodId != null) {
          exchangePayload['payment_method_id'] = paymentMethodId;
        }
        if (normalizedCode.isNotEmpty) {
          exchangePayload['payment_method'] = normalizedCode;
          exchangePayload['payment_channel'] = normalizedCode;
        }
        final effectiveCashReceived = isCash ? cashReceived : amountToPay;
        exchangePayload['cash_received'] = effectiveCashReceived;
        exchangePayload['paid_amount'] = amountToPay;
        exchangePayload['amount_paid'] = amountToPay;
        if (!isCash &&
            externalReference != null &&
            externalReference.trim().isNotEmpty) {
          exchangePayload['payment_reference'] = externalReference.trim();
          exchangePayload['external_reference'] = externalReference.trim();
        }
        if (notes != null && notes.trim().isNotEmpty) {
          exchangePayload['notes'] = notes.trim();
        }
        exchangePayload['idempotency_key'] = effectiveIdempotencyKey;

        final data = await _bookingRepo.exchangeRentalUnit(
          context.bookingId ?? 0,
          exchangePayload,
          idempotencyKey: effectiveIdempotencyKey,
          branchId: context.branchId,
        );

        final payment = data['payment'] as Map?;
        final receiptData = data['receipt_data'] as Map?;
        final change = (payment?['cash_change'] != null)
            ? CurrencyFormatter.parse(payment!['cash_change'])
            : ((receiptData?['cash_change'] != null)
                ? CurrencyFormatter.parse(receiptData!['cash_change'])
                : (isCash
                    ? (cashReceived - amountToPay).clamp(0.0, double.infinity)
                    : 0.0));

        return PaymentResult(
          status: PaymentStatus.completed,
          transactionCode: payment?['transaction_code']?.toString() ??
              data['exchange']?['exchange_reference']?.toString(),
          receiptNumber: receiptData?['receipt_number']?.toString() ??
              payment?['receipt_number']?.toString(),
          amountPaid: amountToPay,
          cashReceived: effectiveCashReceived,
          cashChange: change,
          paymentMethodCode: paymentMethodCode,
          paymentMethodName: paymentMethodName,
          responseData: data,
        );

      case PaymentTransactionType.penalty:
      case PaymentTransactionType.settlement:
        if (context.transactionType == PaymentTransactionType.penalty &&
            context.extraPayload?['is_return_workflow'] == true) {
          final returnPayload = Map<String, dynamic>.from(context.extraPayload?['return_payload'] ?? {});
          if (paymentMethodId != null) {
            returnPayload['penalty_payment_method_id'] = paymentMethodId;
          }
          if (normalizedCode.isNotEmpty) {
            returnPayload['payment_method'] = normalizedCode;
            returnPayload['payment_channel'] = normalizedCode;
          }
          returnPayload['cash_received'] = isCash ? cashReceived : amountToPay;
          if (!isCash &&
              externalReference != null &&
              externalReference.trim().isNotEmpty) {
            final ref = externalReference.trim();
            returnPayload['external_reference'] = ref;
            returnPayload['payment_reference'] = ref;
          }
          returnPayload['late_fee'] ??= amountToPay;
          returnPayload['total_penalty'] ??= amountToPay;
          returnPayload['penalty_amount'] ??= amountToPay;
          if (context.extraPayload?['frp_cleared'] != null) {
            returnPayload['frp_cleared'] ??= context.extraPayload!['frp_cleared'];
          }
          if (context.extraPayload?['account_removed'] != null) {
            returnPayload['account_removed'] ??= context.extraPayload!['account_removed'];
          }
          if (notes != null && notes.isNotEmpty) {
            returnPayload['staff_notes'] = notes;
          }

          final data = await _bookingRepo.processReturn(
            context.bookingId ?? 0,
            returnPayload,
            idempotencyKey: effectiveIdempotencyKey,
            branchId: context.branchId,
          );

          final booking = data['booking'] as Map?;
          final payments = (booking?['payments'] as List?) ?? [];
          Map? latestPenaltyPayment;
          for (final p in payments.reversed) {
            if (p is Map && p['type']?.toString().toLowerCase() == 'penalty') {
              latestPenaltyPayment = p;
              break;
            }
          }

          final change = isCash ? (cashReceived - amountToPay).clamp(0.0, double.infinity) : 0.0;

          final double actualAmountPaid = latestPenaltyPayment?['amount'] != null
              ? (double.tryParse(latestPenaltyPayment!['amount'].toString()) ?? amountToPay)
              : amountToPay;
          final double actualCashReceived = latestPenaltyPayment?['cash_received'] != null
              ? (double.tryParse(latestPenaltyPayment!['cash_received'].toString()) ?? (isCash ? cashReceived : amountToPay))
              : (isCash ? cashReceived : amountToPay);
          final double actualChange = latestPenaltyPayment?['cash_change'] != null
              ? (double.tryParse(latestPenaltyPayment!['cash_change'].toString()) ?? change)
              : change;

          return PaymentResult(
            status: PaymentStatus.completed,
            transactionCode: latestPenaltyPayment?['transaction_code'] ?? data['id']?.toString(),
            receiptNumber: latestPenaltyPayment?['receipt_number'],
            amountPaid: actualAmountPaid,
            cashReceived: actualCashReceived,
            cashChange: actualChange,
            paymentMethodCode: paymentMethodCode,
            paymentMethodName: paymentMethodName,
            responseData: data,
          );
        }

        final data = await _cashierRepo.processPayment(
          bookingId: context.bookingId ?? 0,
          paymentMethodId: paymentMethodId,
          paymentMethodCode: paymentMethodCode,
          amount: amountToPay,
          paymentType: context.transactionType == PaymentTransactionType.penalty ? 'penalty' : 'settlement',
          cashReceived: isCash ? cashReceived : amountToPay,
          notes: notes,
          externalReference: (!isCash && externalReference != null && externalReference.trim().isNotEmpty)
              ? externalReference.trim()
              : null,
          frpCleared: context.extraPayload?['frp_cleared'] as bool?,
          accountRemoved: context.extraPayload?['account_removed'] as bool?,
          isHandoverSettlement: context.isHandoverSettlement
              ? true
              : context.extraPayload?['is_handover_settlement'] as bool?,
          assetUnitId: (context.extraPayload?['asset_unit_id'] as num?)?.toInt(),
          collateralType: context.extraPayload?['collateral_type']?.toString(),
          collateralTypeId:
              context.extraPayload?['collateral_type_id']?.toString(),
          collateralTypeName:
              context.extraPayload?['collateral_type_name']?.toString(),
          collateralStorageSlot:
              context.extraPayload?['collateral_storage_slot']?.toString(),
          collateralDepositAmount: CurrencyFormatter.parse(
            context.extraPayload?['collateral_deposit_amount'],
          ) > 0
              ? CurrencyFormatter.parse(
                  context.extraPayload?['collateral_deposit_amount'],
                )
              : null,
          startNow: context.extraPayload?['start_now'] as bool?,
          keepOriginalEndAt:
              context.extraPayload?['keep_original_end_at'] as bool?,
          idempotencyKey: effectiveIdempotencyKey,
          branchId: context.branchId,
        );

        final payment = data['payment'] as Map?;
        final rawChange = data['cash_change'] ?? payment?['cash_change'];
        final change = rawChange != null
            ? CurrencyFormatter.parse(rawChange)
            : (isCash
                  ? (cashReceived - amountToPay).clamp(0.0, double.infinity)
                  : 0.0);

        return PaymentResult(
          status: PaymentStatus.completed,
          transactionCode: payment?['transaction_code'] ?? data['transaction_code'],
          receiptNumber: data['receipt_number'] ?? payment?['receipt_number'],
          amountPaid: amountToPay,
          cashReceived: isCash ? cashReceived : amountToPay,
          cashChange: change,
          paymentMethodCode: paymentMethodCode,
          paymentMethodName: paymentMethodName,
          responseData: data,
        );
    }
  }
}
