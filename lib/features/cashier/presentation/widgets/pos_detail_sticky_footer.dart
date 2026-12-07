import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/thermal_printer_service.dart';
import '../../../../shared/widgets/thermal_receipt_preview_dialog.dart';
import '../../../auth/providers/business_provider.dart';
import '../../../bookings/presentation/rental_queue_actions.dart';
import '../../../printer/providers/printer_provider.dart';
import '../../providers/cashier_provider.dart';

class PosDetailStickyFooter extends ConsumerWidget {
  final Map<String, dynamic> booking;
  final bool isAwaitingHandover;
  final bool isOverduePickup;
  final double remainingDue;
  final ValueChanged<Map<String, dynamic>>? onPaymentRequested;

  const PosDetailStickyFooter({
    super.key,
    required this.booking,
    required this.isAwaitingHandover,
    required this.isOverduePickup,
    required this.remainingDue,
    this.onPaymentRequested,
  });

  Future<void> _printBookingReceipt(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> b, {
    bool isReprint = true,
  }) async {
    try {
      final repo = ref.read(cashierRepositoryProvider);
      final payments = (b['payments'] as List?) ?? [];
      final latestTx = payments.isNotEmpty ? payments.last : null;
      final receiptId =
          latestTx?['receipt_number'] ?? latestTx?['id'] ?? b['id'];

      final receiptData = await repo.fetchReceipt(
        receiptId,
        branchId: RentalQueueActions.resolveBookingBranchId(b),
      );
      if (!context.mounted) return;

      final bizState = ref.read(businessProvider);
      final printerSettings = ref.read(printerProvider).settings;
      final document = ReceiptDocumentData.fromTransaction(
        business: bizState,
        booking: b,
        receiptData: receiptData,
        settings: printerSettings,
        title: 'STRUK TRANSAKSI POS',
        isReprint: isReprint,
      );

      showDialog(
        context: context,
        builder: (ctx) => ThermalReceiptPreviewDialog.fromDocument(
          title: isReprint ? 'Cetak Ulang Struk POS' : 'Struk Transaksi POS',
          document: document,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Gagal mencetak struk: ${ApiClient.extractErrorMessage(e)}',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = booking;
    final showOverdueActions = isAwaitingHandover && isOverduePickup;
    final showPayPrimary = !showOverdueActions && remainingDue > 0;

    return SafeArea(
      top: false,
      child: Container(
        color: const Color(0xFFFFFFFF),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showOverdueActions) ...[
              SizedBox(
                height: 46,
                child: ElevatedButton(
                  key: const Key('detail_handover_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F172A),
                    foregroundColor: const Color(0xFFFFFFFF),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () {
                    final nav = Navigator.of(context);
                    final container = ProviderScope.containerOf(
                      context,
                      listen: false,
                    );
                    nav.pop();
                    RentalQueueActions.handleHandoverUnit(
                      nav.context,
                      ref,
                      b,
                      container: container,
                    );
                  },
                  child: const Text(
                    'Serahkan Unit',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: OutlinedButton(
                        key: const Key('detail_extend_pickup_button'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFFFFF),
                          foregroundColor: const Color(0xFF0F172A),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () async {
                          await RentalQueueActions.extendPickupGrace(
                            context,
                            ref,
                            b,
                            additionalMinutes: 30,
                          );
                        },
                        child: const Text(
                          'Perpanjang (+30m)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: OutlinedButton(
                        key: const Key('detail_mark_noshow_button'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFFFFF),
                          foregroundColor: const Color(0xFFDC2626),
                          side: const BorderSide(color: Color(0xFFFECACA)),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          RentalQueueActions.confirmMarkNoShow(
                            context,
                            ref,
                            b,
                            onRefresh: () {
                              if (Navigator.canPop(context)) {
                                Navigator.pop(context);
                              }
                            },
                          );
                        },
                        child: const Text(
                          'Tandai No-Show',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 40,
                child: OutlinedButton.icon(
                  key: const Key('reprint_receipt_button'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xFFFFFFFF),
                    foregroundColor: const Color(0xFF0F172A),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.print_outlined, size: 16),
                  label: const Text(
                    'Cetak Ulang Struk',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                  onPressed: () =>
                      _printBookingReceipt(context, ref, b, isReprint: true),
                ),
              ),
            ] else ...[
              if (showPayPrimary) ...[
                SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: const Color(0xFFFFFFFF),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text(
                      'Bayar di Kasir',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                      onPaymentRequested?.call(b);
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                height: 40,
                child: OutlinedButton.icon(
                  key: const Key('reprint_receipt_button'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xFFFFFFFF),
                    foregroundColor: const Color(0xFF0F172A),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.print_outlined, size: 17),
                  label: const Text(
                    'Cetak Ulang Struk',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                  onPressed: () =>
                      _printBookingReceipt(context, ref, b, isReprint: true),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
