import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/services/secure_token_storage.dart';
import 'package:sewakasir/core/utils/idempotency_helper.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/check_in_handover_sheet.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/transfers/data/transfer_repository.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _RecordingAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

Dio _dioFor(List<RequestOptions> captured, Map<String, dynamic> payload) {
  final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'));
  dio.httpClientAdapter = _RecordingAdapter((options) async {
    captured.add(options);
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  });
  return dio;
}

class _FailThenSucceedBookingRepository extends BookingRepository {
  final List<String?> keys = [];
  final List<int?> branches = [];

  @override
  Future<Map<String, dynamic>> checkInBooking(
    dynamic bookingId, {
    int? assetUnitId,
    String? collateralType,
    String? collateralTypeId,
    String? collateralTypeName,
    String? collateralStorageSlot,
    double? collateralDepositAmount,
    bool startNow = false,
    bool keepOriginalEndAt = false,
    String? idempotencyKey,
    int? branchId,
  }) async {
    keys.add(idempotencyKey);
    branches.add(branchId);
    if (keys.length == 1) {
      throw Exception('Simulated timeout');
    }
    return {'id': bookingId};
  }
}

class _StaticBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _StaticBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;

  @override
  Future<void> refresh() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    SecureTokenStorage().resetCache();
  });

  group('Sticky idempotency keys', () {
    test('checkInBooking and extendGracePeriod forward the provided key', () async {
      final captured = <RequestOptions>[];
      final repo = BookingRepository(dio: _dioFor(captured, {'data': {}}));

      await repo.checkInBooking(
        7,
        idempotencyKey: 'checkin-key',
        branchId: 3,
      );
      expect(captured.last.headers['X-Idempotency-Key'], 'checkin-key');
      expect(captured.last.headers['X-Branch-Id'], '3');
      expect((captured.last.data as Map)['idempotency_key'], 'checkin-key');

      await repo.extendGracePeriod(
        7,
        additionalMinutes: 30,
        idempotencyKey: 'grace-key',
      );
      expect(captured.last.headers['X-Idempotency-Key'], 'grace-key');
      expect((captured.last.data as Map)['idempotency_key'], 'grace-key');
      expect((captured.last.data as Map)['additional_minutes'], 30);
    });

    testWidgets('handover retry reuses the same key and branch header', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _FailThenSucceedBookingRepository();
      final booking = <String, dynamic>{
        'id': 7,
        'booking_code': 'BK-7',
        'status': 'booked',
        'asset_unit_id': 1,
        'asset_model': {'name': 'iPhone 15'},
        'customer': {'name': 'Rina'},
        'total_bill': 100000.0,
        'payment_status': 'paid',
        'remaining_balance': 0,
        'duration_hours': 24,
        'affiliate_id': 77,
        'asset_unit': {'asset_code': 'IP-1'},
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: 77,
                  businesses: [
                    {
                      'id': 1,
                      'name': 'Toko',
                      'role': 'owner',
                      'branches': [
                        {'id': 77, 'name': 'Cabang B'},
                      ],
                    },
                  ],
                ),
              ),
            ),
            bookingRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: CheckInHandoverSheet(
                booking: booking,
                onCompleted: () {},
                onProceedToHandoverPayment: ({
                  required double remainingAmount,
                  int? assetUnitId,
                  String? collateralTypeId,
                  String? collateralTypeName,
                  String? collateralType,
                  required String collateralStorageSlot,
                  double? collateralDepositAmount,
                  bool startNow = false,
                  bool keepOriginalEndAt = false,
                  double? adjustedContractTotal,
                }) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('confirm_checkin_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_checkin_button')));
      await tester.pumpAndSettle();

      expect(repo.keys.length, 2);
      expect(repo.keys.first, isNotEmpty);
      expect(repo.keys.first, repo.keys.last);
      expect(repo.branches, [77, 77]);
    });

    test('resolveForSignature keeps the key until the payload changes', () {
      final first = IdempotencyHelper.resolveForSignature(
        signature: 'unit-1|24h|100000',
      );
      final same = IdempotencyHelper.resolveForSignature(
        currentKey: first.key,
        currentSignature: first.signature,
        signature: 'unit-1|24h|100000',
      );
      final changed = IdempotencyHelper.resolveForSignature(
        currentKey: first.key,
        currentSignature: first.signature,
        signature: 'unit-1|48h|180000',
      );

      expect(same.key, first.key);
      expect(changed.key, isNot(first.key));
      expect(changed.signature, 'unit-1|48h|180000');
    });
  });

  group('Consolidated branch headers', () {
    test('booking mutations send X-Branch-Id', () async {
      final captured = <RequestOptions>[];
      final repo = BookingRepository(dio: _dioFor(captured, {'data': {}}));

      await repo.processReturn(
        7,
        {'condition_grade': 'A'},
        idempotencyKey: 'return-key',
        branchId: 11,
      );
      expect(captured.last.headers['X-Branch-Id'], '11');

      await repo.adjustDuration(
        bookingId: 7,
        direction: 'increase',
        hoursDelta: 2,
        idempotencyKey: 'adjust-key',
        branchId: 12,
      );
      expect(captured.last.headers['X-Branch-Id'], '12');

      await repo.exchangeRentalUnit(
        7,
        {'new_asset_id': 2},
        idempotencyKey: 'exchange-key',
        branchId: 13,
      );
      expect(captured.last.headers['X-Branch-Id'], '13');
    });

    test('transfer and asset mutations send X-Branch-Id', () async {
      final originalAdapter = ApiClient().dio.httpClientAdapter;
      final captured = <RequestOptions>[];
      ApiClient().dio.httpClientAdapter = _RecordingAdapter((options) async {
        captured.add(options);
        return ResponseBody.fromString(
          jsonEncode({'data': {'id': 1}}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      addTearDown(() => ApiClient().dio.httpClientAdapter = originalAdapter);

      final transfers = TransferRepository();
      await transfers.approveTransfer(1, idempotencyKey: 'a', branchId: 11);
      expect(captured.last.headers['X-Branch-Id'], '11');
      await transfers.rejectTransfer(1, 'rusak', idempotencyKey: 'b', branchId: 11);
      expect(captured.last.headers['X-Branch-Id'], '11');
      await transfers.receiveTransfer(1, idempotencyKey: 'c', branchId: 12);
      expect(captured.last.headers['X-Branch-Id'], '12');
      await transfers.cancelTransfer(1, idempotencyKey: 'd', branchId: 11);
      expect(captured.last.headers['X-Branch-Id'], '11');

      final assets = AssetRepository(dio: _dioFor(captured, {'data': {'id': 1}}));
      await assets.updateAsset(1, {'notes': 'x'}, branchId: 13);
      expect(captured.last.headers['X-Branch-Id'], '13');
      await assets.deleteAsset(1, branchId: 13);
      expect(captured.last.headers['X-Branch-Id'], '13');
      await assets.approveAsset(1, branchId: 13);
      expect(captured.last.headers['X-Branch-Id'], '13');
      await assets.rejectAsset(1, reason: 'x', branchId: 13);
      expect(captured.last.headers['X-Branch-Id'], '13');

      await assets.deleteProduct(1, branchId: 13);
      expect(captured.last.method, 'DELETE');
      expect(captured.last.path, '/products/1');
      expect(captured.last.headers['X-Branch-Id'], '13');
    });
  });

  group('Auth branch preservation', () {
    test('login keeps the staff affiliate branch instead of branches.first', () async {
      final captured = <RequestOptions>[];
      final dio = _dioFor(captured, {
        'data': {
          'token': 'token-123',
          'user': {
            'id': 5,
            'name': 'Kasir',
            'role': 'staff',
            'affiliate': {'id': 2, 'name': 'Cabang B'},
          },
          'businesses': [
            {
              'id': 1,
              'name': 'Toko',
              'role': 'staff',
              'branches': [
                {'id': 1, 'name': 'Cabang A'},
                {'id': 2, 'name': 'Cabang B'},
              ],
            },
          ],
        },
      });

      await AuthRepository(dio: dio).login('kasir@example.com', 'secret');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('active_branch_id'), 2);
      expect(prefs.getString('branch_name'), 'Cabang B');
    });
  });

  group('Inventory import limits', () {
    test('rejects files with more than 2.000 raw rows', () {
      final rows = [
        'Nama Model,Harga Sewa,Jumlah',
        for (var i = 0; i < 2001; i++) 'Model $i,100000,1',
      ];
      expect(
        () => InventoryFileParser.parseCsv(rows.join('\n')),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects files expanding past 2.000 units', () {
      final rows = [
        'Nama Model,Harga Sewa,Jumlah',
        for (var i = 0; i < 11; i++) 'Model $i,100000,200',
      ];
      expect(
        () => InventoryFileParser.parseCsv(rows.join('\n')),
        throwsA(isA<FormatException>()),
      );
    });

    test('accepts a small file', () {
      final items = InventoryFileParser.parseCsv(
        'Nama Model,Harga Sewa,Jumlah\nKamera A,100000,2',
      );
      expect(items.length, 2);
    });
  });
}
