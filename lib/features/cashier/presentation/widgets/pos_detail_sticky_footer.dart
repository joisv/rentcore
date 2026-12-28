import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/responsive_layout.dart';
import '../../../bookings/presentation/rental_queue_actions.dart';

class PosDetailStickyFooter extends ConsumerWidget {
  final Map<String, dynamic> booking;
  final bool isAwaitingHandover;
  final bool isOverduePickup;
  final double remainingDue;
  final double totalAmount;
  final ValueChanged<Map<String, dynamic>>? onPaymentRequested;

  const PosDetailStickyFooter({
    super.key,
    required this.booking,
    required this.isAwaitingHandover,
    required this.isOverduePickup,
    required this.remainingDue,
    this.totalAmount = 0,
    this.onPaymentRequested,
  });

  Future<void> _printBookingReceipt(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> b, {
    bool isReprint = true,
  }) {
    return RentalQueueActions.printBookingReceipt(
      context,
      ref,
      b,
      title: 'STRUK TRANSAKSI POS',
      dialogTitle: isReprint ? 'Cetak Ulang Struk POS' : 'Struk Transaksi POS',
      isReprint: isReprint,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = booking;
    final showOverdueActions = isAwaitingHandover && isOverduePickup;
    final showPayPrimary = !showOverdueActions && remainingDue > 0;

    if (context.isTablet) {
      return SafeArea(
        top: false,
        child: Container(
          key: const Key('pos_detail_tablet_sticky_footer'),
          color: AppColors.canvas,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: ResponsiveContentBox(
            maxWidth: 1024,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        remainingDue > 0
                            ? 'Sisa Tagihan Belum Lunas'
                            : 'Total Tagihan (Lunas)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        CurrencyFormatter.format(
                          remainingDue > 0 ? remainingDue : totalAmount,
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkPrimary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    SizedBox(
                      height: 40,
                      child: OutlinedButton.icon(
                        key: const Key('reprint_receipt_button'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: AppColors.canvas,
                          foregroundColor: AppColors.inkPrimary,
                          side: const BorderSide(color: AppColors.hairlineBorder),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.print_outlined, size: 16),
                        label: const Text(
                          'Cetak Ulang Struk',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        onPressed: () =>
                            _printBookingReceipt(context, ref, b, isReprint: true),
                      ),
                    ),
                    if (showOverdueActions) ...[
                      SizedBox(
                        height: 40,
                        child: OutlinedButton(
                          key: const Key('detail_extend_pickup_button'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: AppColors.canvas,
                            foregroundColor: AppColors.inkPrimary,
                            side: const BorderSide(color: AppColors.hairlineBorder),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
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
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 40,
                        child: OutlinedButton(
                          key: const Key('detail_mark_noshow_button'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: AppColors.canvas,
                            foregroundColor: AppColors.danger,
                            side: const BorderSide(color: Color(0xFFFECACA)),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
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
                                if (context.mounted && Navigator.canPop(context)) {
                                  Navigator.pop(context);
                                }
                              },
                            );
                          },
                          child: const Text(
                            'Tandai No-Show',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 40,
                        child: ElevatedButton(
                          key: const Key('detail_handover_button'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.inkPrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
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
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ] else if (showPayPrimary)
                      SizedBox(
                        height: 40,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.inkPrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(Icons.payments_outlined, size: 16),
                          label: const Text(
                            'Bayar di Kasir',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          onPressed: () {
                            if (onPaymentRequested != null) {
                              Navigator.pop(context);
                              onPaymentRequested!.call(b);
                            } else {
                              RentalQueueActions.openPosPaymentModal(
                                context,
                                ref,
                                b,
                              );
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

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
                              if (context.mounted && Navigator.canPop(context)) {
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
                      if (onPaymentRequested != null) {
                        Navigator.pop(context);
                        onPaymentRequested!.call(b);
                      } else {
                        RentalQueueActions.openPosPaymentModal(context, ref, b);
                      }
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
