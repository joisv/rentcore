import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/theme/app_theme.dart';
import 'package:sewakasir/core/utils/date_formatter.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/financial_hub_screen.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';

class _OverhaulFakeCashierRepo extends CashierRepository {
  final String rawDate;
  final bool hasActiveShift;
  final List<Map<String, dynamic>> shifts;

  _OverhaulFakeCashierRepo({
    this.rawDate = '2026-12-01 - 2026-12-01',
    this.hasActiveShift = false,
    this.shifts = const [],
  });

  @override
  Future<Map<String, dynamic>> fetchClosingSummary({
    int? branchId,
    bool allBranches = false,
    String? date,
    String? startDate,
    String? endDate,
  }) async {
    return {
      'branch_id': branchId ?? 1,
      'is_consolidated': allBranches,
      'date': rawDate,
      'total_revenue': 1750000.0,
      'total_transactions': 4,
      'total_expenses': 50000.0,
      'cash_drawer_expenses': 50000.0,
      'breakdown_by_method': {
        'Tunai': {'total': 750000.0, 'count': 2},
        'GoPay': {'total': 1000000.0, 'count': 2},
      },
      'breakdown_by_type': {
        'rental': {
          'label': 'Sewa Kontrak Pokok',
          'total': 1500000.0,
          'count': 3,
        },
        'extension': {
          'label': 'Perpanjangan Sewa',
          'total': 150000.0,
          'count': 0,
        },
        'penalty': {
          'label': 'Denda Keterlambatan',
          'total': 100000.0,
          'count': 1,
        },
      },
      'cash_reconciliation': {
        'opening_cash_float': hasActiveShift ? 500000.0 : 0.0,
        'expected_cash_in_drawer': hasActiveShift ? 1200000.0 : 700000.0,
        'active_shift': hasActiveShift
            ? {
                'id': 44,
                'shift_number': 'SHF-AWA-261201-0001',
                'status': 'open',
                'cashier_name': 'Nadia Kasir',
                'branch_name': 'AwanRental Pusat',
                'opening_cash_float': 500000.0,
                'expected_cash_now': 1200000.0,
                'opened_at': '2026-12-01T08:00:00Z',
              }
            : null,
      },
      'recent_transactions': [
        {
          'receipt_number': 'RC-261201-0001',
          'customer_name': 'ahmad ya',
          'branch_name': 'AwanRental Pusat',
          'is_central': true,
          'amount': 100000.0,
          'payment_method': 'GoPay',
          'type': 'penalty',
        },
        {
          'receipt_number': 'RC-261201-0002',
          'customer_name': 'Budi Santoso',
          'branch_name': 'AwanRental Pusat',
          'is_central': true,
          'amount': 750000.0,
          'payment_method': 'Tunai',
          'type': 'rental',
          'items_summary': 'iPhone 16 Pro',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async {
    return {
      'data': {
        'has_active_shift': hasActiveShift,
        'shift': hasActiveShift
            ? {
                'id': 44,
                'shift_number': 'SHF-AWA-261201-0001',
                'status': 'open',
                'cashier_name': 'Nadia Kasir',
                'branch_name': 'AwanRental Pusat',
                'opening_cash_float': 500000.0,
                'expected_cash_now': 1200000.0,
                'opened_at': '2026-12-01T08:00:00Z',
              }
            : null,
      },
    };
  }

  @override
  Future<List<Map<String, dynamic>>> fetchShiftHistory({
    int? branchId,
    bool allBranches = false,
    String? startDate,
    String? endDate,
    int page = 1,
    int perPage = 50,
  }) async {
    return shifts;
  }
}

class _TestAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
        isAuthenticated: true,
        user: {'id': '1', 'name': 'Nadia Kasir', 'role': 'owner'},
      );
}

class _TestBusinessNotifier extends BusinessNotifier {
  @override
  BusinessState build() => const BusinessState(
        activeBusinessId: 1,
        activeBusinessName: 'AwanRental',
        activeBranchId: 1,
        activeBranchName: 'AwanRental Pusat',
        businesses: [
          {
            'id': 1,
            'name': 'AwanRental',
            'membership': {'role': 'owner'},
            'branches': [
              {'id': 1, 'name': 'AwanRental Pusat', 'is_central': true},
              {'id': 2, 'name': 'AwanRental Selatan', 'is_central': false},
            ],
          },
        ],
      );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('DateFormatter Indonesian Report Labels', () {
    test('formats single day and range ISO strings into clean Indonesian', () {
      expect(
        DateFormatter.formatReportDateLabel(rawDate: '2026-12-01 - 2026-12-01'),
        '1 Des 2026',
      );
      expect(
        DateFormatter.formatReportDateLabel(rawDate: '2026-12-01 - 2026-12-07'),
        '1 – 7 Des 2026',
      );
      expect(
        DateFormatter.formatReportDateLabel(rawDate: '2026-11-28 - 2026-12-04'),
        '28 Nov – 4 Des 2026',
      );
      expect(
        DateFormatter.formatReportDateLabel(rawDate: '2026-12-01'),
        '1 Des 2026',
      );
    });
  });

  group('Laporan (FinancialHubScreen) Overhaul Verification', () {
    testWidgets(
      'Renders 3 flat top-level tabs (Omset, Kasir, Riwayat Shift) with compact header scope pill and no nested sub-tabs',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _OverhaulFakeCashierRepo(
          rawDate: '2026-12-01 - 2026-12-01',
          hasActiveShift: false,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(repo),
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const FinancialHubScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Single-row AppBar with compact branch pill on right, no standalone Cakupan: banner
        expect(find.text('Laporan'), findsOneWidget);
        expect(find.byKey(const Key('report_branch_scope_pill')), findsOneWidget);
        expect(find.text('AwanRental Pusat'), findsOneWidget);
        expect(find.text('Cakupan:'), findsNothing);

        final pillWidget = tester.widget<Container>(
          find.byKey(const Key('report_branch_scope_pill')),
        );
        final pillDeco = pillWidget.decoration! as BoxDecoration;
        expect(pillDeco.color, const Color(0xFFF8FAFC));
        expect(pillDeco.borderRadius, BorderRadius.circular(20));

        // Exactly 1 top-level TabBar with 3 flat tabs; zero nested sub-tabs
        expect(find.byType(TabBar), findsOneWidget);
        expect(find.text('Omset'), findsOneWidget);
        expect(find.text('Kasir'), findsOneWidget);
        expect(find.text('Riwayat Shift'), findsOneWidget);
        expect(find.text('Pendapatan'), findsNothing);
        expect(find.text('Kasir & Shift'), findsNothing);
        expect(find.text('Shift Aktif'), findsNothing);

        // Default tab is Omset with Hari Ini selected and trailing horizontal padding of 16
        expect(find.text('Hari Ini'), findsOneWidget);
        expect(find.text('Minggu Ini'), findsOneWidget);
        expect(find.text('Bulan Ini'), findsOneWidget);
        expect(find.text('Kustom'), findsOneWidget);

        final filterStrip = tester.widget<SingleChildScrollView>(
          find.byKey(const Key('omset_date_filter_strip')),
        );
        expect(filterStrip.padding, const EdgeInsets.symmetric(horizontal: 16));
        await tester.ensureVisible(find.text('Kustom'));
        await tester.pumpAndSettle();
        final kustomRect = tester.getRect(find.text('Kustom'));
        expect(kustomRect.right, lessThanOrEqualTo(390.0 - 16.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Omset formats Indonesian dates without raw ISO, uses receipt icon on Sewa Kontrak Pokok, avoids Denda duplication, and keeps payment/transaction lists exclusive to Omset',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _OverhaulFakeCashierRepo(
          rawDate: '2026-12-01 - 2026-12-07',
          hasActiveShift: false,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(repo),
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const FinancialHubScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Indonesian range date, never raw ISO
        expect(find.text('Total Omset • 1 – 7 Des 2026'), findsOneWidget);
        expect(find.textContaining('2026-12-01'), findsNothing);

        // Clean Tunai & Non-Tunai labels
        expect(find.text('Tunai'), findsWidgets);
        expect(find.text('Non-Tunai'), findsOneWidget);
        expect(find.text('Tunai (Cash)'), findsNothing);

        // Sumber Pendapatan uses receipt_long_outlined instead of vpn_key_outlined
        expect(find.text('Sumber Pendapatan'), findsOneWidget);
        expect(find.text('Sewa Kontrak Pokok'), findsOneWidget);
        expect(find.byIcon(Icons.receipt_long_outlined), findsOneWidget);
        expect(find.byIcon(Icons.vpn_key_outlined), findsNothing);

        // Rincian Metode Pembayaran & Transaksi Terbaru exist in Omset
        expect(find.text('Rincian Metode Pembayaran'), findsOneWidget);
        expect(find.text('Transaksi Terbaru'), findsOneWidget);

        // Transaksi Terbaru avoids duplicating "Denda" in badge + subtitle
        expect(find.text('Denda'), findsOneWidget);
        expect(find.text('ahmad ya • GoPay'), findsOneWidget);
        expect(find.textContaining('GoPay • Denda'), findsNothing);

        // Switch to Kasir tab -> no duplicated payment/transaction lists and still only 1 TabBar
        await tester.tap(find.text('Kasir'));
        await tester.pumpAndSettle();

        expect(find.byType(TabBar), findsOneWidget);
        expect(find.text('Rincian Metode Pembayaran'), findsNothing);
        expect(find.text('Transaksi Terbaru'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Kasir closed-shift state shows one #0F172A Buka Shift button (height 48, no blue button, no expense button), removes redundant sublabels, and renders Total Non-Tunai untruncated',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _OverhaulFakeCashierRepo(hasActiveShift: false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(repo),
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const FinancialHubScreen(initialTabIndex: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Status is Shift Ditutup
        expect(find.text('Shift Ditutup'), findsOneWidget);

        // Exactly ONE Buka Shift button in Cobalt Blue #2563EB, height 48, borderRadius 12
        final bukaShiftButtons = find.widgetWithText(ElevatedButton, 'Buka Shift');
        expect(bukaShiftButtons, findsOneWidget);
        expect(find.text('Buka Shift Sekarang'), findsNothing);

        final btn = tester.widget<ElevatedButton>(bukaShiftButtons);
        expect(btn.style?.backgroundColor?.resolve({}), const Color(0xFF2563EB));
        expect(tester.getSize(bukaShiftButtons).height, 48.0);
        final shape = btn.style?.shape?.resolve({}) as RoundedRectangleBorder?;
        expect(shape?.borderRadius, BorderRadius.circular(12));

        // No off-palette blue button and no expense button while shift is closed
        expect(find.text('+ Catat Beban Pengeluaran'), findsNothing);
        expect(find.text('+ Catat Kas Keluar'), findsNothing);
        expect(find.text('Tutup Shift'), findsNothing);

        // Clean drawer reconciliation labels (no redundant sublabels, untruncated Total Non-Tunai)
        expect(find.text('Kas Masuk Tunai'), findsOneWidget);
        expect(find.text('Kas Masuk Bersih (Sistem)'), findsNothing);
        expect(find.text('Total Kas Wajib di Laci'), findsOneWidget);
        expect(find.text('Total Fisik Kas Wajib di Laci'), findsNothing);
        expect(find.text('Total Non-Tunai'), findsOneWidget);
        expect(find.textContaining('QRIS / Bank'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Kasir open-shift state shows + Catat Kas Keluar (outline) and Tutup Shift (#0F172A)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _OverhaulFakeCashierRepo(hasActiveShift: true);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(repo),
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const FinancialHubScreen(initialTabIndex: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Shift #SHF-AWA-261201-0001 • Aktif'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, '+ Catat Kas Keluar'),
          findsOneWidget,
        );
        final tutupFinder = find.ancestor(
          of: find.text('Tutup Shift'),
          matching: find.byType(ElevatedButton),
        );
        expect(tutupFinder, findsOneWidget);
        final tutupBtn = tester.widget<ElevatedButton>(tutupFinder);
        expect(
          tutupBtn.style?.backgroundColor?.resolve({}),
          const Color(0xFF2563EB),
        );
        expect(find.text('Total Non-Tunai'), findsOneWidget);
        expect(find.text('Rincian Metode Pembayaran'), findsNothing);
        expect(find.text('Transaksi Terbaru'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Riwayat Shift renders full shift codes without ellipsis, spacious 2x2 metric grid, and clean icon-free buttons',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _OverhaulFakeCashierRepo(
          hasActiveShift: false,
          shifts: [
            {
              'id': 1,
              'shift_number': 'SHF-AWA-261128-0001',
              'cashier_name': 'Nadia Kasir',
              'branch_name': 'AwanRental Pusat',
              'opened_at': '2026-11-28T08:00:00Z',
              'closed_at': '2026-11-28T17:00:00Z',
              'opening_cash_float': 500000.0,
              'total_sales': 1200000.0,
              'actual_cash_counted': 1680000.0,
              'expected_cash_total': 1700000.0,
              'cash_difference': -20000.0,
            },
            {
              'id': 2,
              'shift_number': 'SHF-AWA-261127-0002',
              'cashier_name': 'Raka Staff',
              'branch_name': 'AwanRental Pusat',
              'opened_at': '2026-11-27T08:00:00Z',
              'closed_at': '2026-11-27T17:00:00Z',
              'opening_cash_float': 300000.0,
              'total_sales': 900000.0,
              'actual_cash_counted': 1200000.0,
              'expected_cash_total': 1200000.0,
              'cash_difference': 0.0,
            },
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(repo),
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const FinancialHubScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Direct 1-tap access to Riwayat Shift from top-level tab bar
        await tester.tap(find.text('Riwayat Shift'));
        await tester.pumpAndSettle();

        // Full shift codes without ellipsis truncation alongside status badges
        final fullCodeFinder = find.text('Shift #SHF-AWA-261128-0001');
        expect(fullCodeFinder, findsOneWidget);
        final fullCodeText = tester.widget<Text>(fullCodeFinder);
        expect(fullCodeText.overflow, isNot(TextOverflow.ellipsis));

        expect(find.text('Kurang: Rp 20.000'), findsOneWidget);
        expect(find.text('Shift #SHF-AWA-261127-0002'), findsOneWidget);
        expect(find.text('Sesuai'), findsOneWidget);

        // Verify 2x2 metric grid geometry on the first card:
        // Row 1: Modal Awal & Total Pendapatan share same Y; Row 2: Kas Terhitung & Selisih share same Y below Row 1
        final modalAwalPos = tester.getTopLeft(find.text('Modal Awal').first);
        final penjualanPos = tester.getTopLeft(find.text('Total Pendapatan').first);
        final kasTerhitungPos =
            tester.getTopLeft(find.text('Kas Terhitung').first);
        final selisihPos = tester.getTopLeft(find.text('Selisih').first);

        expect(modalAwalPos.dy, closeTo(penjualanPos.dy, 1.0));
        expect(penjualanPos.dx, greaterThan(modalAwalPos.dx));
        expect(kasTerhitungPos.dy, closeTo(selisihPos.dy, 1.0));
        expect(selisihPos.dx, greaterThan(kasTerhitungPos.dx));
        expect(kasTerhitungPos.dy, greaterThan(modalAwalPos.dy + 20.0));

        // Clean icon-free secondary buttons: Lihat Rekap & Cetak Ulang Struk
        final lihatRekapBtn =
            find.widgetWithText(OutlinedButton, 'Lihat Rekap').first;
        final cetakUlangBtn =
            find.widgetWithText(OutlinedButton, 'Cetak Ulang Struk').first;
        expect(lihatRekapBtn, findsOneWidget);
        expect(cetakUlangBtn, findsOneWidget);
        expect(find.text('Lihat Rekap Lengkap'), findsNothing);
        expect(
          find.descendant(of: lihatRekapBtn, matching: find.byType(Icon)),
          findsNothing,
        );
        expect(
          find.descendant(of: cetakUlangBtn, matching: find.byType(Icon)),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
