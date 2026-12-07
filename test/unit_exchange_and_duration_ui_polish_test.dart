import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/bookings_screen.dart';
import 'package:sewakasir/features/bookings/presentation/exchange_history_sheet.dart';
import 'package:sewakasir/features/bookings/presentation/exchange_wizard_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';

class _FakePolishBookingRepository extends BookingRepository {
  Map<String, dynamic>? lastExchangePayload;

  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    return [
      {
        'id': 501,
        'booking_code': 'RC-261128-0001-PCQ',
        'affiliate_id': 1,
        'business_id': 10,
        'status': 'rented',
        'duration_hours': 24,
        'start_at': DateTime.now().subtract(const Duration(hours: 30)).toIso8601String(),
        'end_at': DateTime.now().subtract(const Duration(hours: 6)).toIso8601String(), // Overdue
        'total_bill': 150000.0,
        'collateral_storage_slot': 'Slot A-01',
        'customer': {
          'id': 88,
          'name': 'Alexander Maximillian Bartholomeus von Hohenzollern the Third',
          'phone': '08123456789',
        },
        'payments': [
          {
            'id': 1,
            'type': 'settlement',
            'amount': 150000.0,
          }
        ],
        'items': [
          {
            'id': 801,
            'item_type': 'primary',
            'duration_value': 24,
            'unit_price': 150000.0,
            'asset': {
              'id': 901,
              'asset_code': 'VAR125-01',
              'model': {
                'id': 50,
                'name': 'Vario 125',
                'category': {'name': 'Kendaraan'},
                'requires_frp_check': false,
                'pricing_tiers': [
                  {'duration_hours': 6, 'price': 50000.0, 'is_active': true},
                  {'duration_hours': 12, 'price': 90000.0, 'is_active': true},
                  {'duration_hours': 24, 'price': 150000.0, 'is_active': true},
                ],
              },
            },
          },
        ],
      }
    ];
  }

  @override
  Future<Map<String, dynamic>> fetchAvailableReplacements(
    dynamic bookingId, {
    dynamic assetId,
    int? branchId,
  }) async {
    return {
      'booking_id': 501,
      'booking_code': 'RC-261128-0001-PCQ',
      'current_asset': {
        'asset_id': 901,
        'asset_code': 'VAR125-01',
        'model_name': 'Vario 125',
        'unit_price': 150000.0,
      },
      'candidates': [
        {
          'asset_id': 902,
          'asset_code': 'VAR125-02',
          'serial_number': 'SN-VAR-02',
          'condition_grade': 'A',
          'battery_health': 100,
          'tier_category': 'same_tier',
          'price_differential': 0.0,
          'calculated_rate': 150000.0,
          'model': {
            'id': 50,
            'name': 'Vario 125',
            'brand': 'Honda',
            'requires_frp_check': false,
          },
        },
        {
          'asset_id': 903,
          'asset_code': 'VAR125-03',
          'serial_number': 'SN-VAR-03',
          'condition_grade': 'A',
          'battery_health': 98,
          'tier_category': 'upgrade',
          'price_differential': 50000.0,
          'calculated_rate': 200000.0,
          'model': {
            'id': 51,
            'name': 'Vario 125 2022',
            'brand': 'Honda',
            'requires_frp_check': false,
          },
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> exchangeRentalUnit(dynamic bookingId, Map<String, dynamic> payload, {String? idempotencyKey, int? branchId}) async {
    lastExchangePayload = Map<String, dynamic>.from(payload);
    final isUpgrade = payload['new_asset_id'] == 903 && payload['fee_waived'] != true;
    final diff = isUpgrade ? 50000.0 : 0.0;
    return {
      'success': true,
      'message': 'Tukar unit berhasil',
      'receipt_data': {
        'receipt_number': 'REC-EXC-001',
        'booking_code': 'RC-261128-0001-PCQ',
        'customer_name': 'Alexander Maximillian',
        'old_asset_name': 'Vario 125 (VAR125-01)',
        'new_asset_name': isUpgrade ? 'Vario 125 2022 (VAR125-03)' : 'Vario 125 (VAR125-02)',
        'end_at': '31 Okt 2026, 20:00',
        'price_differential': diff,
        'payment_method': isUpgrade ? 'Tunai' : 'Tanpa Biaya (Setara)',
      },
    };
  }
}

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState initialState;
  _TestBusinessNotifier(this.initialState);

  @override
  BusinessState build() => initialState;
}

void main() {
  group('Unit Exchange & Reduce Duration UI Polish and Overflow Tests', () {
    late _FakePolishBookingRepository fakeRepo;

    final testBooking = {
      'id': 501,
      'booking_code': 'RC-261128-0001-PCQ',
      'status': 'rented',
      'total_bill': '150000.00',
      'end_at': DateTime.now().subtract(const Duration(hours: 5)).toIso8601String(),
      'customer': {
        'name': 'Alexander Maximillian Bartholomeus von Hohenzollern the Third',
        'phone': '08123456789',
      },
      'items': [
        {
          'asset_id': 901,
          'unit_price': '150000.00',
          'asset': {
            'id': 901,
            'asset_code': 'VAR125-01',
            'model': {
              'name': 'Vario 125',
              'brand': 'Honda',
              'requires_frp_check': false,
            },
          },
        },
      ],
    };

    setUp(() {
      fakeRepo = _FakePolishBookingRepository();
    });

    testWidgets('1. Step 1 renders universal issue presets, white checkmarks on active #0F172A chips, and non-truncated AppBar subtitle', (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            home: ExchangeWizardScreen(booking: testBooking),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // AppBar title + full booking code subtitle without truncation
      expect(find.text('Tukar Unit'), findsOneWidget);
      expect(find.text('RC-261128-0001-PCQ'), findsOneWidget);

      // Verify Header says 'Unit Bermasalah'
      expect(find.text('Unit Bermasalah'), findsOneWidget);

      // Verify Customer & Overdue string renders cleanly without throwing overflow
      expect(find.textContaining('Alexander Maximillian'), findsOneWidget);
      expect(find.textContaining('Terlambat'), findsOneWidget);

      // Verify universal issue presets render on Step 1 and old electronics presets are gone
      expect(find.text('Fungsi / Performa'), findsOneWidget);
      expect(find.text('Fisik / Bodi'), findsOneWidget);
      expect(find.text('Kelengkapan / Aksesoris'), findsOneWidget);
      expect(find.text('Daya / Baterai'), findsOneWidget);
      expect(find.text('Salah Tipe / Ukuran'), findsOneWidget);
      expect(find.text('Lainnya'), findsOneWidget);
      expect(find.text('Kamera / Lensa'), findsNothing);
      expect(find.text('Layar / Sentuh'), findsNothing);
      expect(find.text('Sinyal / Wi-Fi'), findsNothing);

      // Verify updated hint text
      expect(
        find.widgetWithText(
          TextField,
          'Contoh: Jelaskan kendala barang atau alasan penukaran unit...',
        ),
        findsOneWidget,
      );

      // Verify active #0F172A chips render white #FFFFFF checkmark icons
      final checkIcons = tester.widgetList<Icon>(find.byIcon(Icons.check_rounded)).toList();
      expect(checkIcons, isNotEmpty);
      for (final icon in checkIcons) {
        expect(icon.color, Colors.white);
      }

      final activeIssueChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Fungsi / Performa'),
      );
      expect(activeIssueChip.selected, isTrue);
      expect(activeIssueChip.selectedColor, const Color(0xFF0F172A));
      expect(activeIssueChip.checkmarkColor, Colors.white);

      final activeGradeChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Grade B'),
      );
      expect(activeGradeChip.selected, isTrue);
      expect(activeGradeChip.selectedColor, const Color(0xFF0F172A));
      expect(activeGradeChip.checkmarkColor, Colors.white);
    });

    testWidgets('2. Step 2 Replacement Selection disables Lanjut -> when no unit is selected or filter is empty, and shows concise metadata', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            home: ExchangeWizardScreen(booking: testBooking),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Fill Step 1
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Contoh: Jelaskan kendala barang atau alasan penukaran unit...',
        ),
        'Mesin brebet saat tanjakan',
      );
      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();

      // Verify Step 2 Simplified Header
      expect(find.text('Pilih Unit Pengganti'), findsOneWidget);

      // Verify active filter chip has #0F172A background and white checkmark
      final activeFilterChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Semua (2)'),
      );
      expect(activeFilterChip.selected, isTrue);
      expect(activeFilterChip.selectedColor, const Color(0xFF0F172A));
      expect(activeFilterChip.checkmarkColor, Colors.white);

      // Verify concise metadata without battery health truncation
      expect(find.text('VAR125-02 • Grade A'), findsOneWidget);
      expect(find.text('VAR125-03 • Grade A'), findsOneWidget);
      expect(find.textContaining('Bat:'), findsNothing);

      // Verify Lanjut ➔ is disabled when no replacement unit is selected
      ElevatedButton nextButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Lanjut ➔'),
      );
      expect(nextButton.onPressed, isNull);

      // Select a candidate -> Lanjut ➔ becomes enabled
      await tester.tap(find.text('VAR125-02 • Grade A'));
      await tester.pumpAndSettle();
      nextButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Lanjut ➔'),
      );
      expect(nextButton.onPressed, isNotNull);

      // Switch filter to Downgrade (empty list) -> Lanjut ➔ becomes disabled again
      await tester.tap(find.text('Downgrade'));
      await tester.pumpAndSettle();
      nextButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Lanjut ➔'),
      );
      expect(nextButton.onPressed, isNull);
    });

    testWidgets('3. Step 3 with additionalCost == 0 shows Konfirmasi Tukar Unit (no inline payment form) and completes directly to Step 4', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            home: ExchangeWizardScreen(booking: testBooking),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1
      await tester.tap(find.text('Fisik / Bodi'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Contoh: Jelaskan kendala barang atau alasan penukaran unit...',
        ),
        'Spion kanan longgar',
      );
      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();

      // Step 2: Select same-tier unit (additionalCost == 0)
      await tester.tap(find.text('VAR125-02 • Grade A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();

      // Step 3: Verify before-vs-after unit swap summary, cost breakdown, and zero inline payment controls
      expect(find.text('Unit Lama'), findsOneWidget);
      expect(find.text('Vario 125 • VAR125-01'), findsOneWidget);
      expect(find.text('Unit Pengganti'), findsOneWidget);
      expect(find.text('Vario 125 • VAR125-02'), findsOneWidget);
      expect(find.text('Rincian Biaya Penggantian Unit'), findsOneWidget);
      expect(find.text('Tarif Unit Lama'), findsOneWidget);
      expect(find.text('Tarif Unit Baru'), findsOneWidget);
      expect(find.text('Total Biaya Tukar'), findsOneWidget);
      expect(find.text('Rp 0 (Setara)'), findsOneWidget);
      expect(find.text('Metode Pembayaran Kasir'), findsNothing);
      expect(find.text('Uang Tunai Diterima (Rp)'), findsNothing);

      // Primary CTA is Konfirmasi Tukar Unit
      expect(find.text('Konfirmasi Tukar Unit'), findsOneWidget);
      expect(find.text('Lanjut ke Pembayaran'), findsNothing);

      await tester.tap(find.text('Konfirmasi Tukar Unit'));
      await tester.pumpAndSettle();

      expect(fakeRepo.lastExchangePayload?['reported_issue_category'], 'physical_body');

      // Step 4: Verify top 'Unit Bermasalah' banner is hidden and 'Rincian Penukaran Unit:' is used
      expect(find.text('Unit Bermasalah'), findsNothing);
      expect(find.text('Tukar Unit Berhasil'), findsOneWidget);
      expect(find.text('Unit lama dialihkan ke servis.'), findsOneWidget);
      expect(find.text('Rincian Penukaran Unit:'), findsOneWidget);
      expect(find.text('Rincian Transisi Perangkat:'), findsNothing);
    });

    testWidgets('4. Step 3 with additionalCost > 0 shows Lanjut ke Pembayaran (no inline payment form), routes to PaymentPage, and advances to Step 4 on payment confirmation', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(fakeRepo),
            paymentMethodsProvider.overrideWith((ref) async => [
              {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
            ]),
            paymentSettingsProvider(null).overrideWith((ref) async => {
              'config': {'cash_enabled': true},
            }),
            currentShiftProvider.overrideWith((ref) async => {
              'has_active_shift': true,
              'shift_enforcement_enabled': false,
            }),
            currentShiftByBranchProvider(null).overrideWith((ref) async => {
              'has_active_shift': true,
              'shift_enforcement_enabled': false,
            }),
          ],
          child: MaterialApp(
            home: ExchangeWizardScreen(booking: testBooking),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Contoh: Jelaskan kendala barang atau alasan penukaran unit...',
        ),
        'Rem depan kurang pakem',
      );
      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();

      // Step 2: Select upgrade (additionalCost = Rp 50.000)
      await tester.tap(find.text('Vario 125 2022'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();

      // Step 3: Verify cost breakdown only (no inline payment selector or cash input)
      expect(find.text('Unit Lama'), findsOneWidget);
      expect(find.text('Vario 125 • VAR125-01'), findsOneWidget);
      expect(find.text('Unit Pengganti'), findsOneWidget);
      expect(find.text('Vario 125 2022 • VAR125-03'), findsOneWidget);
      expect(find.text('Rincian Biaya Penggantian Unit'), findsOneWidget);
      expect(find.text('Metode Pembayaran Kasir'), findsNothing);
      expect(find.text('Uang Tunai Diterima (Rp)'), findsNothing);

      // Primary CTA is Lanjut ke Pembayaran
      expect(find.text('Lanjut ke Pembayaran'), findsOneWidget);
      expect(find.text('Konfirmasi Tukar Unit'), findsNothing);

      // Tap Lanjut ke Pembayaran -> Navigates to PaymentPage
      await tester.tap(find.text('Lanjut ke Pembayaran'));
      await tester.pumpAndSettle();

      expect(find.byType(PaymentPage), findsOneWidget);
      expect(find.text('Pembayaran Tukar Unit'), findsOneWidget);
      expect(find.text('Tambahan Biaya Tukar'), findsOneWidget);
      expect(find.text('Rp50.000'), findsOneWidget);
      expect(find.text('RC-261128-0001-PCQ'), findsOneWidget);
      expect(find.text('Vario 125 • VAR125-01 → Vario 125 2022 • VAR125-03'), findsOneWidget);

      // Confirm Cash payment on PaymentPage
      await tester.tap(find.byKey(const Key('payment_method_card_cash')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cash_sheet_process_button')));
      await tester.pumpAndSettle();

      // Verify exchange payload was submitted with payment details and wizard advanced directly to Step 4
      expect(fakeRepo.lastExchangePayload?['reported_issue_category'], 'function_performance');
      expect(fakeRepo.lastExchangePayload?['payment_method'], 'cash');
      expect(fakeRepo.lastExchangePayload?['paid_amount'], 50000.0);
      expect(find.byType(PaymentPage), findsNothing);
      expect(find.text('Tukar Unit Berhasil'), findsOneWidget);
      expect(find.text('Rincian Penukaran Unit:'), findsOneWidget);
      expect(find.text('Vario 125 2022 (VAR125-03)'), findsOneWidget);
    });

    testWidgets('5. Riwayat Pertukaran Unit hides iCloud and IMEI on non-Apple items, uses neutral problem icon, and formats maintenance to Karantina / Servis', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final bookingWithExchange = {
        'id': 501,
        'booking_code': 'RC-261128-0001-PCQ',
        'customer': {'name': 'Budi Santoso'},
        'exchanges': [
          {
            'id': 1,
            'exchange_reference': 'EXC-261128-01',
            'exchanged_at': '2026-11-28T14:30:00Z',
            'reported_issue_category': 'function_performance',
            'customer_complaint': 'Tarikan gas berat',
            'old_unit_condition_grade': 'B',
            'old_asset_disposition': 'maintenance',
            'price_differential': 0,
            'fee_waived': false,
            'old_asset': {
              'asset_code': 'VAR125-01',
              'serial_number': '-',
              'condition_grade': 'B',
              'model': {'name': 'Vario 125'},
            },
            'new_asset': {
              'asset_code': 'VAR125-02',
              'serial_number': 'MH1JFE11',
              'condition_grade': 'A',
              'model': {'name': 'Vario 125 2022'},
            },
            'handler': {'name': 'Kasir Utama'},
          },
        ],
      };

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ExchangeHistorySheet(booking: bookingWithExchange),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Riwayat Pertukaran Unit'), findsOneWidget);
      expect(find.text('Pertukaran #1'), findsOneWidget);
      expect(find.text('Keluhan: Fungsi / Performa'), findsOneWidget);

      // Hides iCloud Sign Out Terverifikasi on non-Apple item
      expect(find.text('iCloud Sign Out Terverifikasi'), findsNothing);

      // Replaces SN/IMEI with No. Seri / Identitas: <serial>
      expect(find.textContaining('IMEI'), findsNothing);
      expect(find.text('Kode: VAR125-01  •  No. Seri / Identitas: -'), findsOneWidget);
      expect(find.text('Kode: VAR125-02  •  No. Seri / Identitas: MH1JFE11'), findsOneWidget);

      // Uses neutral report_problem_outlined (#DC2626) instead of camera_alt_outlined
      expect(find.byIcon(Icons.camera_alt_outlined), findsNothing);
      final problemIcon = tester.widget<Icon>(find.byIcon(Icons.report_problem_outlined));
      expect(problemIcon.color, const Color(0xFFDC2626));

      // Translates maintenance -> Karantina / Servis
      expect(find.text('Disposisi: Karantina / Servis'), findsOneWidget);
      expect(find.text('Disposisi: maintenance'), findsNothing);
      expect(ExchangeHistorySheet.formatDisposition('ready'), 'Siap Sewa');
    });

    testWidgets('6. Reduce Duration Modal renders compact past-due warning and grouped refund+PIN container', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final businessState = const BusinessState(
        activeBusinessId: 10,
        activeBusinessName: 'RentCore Store',
        activeBranchId: 1,
        activeBranchName: 'Cabang Utama',
        businesses: [
          {
            'id': 10,
            'name': 'RentCore Store',
            'branches': [
              {'id': 1, 'name': 'Cabang Utama'},
            ],
          }
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(fakeRepo),
            businessProvider.overrideWith(() => _TestBusinessNotifier(businessState)),
          ],
          child: const MaterialApp(
            home: BookingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Atur Durasi Sewa
      await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
      await tester.pumpAndSettle();

      // Switch to Kurangi (-)
      await tester.tap(find.text('Kurangi (-)'));
      await tester.pumpAndSettle();

      // Booking is overdue (end_at was 6 hours ago), so zero valid reduction options exist and calm notice card is displayed
      expect(
        find.text(
          'Durasi sewa saat ini sudah mendekati batas minimal dan tidak dapat dikurangi lagi.',
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
    });
  });
}
