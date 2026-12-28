part of '../rental_queue_actions.dart';

class _CancelBookingDialog extends StatefulWidget {
  final int bookingId;
  final String bookingCode;
  final int? branchId;
  final double alreadyPaid;
  final ProviderContainer container;
  final ScaffoldMessengerState messenger;
  final VoidCallback? onRefresh;

  const _CancelBookingDialog({
    required this.bookingId,
    required this.bookingCode,
    required this.branchId,
    required this.alreadyPaid,
    required this.container,
    required this.messenger,
    this.onRefresh,
  });

  @override
  State<_CancelBookingDialog> createState() => _CancelBookingDialogState();
}

class _CancelBookingDialogState extends State<_CancelBookingDialog> {
  final _reasonController = TextEditingController();
  final _pinController = TextEditingController();
  late final TextEditingController _refundAmountController;
  late bool _refundCash;
  bool _isSubmitting = false;
  String? _refundError;
  String? _pinError;
  String? _attemptKey;
  String? _attemptKeySignature;

  bool get _isOwner =>
      widget.container.read(businessProvider).isCurrentUserOwner;

  double get _parsedRefundAmount {
    if (widget.alreadyPaid <= 0 || !_refundCash) return 0.0;
    return CurrencyFormatter.parse(_refundAmountController.text);
  }

  bool get _requiresManagerPin => !_isOwner && _parsedRefundAmount > 0;

  @override
  void initState() {
    super.initState();
    _refundCash = widget.alreadyPaid > 0;
    _refundAmountController = TextEditingController(
      text: widget.alreadyPaid > 0 ? widget.alreadyPaid.round().toString() : '',
    );
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _pinController.dispose();
    _refundAmountController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    double? refundAmount;
    String? managerPin;
    if (widget.alreadyPaid > 0 && _refundCash) {
      final parsed = CurrencyFormatter.parse(_refundAmountController.text);
      if (parsed <= 0 || parsed > widget.alreadyPaid) {
        setState(() {
          _refundError =
              'Nominal refund harus antara Rp 1 hingga ${CurrencyFormatter.format(widget.alreadyPaid)}.';
        });
        return;
      }
      refundAmount = parsed;

      if (!_isOwner) {
        final pin = _pinController.text.trim();
        if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
          setState(() {
            _pinError =
                'Masukkan 6 digit PIN Manager untuk menyetujui refund tunai.';
          });
          return;
        }
        managerPin = pin;
      }
    }

    setState(() {
      _isSubmitting = true;
      _refundError = null;
      _pinError = null;
    });
    final trimmedReason = _reasonController.text.trim();
    final resolvedKey = IdempotencyHelper.resolveForSignature(
      currentKey: _attemptKey,
      currentSignature: _attemptKeySignature,
      signature:
          '${widget.bookingId}|${widget.branchId ?? ''}|$_refundCash|${refundAmount?.round() ?? 0}|$trimmedReason',
    );
    _attemptKey = resolvedKey.key;
    _attemptKeySignature = resolvedKey.signature;
    try {
      await runWithShiftRecovery<Map<String, dynamic>>(
        context: context,
        container: widget.container,
        branchId: widget.branchId,
        onModalVisibilityChanged: (isModalOpen) {
          if (mounted) setState(() => _isSubmitting = !isModalOpen);
        },
        action: () => widget.container
            .read(bookingRepositoryProvider)
            .cancelBooking(
              widget.bookingId,
              reason: trimmedReason,
              refundAmount: refundAmount,
              refundMethod: refundAmount != null ? 'cash' : null,
              managerPin: managerPin,
              idempotencyKey: _attemptKey,
              branchId: widget.branchId,
            ),
      );
      _attemptKey = null;
      _attemptKeySignature = null;
      if (mounted) Navigator.pop(context);
      RentalQueueActions.invalidatePostTransactionProvidersWithContainer(
        widget.container,
      );
      if (widget.branchId != null) {
        widget.container.invalidate(
          currentShiftByBranchProvider(widget.branchId),
        );
      }
      widget.container.invalidate(closingSummaryProvider);
      widget.container.invalidate(bookingDetailProvider(widget.bookingId));
      widget.container.invalidate(bookingDetailByBranchProvider);
      widget.onRefresh?.call();
      widget.messenger.showSnackBar(
        SnackBar(
          content: Text(
            refundAmount != null
                ? 'Booking ${widget.bookingCode} dibatalkan & refund tunai ${CurrencyFormatter.format(refundAmount)} dicatat.'
                : 'Booking ${widget.bookingCode} berhasil dibatalkan.',
          ),
          backgroundColor: AppColors.obsidian,
        ),
      );
    } on ShiftRecoveryCancelledException {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
      widget.messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Gagal membatalkan booking: ${ApiClient.extractErrorMessage(e)}',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: const Row(
        children: [
          Icon(Icons.cancel_outlined, color: AppColors.danger, size: 22),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Batalkan Booking',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Booking ${widget.bookingCode} akan dibatalkan dan slot unit akan dilepas kembali ke inventaris.',
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            if (widget.alreadyPaid > 0) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Kembalikan Pembayaran Tunai (Refund)',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Sudah dibayar: ${CurrencyFormatter.format(widget.alreadyPaid)}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          key: const Key('cancel_booking_refund_toggle'),
                          value: _refundCash,
                          activeThumbColor: AppColors.obsidian,
                          onChanged: _isSubmitting
                              ? null
                              : (val) => setState(() {
                                  _refundCash = val;
                                  _refundError = null;
                                  _pinError = null;
                                }),
                        ),
                      ],
                    ),
                    if (_refundCash) ...[
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('cancel_booking_refund_amount_field'),
                        controller: _refundAmountController,
                        enabled: !_isSubmitting,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          setState(() {
                            _refundError = null;
                          });
                        },
                        decoration: InputDecoration(
                          labelText: 'Nominal Refund Tunai',
                          prefixText: 'Rp ',
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: AppColors.border,
                            ),
                          ),
                        ),
                      ),
                      if (_refundError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _refundError!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (_requiresManagerPin) ...[
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('cancel_booking_manager_pin_field'),
                          controller: _pinController,
                          enabled: !_isSubmitting,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          onChanged: (_) {
                            if (_pinError != null) {
                              setState(() => _pinError = null);
                            }
                          },
                          decoration: InputDecoration(
                            labelText: 'PIN Manager',
                            hintText: '6 digit PIN Manager',
                            prefixIcon: const Icon(
                              Icons.lock_outline_rounded,
                              size: 18,
                            ),
                            counterText: '',
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: AppColors.border,
                              ),
                            ),
                          ),
                        ),
                        if (_pinError != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _pinError!,
                            key: const Key('cancel_booking_manager_pin_error'),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _reasonController,
              enabled: !_isSubmitting,
              decoration: InputDecoration(
                hintText: 'Catatan alasan pembatalan (opsional)',
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
          child: const Text(
            'Tutup',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.danger,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Konfirmasi Batal'),
        ),
      ],
    );
  }
}
