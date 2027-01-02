import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/providers/app_config_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/shared/widgets/app_gate_overlay.dart';

class _FakeBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _FakeBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;

  void emitState(BusinessState next) {
    state = next;
  }
}

class _CountingAssetRepository extends AssetRepository {
  int categoryCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async {
    categoryCalls++;
    return const [
      {'id': 1, 'name': 'Kamera'},
    ];
  }
}

class _CountingCashierRepository extends CashierRepository {
  int closingSummaryCalls = 0;
  int currentShiftCalls = 0;

  @override
  Future<Map<String, dynamic>> fetchClosingSummary({
    int? branchId,
    bool allBranches = false,
    String? date,
    String? startDate,
    String? endDate,
  }) async {
    closingSummaryCalls++;
    return const {'total_revenue': 0};
  }

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async {
    currentShiftCalls++;
    return const {'has_active_shift': false};
  }
}

class _CountingAppConfigNotifier extends AppConfigNotifier {
  int checkGateCalls = 0;

  @override
  AppConfigState build() => const AppConfigState();

  @override
  Future<void> checkGate() async {
    checkGateCalls++;
  }
}

void main() {
  group('Shared hosting client load hardening', () {
    test(
      'IdempotentGetRetryInterceptor defaults to 1 retry, honors Retry-After up to 60s, and adds jitter',
      () {
        final interceptor = IdempotentGetRetryInterceptor(
          dio: Dio(),
          random: math.Random(42),
        );

        expect(interceptor.maxRetries, 1);
        expect(interceptor.maxRetryAfterDelay, const Duration(seconds: 60));
        expect(ApiClient().dio.options.sendTimeout, const Duration(seconds: 15));

        final err429 = DioException(
          requestOptions: RequestOptions(path: '/bookings', method: 'GET'),
          response: Response(
            requestOptions: RequestOptions(path: '/bookings', method: 'GET'),
            statusCode: 429,
            headers: Headers.fromMap({
              'retry-after': ['45'],
            }),
          ),
          type: DioExceptionType.badResponse,
        );
        expect(
          interceptor.computeBackoffDelay(err429, 0),
          const Duration(seconds: 45),
        );

        final err503 = DioException(
          requestOptions: RequestOptions(path: '/bookings', method: 'GET'),
          response: Response(
            requestOptions: RequestOptions(path: '/bookings', method: 'GET'),
            statusCode: 503,
          ),
          type: DioExceptionType.badResponse,
        );
        final delay = interceptor.computeBackoffDelay(err503, 0);
        expect(delay.inMilliseconds, greaterThanOrEqualTo(1000));
        expect(delay.inMilliseconds, lessThanOrEqualTo(1500));
      },
    );

    test(
      'categoriesProvider, closingSummaryProvider, and currentShiftProvider do not refetch when businessProvider only toggles isLoading',
      () async {
        final fakeBiz = _FakeBusinessNotifier(
          const BusinessState(
            businesses: [
              {
                'id': 1,
                'name': 'Toko A',
                'role': 'owner',
                'branches': [
                  {'id': 10, 'name': 'Pusat'},
                ],
              },
            ],
            activeBusinessId: 1,
            activeBranchId: 10,
          ),
        );
        final assetRepo = _CountingAssetRepository();
        final cashierRepo = _CountingCashierRepository();

        final container = ProviderContainer(
          overrides: [
            businessProvider.overrideWith(() => fakeBiz),
            assetRepositoryProvider.overrideWithValue(assetRepo),
            cashierRepositoryProvider.overrideWithValue(cashierRepo),
          ],
        );
        addTearDown(container.dispose);

        final sub1 = container.listen(categoriesProvider, (_, _) {});
        final sub2 = container.listen(closingSummaryProvider, (_, _) {});
        final sub3 = container.listen(currentShiftProvider, (_, _) {});
        addTearDown(() {
          sub1.close();
          sub2.close();
          sub3.close();
        });

        await container.read(categoriesProvider.future);
        await container.read(closingSummaryProvider.future);
        await container.read(currentShiftProvider.future);

        expect(assetRepo.categoryCalls, 1);
        expect(cashierRepo.closingSummaryCalls, 1);
        expect(cashierRepo.currentShiftCalls, 1);

        // Simulate pull-to-refresh emitting isLoading: true then false with same business/branch.
        fakeBiz.emitState(
          container.read(businessProvider).copyWith(isLoading: true),
        );
        await Future<void>.delayed(Duration.zero);
        fakeBiz.emitState(
          container.read(businessProvider).copyWith(isLoading: false),
        );
        await Future<void>.delayed(Duration.zero);

        expect(assetRepo.categoryCalls, 1);
        expect(cashierRepo.closingSummaryCalls, 1);
        expect(cashierRepo.currentShiftCalls, 1);
      },
    );

    testWidgets(
      'AppConfigGateObserver suppresses repeated checkGate calls on rapid app resume',
      (tester) async {
        final notifier = _CountingAppConfigNotifier();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [appConfigProvider.overrideWith(() => notifier)],
            child: const MaterialApp(
              home: AppConfigGateObserver(child: SizedBox.shrink()),
            ),
          ),
        );
        await tester.pump();
        expect(notifier.checkGateCalls, 1);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();

        expect(notifier.checkGateCalls, 1);
      },
    );
  });
}
