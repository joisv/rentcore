import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/idempotency_helper.dart';
import '../../../bookings/presentation/rental_queue_actions.dart';
import '../../providers/cashier_provider.dart';
import '../../utils/shift_recovery_helper.dart';

class PosVoidTransactionDialog extends ConsumerStatefulWidget {
  final Map payment;
  final dynamic bookingId;
  final int? branchId;

  const PosVoidTransactionDialog({
    super.key,
    required this.payment,
    required this.bookingId,
    this.branchId,
  });

  @override
  ConsumerState<PosVoidTransactionDialog> createState() =>
      _PosVoidTransactionDialogState();
}

class _PosVoidTransactionDialogState
    extends ConsumerState<PosVoidTransactionDialog> {
  final _reasonController = TextEditingController();
  final _pinController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _isSubmitting = false;
  int _failedAttempts = 0;
  DateTime? _lockoutUntil;
  String? _pinError;
  String? _voidIdempotencyKey;
  Timer? _countdownTimer;

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _reasonController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  void _startLockoutTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_lockoutUntil == null || DateTime.now().isAfter(_lockoutUntil!)) {
        t.cancel();
        setState(() {
          _lockoutUntil = null;
          _failedAttempts = 0;
          _pinError = null;
        });
      } else {
        setState(() {});
      }
    });
  }

  bool _isPinMismatchError(Object err, String message) {
    if (message.toLowerCase().contains('pin')) return true;
    if (err is DioException) {
      final apiErr = err.error;
      if (apiErr is ApiException &&
          apiErr.validationErrors != null &&
          apiErr.validationErrors!.keys
              .any((k) => k.toLowerCase().contains('pin'))) {
        return true;
      }
      final data = err.response?.data;
      if (data is Map) {
        final errors = data['errors'];
        if (errors is Map &&
            errors.keys
                .any((k) => k.toString().toLowerCase().contains('pin'))) {
          return true;
        }
        final code = data['error_code']?.toString().toLowerCase() ?? '';
        if (code.contains('pin')) return true;
      }
    }
    return false;
  }

  Future<void> _handleVoidSubmit() async {
    if (_isSubmitting) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);

    final p = widget.payment;
    final pCode =
        p['transaction_code'] ?? p['receipt_number'] ?? 'TX-${p['id']}';
    _voidIdempotencyKey ??= IdempotencyHelper.generateUuidV4();

    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final repo = container.read(cashierRepositoryProvider);
      await runWithShiftRecovery<void>(
        context: context,
        container: container,
        branchId: widget.branchId,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isSubmitting = !isModalOpen);
        },
        action: () => repo.voidTransaction(
          transactionId: p['id'],
          reason: _reasonController.text.trim(),
          managerPin: _pinController.text.trim().isNotEmpty
              ? _pinController.text.trim()
              : null,
          idempotencyKey: _voidIdempotencyKey,
          branchId: widget.branchId,
        ),
      );
      _voidIdempotencyKey = null;

      _countdownTimer?.cancel();
      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      container.invalidate(bookingDetailProvider(widget.bookingId));
      container.invalidate(bookingDetailByBranchProvider);
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        container,
      );
      container.invalidate(cashierExpensesProvider);

      messenger.showSnackBar(
        SnackBar(
          content: Text('Transaksi $pCode berhasil dibatalkan (void).'),
          backgroundColor: AppColors.success,
        ),
      );
    } on ShiftRecoveryCancelledException {
      if (mounted) setState(() => _isSubmitting = false);
    } catch (e) {
      final errStr = ApiClient.extractErrorMessage(
        e,
        fallback: 'Gagal membatalkan transaksi.',
      );
      final isPinError = _isPinMismatchError(e, errStr);

      if (isPinError) {
        _failedAttempts++;
        if (_failedAttempts >= 3) {
          _lockoutUntil = DateTime.now().add(const Duration(seconds: 30));
          _pinError = 'Terlalu banyak percobaan PIN salah. Terkunci 30 detik.';
          _startLockoutTimer();
        } else {
          _pinError = 'PIN Manager salah ($_failedAttempts/3 percobaan).';
        }
      }

      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal membatalkan transaksi: $errStr'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.payment;
    final pCode =
        p['transaction_code'] ?? p['receipt_number'] ?? 'TX-${p['id']}';
    final pAmt = CurrencyFormatter.parse(p['amount']);
    final isLockedOut =
        _lockoutUntil != null && DateTime.now().isBefore(_lockoutUntil!);
    final remainingSeconds = isLockedOut
        ? _lockoutUntil!.difference(DateTime.now()).inSeconds + 1
        : 0;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.dangerLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.danger,
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'Batalkan Transaksi (Void)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ],
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          pCode,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(pAmt),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Metode: ${(() { final raw = (p['payment_method'] is Map ? p['payment_method']['name'] : p['payment_method']) ?? 'Tunai'; return raw.toString().toLowerCase().contains('qris') ? 'QRIS' : raw; })()} • Tipe: ${p['type_label'] ?? p['type'] ?? 'Bayar'}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Alasan Pembatalan *',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _reasonController,
                decoration: InputDecoration(
                  hintText: 'Contoh: Salah input nominal, duplikasi, dsb.',
                  hintStyle: const TextStyle(fontSize: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                validator: (val) {
                  if (val == null || val.trim().length < 5) {
                    return 'Alasan wajib diisi minimal 5 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              const Text(
                'PIN Manager Cabang',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
              const Text(
                'Diperlukan jika Anda bukan Owner/Admin bisnis.',
                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _pinController,
                obscureText: true,
                enabled: !isLockedOut,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(
                  hintText: isLockedOut
                      ? 'Terkunci sementara'
                      : '6 digit PIN Manager',
                  hintStyle: const TextStyle(fontSize: 12),
                  counterText: '',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              if (isLockedOut) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.lock_clock_rounded,
                        color: AppColors.danger,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Akses PIN dikunci sementara: $remainingSeconds detik tersisa.',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.danger,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (_pinError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _pinError!,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.danger,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting
              ? null
              : () {
                  _countdownTimer?.cancel();
                  Navigator.pop(context);
                },
          child: const Text('Batal'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.danger,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: (_isSubmitting || isLockedOut) ? null : _handleVoidSubmit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  isLockedOut
                      ? 'Terkunci ($remainingSeconds s)'
                      : 'Void Transaksi',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
        ),
      ],
    );
  }
}
