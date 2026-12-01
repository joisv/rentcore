import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/services/qris_service.dart';
import 'package:sewakasir/core/services/secure_token_storage.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/customers/data/customer_repository.dart';
import 'package:sewakasir/features/customers/providers/customer_provider.dart';
import 'package:sewakasir/shared/widgets/authenticated_network_image.dart';

class _FlakyPage2CustomerRepository extends CustomerRepository {
  final List<int> requestedPages = [];
  bool failNextPage2 = true;

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchCustomersPaginated({
    String? search,
    bool? isBlacklisted,
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    requestedPages.add(page);
    if (page == 1) {
      return const PaginatedResult(
        items: [
          {'id': 1, 'name': 'Pelanggan 1'},
          {'id': 2, 'name': 'Pelanggan 2'},
        ],
        currentPage: 1,
        lastPage: 2,
        total: 4,
        perPage: 20,
        hasMore: true,
      );
    }
    if (page == 2 && failNextPage2) {
      failNextPage2 = false;
      throw Exception('Network timeout on page 2');
    }
    return PaginatedResult(
      items: const [
        {'id': 3, 'name': 'Pelanggan 3'},
        {'id': 4, 'name': 'Pelanggan 4'},
      ],
      currentPage: page,
      lastPage: 2,
      total: 4,
      perPage: 20,
      hasMore: false,
    );
  }
}

class _AlwaysFailAdapter implements HttpClientAdapter {
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      error: 'Simulated offline error',
    );
  }

  @override
  void close({bool force = false}) {}
}

class _CapturingAdapter implements HttpClientAdapter {
  RequestOptions? lastOptions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastOptions = options;
    return ResponseBody.fromString(
      jsonEncode({'data': {'id': 99, 'status': 'exchanged'}}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    SecureTokenStorage().resetCache();
  });

  group('Batch 2 #13: Per-user walkthrough isolation', () {
    test('completing walkthrough for user A does not mark user B completed', () async {
      final repo = AuthRepository();

      await repo.completeWalkthrough(userId: 'user-a');

      expect(await repo.isWalkthroughCompleted(userId: 'user-a'), isTrue);
      expect(await repo.isWalkthroughCompleted(userId: 'user-b'), isFalse);

      // Must not write the global unscoped key when userId is provided.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('has_completed_walkthrough_v1'), isNull);
    });

    test('legacy unscoped fallback still works when userId is null or empty', () async {
      final repo = AuthRepository();

      expect(await repo.isWalkthroughCompleted(), isFalse);
      await repo.completeWalkthrough();
      expect(await repo.isWalkthroughCompleted(), isTrue);
      expect(await repo.isWalkthroughCompleted(userId: ''), isTrue);
      // Even with legacy unscoped key set, a distinct logged-in user stays isolated.
      expect(await repo.isWalkthroughCompleted(userId: 'user-c'), isFalse);
    });
  });

  group('Batch 2 #14: Customer pagination retry without skipping pages', () {
    test('failed loadNextPage keeps currentPage so retry fetches the same page', () async {
      final repo = _FlakyPage2CustomerRepository();
      final container = ProviderContainer(
        overrides: [
          customerRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(customerProvider.notifier);

      // Load page 1 explicitly (activeBusinessId is null in this isolated container)
      await notifier.loadCustomers(refresh: true);
      expect(container.read(customerProvider).currentPage, 1);
      expect(container.read(customerProvider).customers.length, 2);
      expect(container.read(customerProvider).hasMore, isTrue);

      // Page 2 fails once -> currentPage must stay 1
      await notifier.loadNextPage();
      expect(container.read(customerProvider).currentPage, 1);
      expect(container.read(customerProvider).error, isNotNull);
      expect(container.read(customerProvider).customers.length, 2);

      // Retry loadNextPage -> must request page 2 again, not skip to page 3
      await notifier.loadNextPage();
      expect(repo.requestedPages, [1, 2, 2]);
      expect(container.read(customerProvider).currentPage, 2);
      expect(container.read(customerProvider).customers.length, 4);
      expect(container.read(customerProvider).hasMore, isFalse);
    });
  });

  group('Batch 2 #16: QRIS bounds safety and strict CRC rejection', () {
    test('malformed Tag 54 ("5499") does not throw RangeError', () {
      const malformed = '00020101021153033605802ID5499';

      final dynamicQris = QrisService.generateDynamicQris(malformed, 25000);

      expect(dynamicQris, contains('010212'));
      expect(dynamicQris, contains('540525000'));
      expect(QrisService.hasValidCrc(dynamicQris), isTrue);
    });

    test('corrupted source CRC is rejected instead of re-stamped', () {
      const prefix =
          '00020101021126580014ID.LINKAJA.WWW0118936009180000000001020712345675204581253033605802ID5911RENTCORE POS6007JAKARTA6105123406304';
      final validCrc = QrisService.calculateCrc16(prefix);
      final badCrc = validCrc == 'DEAD' ? 'BEEF' : 'DEAD';
      final corruptedHex = '$prefix$badCrc';
      const corruptedNonHex = '${prefix}ZZZZ';

      expect(QrisService.isValidQrisPayload(corruptedHex), isFalse);
      expect(QrisService.isValidQrisPayload(corruptedNonHex), isFalse);
      expect(
        () => QrisService.generateDynamicQris(corruptedHex, 50000),
        throwsFormatException,
      );
      expect(
        () => QrisService.generateDynamicQris(corruptedNonHex, 50000),
        throwsFormatException,
      );
    });
  });

  group('Batch 2 #20: In-memory token caching and invalidation', () {
    test('caches token in memory, updates on save, and clears on logout/clearToken', () async {
      FlutterSecureStorage.setMockInitialValues({'auth_token': 'tok-initial'});
      final storage = SecureTokenStorage();
      storage.resetCache();

      // First read hydrates memory cache from secure storage
      expect(await storage.getToken(), 'tok-initial');

      // Mutating underlying mock storage should not affect cached read
      FlutterSecureStorage.setMockInitialValues({'auth_token': 'tok-external'});
      expect(await storage.getToken(), 'tok-initial');

      // saveToken updates both backing storage and memory cache
      await storage.saveToken('tok-updated');
      expect(await storage.getToken(), 'tok-updated');

      // clearToken invalidates memory cache and deletes backing storage
      await storage.clearToken();
      expect(await storage.getToken(), isNull);

      // Even after cache reset, backing storage remains cleared
      storage.resetCache();
      expect(await storage.getToken(), isNull);
    });
  });

  group('Batch 2 #12 & Minor Hardening', () {
    test('AuthenticatedNetworkImage only attaches auth headers for matching API host', () {
      const apiBase = 'https://api.rentcore.id/api/v1';

      expect(
        AuthenticatedNetworkImage.shouldAttachAuthHeaders(
          'https://api.rentcore.id/api/v1/payment-settings/qris-image',
          apiBaseUrl: apiBase,
        ),
        isTrue,
      );
      expect(
        AuthenticatedNetworkImage.shouldAttachAuthHeaders(
          'https://evil.example.com/api/v1/payment-settings/qris-image',
          apiBaseUrl: apiBase,
        ),
        isFalse,
      );
      expect(
        AuthenticatedNetworkImage.shouldAttachAuthHeaders(
          'http://api.rentcore.id/api/v1/payment-settings/qris-image',
          apiBaseUrl: apiBase,
        ),
        isFalse,
      );
      expect(
        AuthenticatedNetworkImage.shouldAttachAuthHeaders(
          'https://api.rentcore.id/storage/models/camera.png',
          apiBaseUrl: apiBase,
        ),
        isFalse,
      );
    });

    test('exhausted GET retries invoke onConnectivityChanged(false) only once', () async {
      final adapter = _AlwaysFailAdapter();
      int disconnectCount = 0;

      final dio = ApiClient.createDioForTesting(
        adapter: adapter,
        maxRetries: 2,
        sleep: (_) async {},
        onConnectivityChanged: (isConnected) {
          if (!isConnected) disconnectCount++;
        },
      );

      await expectLater(
        () => dio.get('/bookings'),
        throwsA(isA<DioException>()),
      );

      expect(adapter.requestCount, 3);
      expect(disconnectCount, 1);
    });

    test('BookingRepository.exchangeRentalUnit attaches X-Idempotency-Key header', () async {
      final apiClient = ApiClient();
      final originalAdapter = apiClient.dio.httpClientAdapter;
      final capturingAdapter = _CapturingAdapter();
      apiClient.dio.httpClientAdapter = capturingAdapter;
      addTearDown(() => apiClient.dio.httpClientAdapter = originalAdapter);

      final repo = BookingRepository();
      await repo.exchangeRentalUnit(
        42,
        {'old_asset_id': 1, 'new_asset_id': 2},
        idempotencyKey: 'exch-key-123',
      );

      expect(capturingAdapter.lastOptions, isNotNull);
      expect(
        capturingAdapter.lastOptions!.headers['X-Idempotency-Key'],
        'exch-key-123',
      );
      expect(
        (capturingAdapter.lastOptions!.data as Map)['idempotency_key'],
        'exch-key-123',
      );
    });
  });
}
