import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/utils/date_formatter.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/bookings_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/payments/data/payment_repository.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/vouchers/data/voucher_repository.dart';
import 'package:sewakasir/features/vouchers/providers/voucher_provider.dart';

class _FakeAdjustDurationBookingRepository extends BookingRepository {
  List<Map<String, dynamic>> bookings = [];
  int fetchBookingsCount = 0;
  int? lastBookingId;
  int? lastBookingItemId;
  String? lastDirection;
  int? lastHoursDelta;
  double? lastAdditionalFee;
  double? lastExtensionSubtotal;
  String? lastVoucherCode;
  int? lastVoucherId;
  String? lastManagerPin;

  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    fetchBookingsCount++;
    return bookings;
  }

  @override
  Future<Map<String, dynamic>> adjustDuration({
    required int bookingId,
    int? bookingItemId,
    required String direction,
    required int hoursDelta,
    double? additionalFee,
    double? extensionSubtotal,
    String? voucherCode,
    int? voucherId,
    int? paymentMethodId,
    String? paymentMethodCode,
    double? cashReceived,
    String? externalReference,
    String? managerPin,
    String? reason,
    String? notes,
    String? idempotencyKey,
    int? branchId,
  }) async {
    lastBookingId = bookingId;
    lastBookingItemId = bookingItemId;
    lastDirection = direction;
    lastHoursDelta = hoursDelta;
    lastAdditionalFee = additionalFee;
    lastExtensionSubtotal = extensionSubtotal;
    lastVoucherCode = voucherCode;
    lastVoucherId = voucherId;
    lastManagerPin = managerPin;
    return {
      'success': true,
      'message': 'Success',
      'data': {'id': bookingId},
    };
  }
}

class _FakeExtensionVoucherRepository extends VoucherRepository {
  int validateCallCount = 0;
  String? lastCode;
  double? lastSubtotal;

  @override
  Future<Map<String, dynamic>> validateVoucher(
    String code,
    double subtotal, {
    dynamic branchId,
    int? customerId,
  }) async {
    validateCallCount++;
    final clean = code.trim().toUpperCase();
    lastCode = clean;
    lastSubtotal = subtotal;

    if (clean == 'PROMO25') {
      if (subtotal < 100000) {
        throw Exception(
          'Total transaksi sewa belum mencapai batas minimal belanja voucher (Rp 100.000).',
        );
      }
      final discount = subtotal * 0.25;
      return {
        'valid': true,
        'voucher_id': 55,
        'code': 'PROMO25',
        'name': 'Diskon Perpanjangan 25%',
        'discount_percentage': 25.0,
        'min_transaction_amount': 100000.0,
        'calculated_discount': discount,
        'final_payable': subtotal - discount,
      };
    }

    if (clean == 'GRATIS100') {
      return {
        'valid': true,
        'voucher_id': 99,
        'code': 'GRATIS100',
        'name': 'Voucher Gratis Perpanjangan',
        'discount_percentage': 100.0,
        'min_transaction_amount': 0.0,
        'calculated_discount': subtotal,
        'final_payable': 0.0,
      };
    }

    throw Exception('Kode voucher tidak ditemukan.');
  }
}

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState initialState;
  _TestBusinessNotifier(this.initialState);

  @override
  BusinessState build() => initialState;
}

class _FakeExtensionPaymentRepository extends PaymentRepository {
  @override
  Future<PaymentResult> executePayment({
    required PaymentContext context,
    int? paymentMethodId,
    required String paymentMethodCode,
    String? paymentMethodName,
    required double amountToPay,
    double? cashReceived,
    String? notes,
    String? idempotencyKey,
    String? externalReference,
  }) async {
    return PaymentResult(
      status: PaymentStatus.completed,
      transactionCode: 'TX-EXT-701',
      receiptNumber: 'RCP-EXT-701',
      amountPaid: amountToPay,
      cashReceived: cashReceived ?? amountToPay,
      cashChange: 0.0,
      paymentMethodCode: paymentMethodCode,
      paymentMethodName: paymentMethodName ?? 'Tunai',
      responseData: {'booking_id': context.bookingId},
    );
  }
}

void main() {
  group('Atur Durasi Sewa Redesign & UX Hardening Tests', () {
    late _FakeAdjustDurationBookingRepository fakeRepo;
    late _FakeExtensionVoucherRepository fakeVoucherRepo;

    const businessState = BusinessState(
      activeBusinessId: 10,
      activeBusinessName: 'SewaKasir Store',
      activeBranchId: 1,
      activeBranchName: 'Cabang Pusat',
      businesses: [
        {
          'id': 10,
          'name': 'SewaKasir Store',
          'branches': [
            {'id': 1, 'name': 'Cabang Pusat'},
          ],
        },
      ],
    );

    Map<String, dynamic> buildOneDayRental({
      required DateTime startAt,
      required DateTime endAt,
      int durationHours = 24,
      double totalBill = 240000.0,
      double paidAmount = 240000.0,
    }) {
      return {
        'id': 701,
        'booking_code': 'RC-DUR-701',
        'affiliate_id': 1,
        'business_id': 10,
        'status': 'rented',
        'duration_hours': durationHours,
        'start_at': startAt.toIso8601String(),
        'end_at': endAt.toIso8601String(),
        'primary_subtotal': totalBill,
        'total_bill': totalBill,
        'paid_amount': paidAmount,
        'customer': {
          'id': 10,
          'name': 'Rizky Pratama',
          'phone': '081234567890',
        },
        'payments': paidAmount > 0
            ? [
                {
                  'id': 1,
                  'type': 'settlement',
                  'direction': 'inflow',
                  'amount': paidAmount,
                },
              ]
            : [],
        'items': [
          {
            'id': 91,
            'item_type': 'primary',
            'duration_value': durationHours,
            'unit_price': totalBill,
            'asset': {
              'id': 501,
              'asset_code': 'CAM-A73-01',
              'model': {
                'id': 1,
                'name': 'Kamera Sony A7 III',
                'pricing_tiers': [
                  {
                    'id': 96,
                    'duration_unit': 'hour',
                    'duration_value': 1,
                    'duration_hours': 1,
                    'price': (totalBill / 24.0).roundToDouble(),
                    'is_active': true,
                  },
                  {
                    'id': 97,
                    'duration_unit': 'hour',
                    'duration_value': 3,
                    'duration_hours': 3,
                    'price': (totalBill / 8.0).roundToDouble(),
                    'is_active': true,
                  },
                  {
                    'id': 98,
                    'duration_unit': 'hour',
                    'duration_value': 6,
                    'duration_hours': 6,
                    'price': (totalBill / 4.0).roundToDouble(),
                    'is_active': true,
                  },
                  {
                    'id': 99,
                    'duration_unit': 'hour',
                    'duration_value': 12,
                    'duration_hours': 12,
                    'price': (totalBill / 2.0).roundToDouble(),
                    'is_active': true,
                  },
                  {
                    'id': 100,
                    'duration_unit': 'day',
                    'duration_value': 1,
                    'duration_hours': 24,
                    'price': totalBill,
                    'is_active': true,
                  },
                ],
              },
            },
          },
        ],
      };
    }

    setUp(() {
      fakeRepo = _FakeAdjustDurationBookingRepository();
      fakeVoucherRepo = _FakeExtensionVoucherRepository();
    });

    Widget buildSubject() {
      return ProviderScope(
        overrides: [
          bookingRepositoryProvider.overrideWithValue(fakeRepo),
          voucherRepositoryProvider.overrideWithValue(fakeVoucherRepo),
          businessProvider.overrideWith(
            () => _TestBusinessNotifier(businessState),
          ),
        ],
        child: const MaterialApp(home: BookingsScreen()),
      );
    }

    testWidgets(
      '1. Top and bottom SafeArea visibility: Atur Durasi Sewa header and Batal button render inside screen bounds without clipping',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetPadding();
        });

        final now = DateTime.now();
        fakeRepo.bookings = [
          buildOneDayRental(
            startAt: now.subtract(const Duration(hours: 4)),
            endAt: now.add(const Duration(hours: 20)),
          ),
        ];

        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
        await tester.pumpAndSettle();

        final headerFinder = find.text('Atur Durasi Sewa');
        final batalFinder = find.byKey(const Key('duration_cancel_button'));

        expect(headerFinder, findsOneWidget);
        expect(batalFinder, findsOneWidget);

        final headerRect = tester.getRect(headerFinder);
        final batalRect = tester.getRect(batalFinder);

        // Header must be below top status bar inset (28px) and Batal above bottom gesture bar (740 - 24 = 716px)
        expect(headerRect.top, greaterThanOrEqualTo(28.0));
        expect(batalRect.bottom, lessThanOrEqualTo(740.0));
        expect(batalRect.top, greaterThan(headerRect.bottom));

        // Verify Title Case CTA hierarchy in Perpanjang (+) mode
        expect(find.text('Perpanjang (+)'), findsOneWidget);
        expect(find.text('Kurangi (-)'), findsOneWidget);
        expect(find.text('Proses Pembayaran'), findsOneWidget);
        expect(find.text('Catat ke Tagihan (Bayar Nanti)'), findsOneWidget);
        expect(find.text('Batal'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Switching to Kurangi (-) on a 1-day rental auto-selects largest valid hourly reduction (-6 Jam) and clamping multiplier shows clear warning',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        // 1-day (24h) rental with 8 hours remaining:
        // Valid reductions: 1 Jam, 3 Jam, 6 Jam (12 Jam and 24 Jam would push endAt into the past)
        fakeRepo.bookings = [
          buildOneDayRental(
            startAt: now.subtract(const Duration(hours: 16)),
            endAt: now.add(const Duration(hours: 8)),
            totalBill: 240000.0,
            paidAmount: 240000.0,
          ),
        ];

        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
        await tester.pumpAndSettle();

        // In Perpanjang (+), model-configured tiers (1 Jam, 3 Jam, 6 Jam, 12 Jam, 1 Hari (24 Jam)) are available
        expect(find.textContaining('1 Jam •'), findsOneWidget);
        expect(find.textContaining('3 Jam •'), findsOneWidget);
        expect(find.textContaining('6 Jam •'), findsOneWidget);
        expect(find.textContaining('12 Jam •'), findsOneWidget);
        expect(find.textContaining('1 Hari (24 Jam)'), findsOneWidget);

        // Switch to Kurangi (-)
        await tester.tap(find.text('Kurangi (-)'));
        await tester.pumpAndSettle();

        // Automatically selects the largest valid reduction option: 6 Jam (-6 Jam • -Rp 60.000)
        expect(find.text('Potongan Biaya (6 Jam)'), findsOneWidget);
        expect(find.text('- Rp 60.000'), findsOneWidget);
        expect(find.text('Rp 180.000'), findsOneWidget);

        // Refund & PIN Manager card is shown because adjustment is valid and refundDue == Rp 60.000 > 0
        expect(find.byKey(const Key('duration_refund_pin_card')), findsOneWidget);
        expect(
          find.text('Pengembalian Dana (Refund): Rp 60.000'),
          findsOneWidget,
        );
        expect(find.text('PIN Manager *'), findsOneWidget);

        // Tapping (+) on Jumlah Kelipatan when 6 Jam is at maxAllowedMultiplier (1x, since 12h > 8h remaining)
        // keeps multiplier clamped at 1x and displays clear warning copy
        await tester.tap(find.byKey(const Key('duration_multiplier_increment')));
        await tester.pumpAndSettle();

        expect(
          tester.widget<Text>(find.byKey(const Key('duration_multiplier_value'))).data,
          '1x',
        );
        expect(
          find.text(
            'Batas pengembalian baru tidak boleh lebih awal dari waktu sekarang.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '3. Switching to Kurangi (-) when zero valid reductions exist shows calm notice card and hides comparison summary, Refund card, and PIN Manager input',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        // Rental ending in 30 minutes (< 1 hour remaining -> zero valid hourly reductions)
        fakeRepo.bookings = [
          buildOneDayRental(
            startAt: now.subtract(const Duration(hours: 23, minutes: 30)),
            endAt: now.add(const Duration(minutes: 30)),
            totalBill: 240000.0,
            paidAmount: 240000.0,
          ),
        ];

        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Kurangi (-)'));
        await tester.pumpAndSettle();

        // Calm notice card is displayed
        expect(
          find.byKey(const Key('no_valid_reduction_notice_card')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Durasi sewa saat ini sudah mendekati batas minimal dan tidak dapat dikurangi lagi.',
          ),
          findsOneWidget,
        );

        // Financial summary, Refund card, and PIN Manager input are strictly hidden
        expect(
          find.byKey(const Key('duration_comparison_summary_card')),
          findsNothing,
        );
        expect(find.byKey(const Key('duration_refund_pin_card')), findsNothing);
        expect(find.text('PIN Manager *'), findsNothing);

        // Confirm CTA is disabled
        final confirmBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('duration_confirm_reduction_button')),
        );
        expect(confirmBtn.onPressed, isNull);
      },
    );

    testWidgets(
      '4. Before-vs-after schedule and billing comparison rows render accurately in both Perpanjang (+) and Kurangi (-) modes',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        final currentEnd = now.add(const Duration(hours: 20));
        fakeRepo.bookings = [
          buildOneDayRental(
            startAt: now.subtract(const Duration(hours: 4)),
            endAt: currentEnd,
            totalBill: 240000.0,
            paidAmount: 0.0, // Unpaid booking so reduction doesn't need refund PIN
          ),
        ];

        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
        await tester.pumpAndSettle();

        // 1. Perpanjang (+) mode with 1 Hari (24 Jam) selected
        expect(
          find.byKey(const Key('duration_comparison_summary_card')),
          findsOneWidget,
        );
        expect(find.text('Jadwal Kembali Saat Ini'), findsOneWidget);
        expect(find.text('Jadwal Kembali Baru'), findsOneWidget);
        expect(find.text('Tagihan Awal'), findsOneWidget);
        expect(find.text('Biaya Tambahan (24 Jam)'), findsOneWidget);
        expect(find.text('Estimasi Total Tagihan Baru'), findsOneWidget);

        expect(find.text(DateFormatter.formatFull(currentEnd)), findsOneWidget);
        expect(
          find.text(
            DateFormatter.formatFull(currentEnd.add(const Duration(hours: 24))),
          ),
          findsOneWidget,
        );
        expect(find.text('+ Rp 240.000'), findsOneWidget);
        expect(find.text('Rp 480.000'), findsOneWidget);

        // 2. Switch to Kurangi (-) mode -> auto-selects largest valid option (12 Jam)
        await tester.tap(find.text('Kurangi (-)'));
        await tester.pumpAndSettle();

        expect(find.text('Jadwal Kembali Saat Ini'), findsOneWidget);
        expect(find.text('Jadwal Kembali Baru'), findsOneWidget);
        expect(find.text('Tagihan Awal'), findsOneWidget);
        expect(find.text('Potongan Biaya (12 Jam)'), findsOneWidget);
        expect(find.text('Estimasi Total Tagihan Baru'), findsOneWidget);
        expect(
          find.text(
            DateFormatter.formatFull(
              currentEnd.subtract(const Duration(hours: 12)),
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('- Rp 120.000'), findsOneWidget);
        expect(find.text('Rp 120.000'), findsOneWidget);
      },
    );

    testWidgets(
      '5. Applying, auto-revalidating, and removing a discount voucher in Perpanjang (+) mode updates Biaya Perpanjangan Bersih and Estimasi Total Tagihan Baru, and hides in Kurangi (-) mode',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        fakeRepo.bookings = [
          buildOneDayRental(
            startAt: now.subtract(const Duration(hours: 4)),
            endAt: now.add(const Duration(hours: 20)),
            totalBill: 240000.0,
            paidAmount: 240000.0,
          ),
        ];

        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
        await tester.pumpAndSettle();

        // Discount Voucher Bar is visible in Perpanjang (+) mode
        expect(find.byKey(const Key('extension_voucher_bar')), findsOneWidget);
        expect(find.text('Kode voucher (opsional)'), findsOneWidget);
        expect(find.text('Terapkan'), findsOneWidget);

        // Apply PROMO25 on 24h extension (Rp 240.000 -> -25% = -Rp 60.000 -> net Rp 180.000)
        await tester.enterText(
          find.byKey(const Key('extension_voucher_input')),
          'promo25',
        );
        await tester.tap(find.byKey(const Key('extension_voucher_apply_button')));
        await tester.pumpAndSettle();

        expect(fakeVoucherRepo.lastCode, 'PROMO25');
        expect(fakeVoucherRepo.lastSubtotal, 240000.0);

        // Ganti / Hapus button appears and summary shows Diskon Voucher & Biaya Perpanjangan Bersih
        expect(find.text('Ganti / Hapus'), findsOneWidget);
        expect(find.text('Diskon Voucher (PROMO25)'), findsOneWidget);
        expect(find.text('- Rp 60.000'), findsOneWidget);
        expect(find.text('Biaya Perpanjangan Bersih'), findsOneWidget);
        expect(find.text('+ Rp 180.000'), findsOneWidget);
        // Tagihan Awal (240.000) + Biaya Perpanjangan Bersih (180.000) = Rp 420.000
        expect(find.text('Rp 420.000'), findsOneWidget);

        // Increment multiplier to 2x (48h = Rp 480.000) -> auto-revalidates voucher -> -Rp 120.000, net Rp 360.000, total Rp 600.000
        await tester.tap(find.byKey(const Key('duration_multiplier_increment')));
        await tester.pumpAndSettle();

        expect(fakeVoucherRepo.lastSubtotal, 480000.0);
        expect(find.text('- Rp 120.000'), findsOneWidget);
        expect(find.text('+ Rp 360.000'), findsOneWidget);
        expect(find.text('Rp 600.000'), findsOneWidget);

        // Switch to 3 Jam • Rp 30.000 (below min_transaction = Rp 100.000) -> auto-revalidates & clears voucher discount
        await tester.tap(find.textContaining('3 Jam •'));
        await tester.pumpAndSettle();

        expect(fakeVoucherRepo.lastSubtotal, 30000.0);
        expect(find.text('Diskon Voucher (PROMO25)'), findsNothing);
        expect(find.text('Biaya Perpanjangan Bersih'), findsNothing);
        expect(
          find.textContaining('belum mencapai batas minimal belanja voucher'),
          findsOneWidget,
        );

        // Re-select 1 Hari (24 Jam), re-apply PROMO25, then remove with Ganti / Hapus
        await tester.tap(find.textContaining('1 Hari (24 Jam)'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('extension_voucher_apply_button')));
        await tester.pumpAndSettle();
        expect(find.text('Diskon Voucher (PROMO25)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('extension_voucher_remove_button')));
        await tester.pumpAndSettle();
        expect(find.text('Diskon Voucher (PROMO25)'), findsNothing);
        expect(find.text('Biaya Perpanjangan Bersih'), findsNothing);
        expect(find.text('Rp 480.000'), findsOneWidget);

        // Switch to Kurangi (-) -> voucher bar is completely hidden
        await tester.tap(find.text('Kurangi (-)'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('extension_voucher_bar')), findsNothing);
      },
    );

    testWidgets(
      '6. 100% discount voucher (netExtensionAmount == 0) renders Konfirmasi Perpanjangan (Gratis Voucher) CTA and submits voucher metadata',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        fakeRepo.bookings = [
          buildOneDayRental(
            startAt: now.subtract(const Duration(hours: 4)),
            endAt: now.add(const Duration(hours: 20)),
            totalBill: 240000.0,
            paidAmount: 240000.0,
          ),
        ];

        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('extension_voucher_input')),
          'GRATIS100',
        );
        await tester.tap(find.byKey(const Key('extension_voucher_apply_button')));
        await tester.pumpAndSettle();

        expect(find.text('Diskon Voucher (GRATIS100)'), findsOneWidget);
        expect(
          find.text('Konfirmasi Perpanjangan (Gratis Voucher)'),
          findsOneWidget,
        );
        expect(find.text('Proses Pembayaran'), findsNothing);
        expect(find.text('Catat ke Tagihan (Bayar Nanti)'), findsNothing);

        await tester.tap(
          find.byKey(const Key('duration_confirm_free_voucher_button')),
        );
        await tester.pumpAndSettle();

        expect(fakeRepo.lastBookingId, 701);
        expect(fakeRepo.lastDirection, 'increase');
        expect(fakeRepo.lastHoursDelta, 24);
        expect(fakeRepo.lastAdditionalFee, 0.0);
        expect(fakeRepo.lastExtensionSubtotal, 240000.0);
        expect(fakeRepo.lastVoucherCode, 'GRATIS100');
        expect(fakeRepo.lastVoucherId, 99);
      },
    );

    testWidgets(
      '8. Paid extension through PaymentPage refreshes queue cleanly without disposed-ref StateError',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        fakeRepo.bookings = [
          buildOneDayRental(
            startAt: now.subtract(const Duration(hours: 4)),
            endAt: now.add(const Duration(hours: 20)),
            totalBill: 240000.0,
            paidAmount: 240000.0,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bookingRepositoryProvider.overrideWithValue(fakeRepo),
              voucherRepositoryProvider.overrideWithValue(fakeVoucherRepo),
              paymentRepositoryProvider.overrideWithValue(
                _FakeExtensionPaymentRepository(),
              ),
              paymentMethodsForBranchProvider(1).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(1).overrideWith(
                (ref) async => {
                  'config': {
                    'cash_enabled': true,
                    'qris_statis_enabled': false,
                    'ewallet_enabled': false,
                    'bank_transfer_enabled': false,
                  },
                },
              ),
              currentShiftByBranchProvider(1).overrideWith(
                (ref) async => {'has_active_shift': true},
              ),
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(businessState),
              ),
            ],
            child: const MaterialApp(home: BookingsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        final initialLoads = fakeRepo.fetchBookingsCount;

        await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
        await tester.pumpAndSettle();

        final payBtn = find.byKey(const Key('duration_process_payment_button'));
        await tester.ensureVisible(payBtn);
        await tester.tap(payBtn);
        await tester.pumpAndSettle();

        // Sheet is popped & disposed; complete payment on PaymentPage
        await tester.tap(find.byKey(const Key('payment_method_card_cash')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('cash_sheet_process_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('payment_success_done_button')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(fakeRepo.fetchBookingsCount, greaterThan(initialLoads));
      },
    );
  });
}
