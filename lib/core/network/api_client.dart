import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../constants/api_constants.dart';
import '../services/secure_token_storage.dart';

/// Typed, user-friendly API exception mapped from HTTP status codes and Dio errors.
class ApiException implements Exception {
  static const String unauthorizedMessage =
      'Sesi login Anda telah berakhir. Silakan masuk kembali.';
  static const String forbiddenMessage =
      'Anda tidak memiliki izin untuk melakukan tindakan ini.';
  static const String branchAccessDeniedMessage =
      'Akses cabang ditolak. Anda tidak memiliki izin untuk mengakses cabang ini.';
  static const String notFoundMessage =
      'Data yang diminta tidak ditemukan atau sudah diperbarui.';
  static const String rateLimitedMessage =
      'Terlalu banyak permintaan. Tunggu beberapa detik lalu coba lagi.';
  static const String serverErrorMessage =
      'Server sedang mengalami gangguan sementara. Silakan coba beberapa saat lagi.';
  static const String networkTimeoutMessage =
      'Koneksi internet tidak stabil. Periksa jaringan Anda dan coba lagi.';
  static const String defaultValidationMessage =
      'Data yang dikirim tidak valid. Periksa kembali isian Anda.';
  static const String defaultErrorMessage =
      'Terjadi kesalahan. Silakan coba lagi.';

  final String message;
  final int? statusCode;
  final String? errorCode;
  final DioExceptionType? type;
  final Map<String, dynamic>? validationErrors;
  final Object? originalError;

  const ApiException({
    required this.message,
    this.statusCode,
    this.errorCode,
    this.type,
    this.validationErrors,
    this.originalError,
  });

  static String? _extractErrorCode(Map<String, dynamic>? payloadMap) {
    final raw = payloadMap?['error_code'] ?? payloadMap?['code'];
    final code = raw?.toString().trim();
    return (code != null && code.isNotEmpty) ? code.toUpperCase() : null;
  }

  factory ApiException.fromDioException(DioException error) {
    if (error.error is ApiException) {
      return error.error as ApiException;
    }

    // 1. Socket / Connectivity / Timeout failures
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError ||
        error.error is SocketException) {
      return ApiException(
        message: networkTimeoutMessage,
        statusCode: error.response?.statusCode,
        type: error.type,
        originalError: error,
      );
    }

    final statusCode = error.response?.statusCode;
    final rawData = error.response?.data;
    final Map<String, dynamic>? payloadMap =
        rawData is Map ? Map<String, dynamic>.from(rawData) : null;
    final Map<String, dynamic>? errorsMap = payloadMap?['errors'] is Map
        ? Map<String, dynamic>.from(payloadMap!['errors'] as Map)
        : null;

    // 2. HTTP Status Code Mapping
    switch (statusCode) {
      case 401:
        final isAuthAttempt = ApiClient._isAuthCredentialPath(
          error.requestOptions.path,
        );
        final msg = isAuthAttempt && payloadMap != null
            ? ApiClient.extractMessageFromResponseData(
                payloadMap,
                fallback: unauthorizedMessage,
              )
            : unauthorizedMessage;
        return ApiException(
          message: msg,
          statusCode: 401,
          errorCode: _extractErrorCode(payloadMap),
          type: error.type,
          originalError: error,
        );
      case 403:
        final errorCode = _extractErrorCode(payloadMap);
        final isBranchAccessDenied = errorCode == 'BRANCH_ACCESS_DENIED';
        final fallbackMsg =
            isBranchAccessDenied ? branchAccessDeniedMessage : forbiddenMessage;
        final msg = payloadMap != null
            ? ApiClient.extractMessageFromResponseData(
                payloadMap,
                fallback: fallbackMsg,
              )
            : fallbackMsg;
        return ApiException(
          message: msg,
          statusCode: 403,
          errorCode: errorCode,
          type: error.type,
          validationErrors: errorsMap,
          originalError: error,
        );
      case 404:
        return ApiException(
          message: notFoundMessage,
          statusCode: 404,
          errorCode: _extractErrorCode(payloadMap),
          type: error.type,
          originalError: error,
        );
      case 405:
        return ApiException(
          message:
              'Fitur ini belum tersedia di server. Silakan perbarui server.',
          statusCode: 405,
          type: error.type,
          originalError: error,
        );
      case 422:
        final validationMsg = payloadMap != null
            ? ApiClient.extractMessageFromResponseData(
                payloadMap,
                fallback: defaultValidationMessage,
              )
            : defaultValidationMessage;
        return ApiException(
          message: validationMsg,
          statusCode: 422,
          errorCode: _extractErrorCode(payloadMap),
          type: error.type,
          validationErrors: errorsMap,
          originalError: error,
        );
      case 429:
        final rateLimitMsg = payloadMap != null
            ? ApiClient.extractMessageFromResponseData(
                payloadMap,
                fallback: rateLimitedMessage,
              )
            : rateLimitedMessage;
        return ApiException(
          message: rateLimitMsg,
          statusCode: 429,
          errorCode: _extractErrorCode(payloadMap),
          type: error.type,
          originalError: error,
        );
      case 500:
      case 502:
      case 503:
      case 504:
        final errorCode = _extractErrorCode(payloadMap);
        final msg = errorCode == 'GOOGLE_AUTH_NOT_CONFIGURED' &&
                payloadMap != null
            ? ApiClient.extractMessageFromResponseData(
                payloadMap,
                fallback: serverErrorMessage,
              )
            : serverErrorMessage;
        return ApiException(
          message: msg,
          statusCode: statusCode,
          errorCode: errorCode,
          type: error.type,
          originalError: error,
        );
    }

    // 3. Fallback for other 4xx responses with structured JSON message
    if (payloadMap != null) {
      final extracted = ApiClient.extractMessageFromResponseData(
        payloadMap,
        fallback: defaultErrorMessage,
      );
      return ApiException(
        message: extracted,
        statusCode: statusCode,
        errorCode: _extractErrorCode(payloadMap),
        type: error.type,
        validationErrors: errorsMap,
        originalError: error,
      );
    }

    return ApiException(
      message: defaultErrorMessage,
      statusCode: statusCode,
      type: error.type,
      originalError: error,
    );
  }

  @override
  String toString() => message;
}

/// Safe Dio retry interceptor that retries ONLY idempotent `GET` requests
/// on transient network/server errors (`429`, `502`, `503`, timeouts, socket errors)
/// with exponential backoff (`1s` -> `2s`) and `Retry-After` header support.
///
/// Mutating HTTP methods (`POST`, `PUT`, `PATCH`, `DELETE`) are NEVER retried
/// automatically to prevent duplicate writes or double charges.
class IdempotentGetRetryInterceptor extends Interceptor {
  static const String _retryCountExtraKey = '_idempotent_get_retry_count';
  static const Set<int> retryableStatusCodes = {429, 502, 503};

  final Dio dio;
  final int maxRetries;
  final Duration baseDelay;
  final Duration maxRetryAfterDelay;
  final int maxJitterMs;
  final math.Random _random;
  final Future<void> Function(Duration delay) sleep;

  IdempotentGetRetryInterceptor({
    required this.dio,
    this.maxRetries = 1,
    this.baseDelay = const Duration(seconds: 1),
    this.maxRetryAfterDelay = const Duration(seconds: 60),
    this.maxJitterMs = 500,
    math.Random? random,
    Future<void> Function(Duration delay)? sleep,
  }) : _random = random ?? math.Random(),
       sleep = sleep ?? Future<void>.delayed;

  bool shouldRetry(DioException err) {
    final options = err.requestOptions;

    // Strictly GET only — never retry mutations blindly
    if (options.method.toUpperCase() != 'GET') {
      return false;
    }

    // Respect explicit opt-out (e.g. fast connectivity probes)
    if (options.extra['_no_retry'] == true) {
      return false;
    }

    // Never retry explicitly cancelled requests
    if (err.type == DioExceptionType.cancel ||
        (options.cancelToken?.isCancelled ?? false)) {
      return false;
    }

    final attempt = (options.extra[_retryCountExtraKey] as int?) ?? 0;
    if (attempt >= maxRetries) {
      return false;
    }

    final statusCode = err.response?.statusCode;
    if (statusCode != null && retryableStatusCodes.contains(statusCode)) {
      return true;
    }

    return err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        err.type == DioExceptionType.connectionError ||
        err.error is SocketException;
  }

  Duration computeBackoffDelay(DioException err, int attemptIndex) {
    final retryAfterHeader = err.response?.headers.value('retry-after');
    if (retryAfterHeader != null && retryAfterHeader.trim().isNotEmpty) {
      final parsed = _parseRetryAfter(retryAfterHeader.trim());
      if (parsed != null && parsed > Duration.zero) {
        return parsed > maxRetryAfterDelay ? maxRetryAfterDelay : parsed;
      }
    }

    // Exponential backoff with jitter so slow shared-hosting pools aren't retried in lockstep.
    final multiplier = 1 << attemptIndex;
    final jitterMs = maxJitterMs > 0 ? _random.nextInt(maxJitterMs + 1) : 0;
    return Duration(milliseconds: baseDelay.inMilliseconds * multiplier + jitterMs);
  }

  Duration? _parseRetryAfter(String headerValue) {
    final seconds = int.tryParse(headerValue);
    if (seconds != null) {
      return Duration(seconds: seconds);
    }
    try {
      final retryDate = HttpDate.parse(headerValue);
      final diff = retryDate.difference(DateTime.now().toUtc());
      return diff.isNegative ? Duration.zero : diff;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (!shouldRetry(err)) {
      return handler.next(err);
    }

    final options = err.requestOptions;
    final attempt = (options.extra[_retryCountExtraKey] as int?) ?? 0;
    final delay = computeBackoffDelay(err, attempt);

    await sleep(delay);

    // Abort if request was cancelled or session/tenant switched while sleeping.
    final startEpoch = options.extra['_session_epoch'] as int?;
    if ((options.cancelToken?.isCancelled ?? false) ||
        ApiClient.isLoggingOut ||
        (startEpoch != null && startEpoch != ApiClient.sessionEpoch)) {
      return handler.next(err);
    }

    options.extra[_retryCountExtraKey] = attempt + 1;

    try {
      final response = await dio.fetch<dynamic>(options);
      return handler.resolve(response);
    } on DioException catch (retryErr) {
      return handler.next(retryErr);
    }
  }
}

class ApiClient {
  static final ApiClient _instance = ApiClient._internal();
  factory ApiClient() => _instance;

  late Dio dio;
  String _baseUrl = AppConfig.effectiveDefaultBaseUrl;
  SharedPreferences? _prefs;

  static bool isLoggingOut = false;
  static int _sessionEpoch = 0;

  static int get sessionEpoch => _sessionEpoch;

  /// Invalidates in-flight GET retries and late 401 hooks from a prior session/tenant.
  static void bumpSessionEpoch() {
    _sessionEpoch++;
  }

  Future<SharedPreferences> _getPrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  static bool _isAuthCredentialPath(String path) =>
      path.contains(ApiConstants.login) ||
      path.contains(ApiConstants.googleSignIn);

  void Function(bool isConnected)? onConnectivityChanged;
  void Function()? onUnauthorized;

  ApiClient._internal() {
    dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 10),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );

    // 1. Auth & multi-tenant context headers
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          options.extra['_session_epoch'] ??= _sessionEpoch;
          final token = await SecureTokenStorage().getToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          } else {
            options.headers.remove('Authorization');
          }
          final prefs = await _getPrefs();
          final businessId = prefs.getInt('active_business_id');
          if (businessId != null && businessId > 0) {
            options.headers['X-Business-Id'] = businessId.toString();
          } else {
            options.headers.remove('X-Business-Id');
          }
          if (options.extra['_injected_branch_id'] == true) {
            options.headers.remove('X-Branch-Id');
            options.extra.remove('_injected_branch_id');
          }
          if (options.headers.containsKey('X-Branch-Id')) {
            final branchHeader = options.headers['X-Branch-Id'];
            if (branchHeader == '' || branchHeader == null) {
              options.extra['_omit_branch_header'] = true;
              options.headers.remove('X-Branch-Id');
            }
          } else if (options.extra['_omit_branch_header'] != true) {
            final branchId = prefs.getInt('active_branch_id');
            if (branchId != null && branchId > 0) {
              options.headers['X-Branch-Id'] = branchId.toString();
              options.extra['_injected_branch_id'] = true;
            }
          }
          return handler.next(options);
        },
        onResponse: (response, handler) {
          onConnectivityChanged?.call(true);
          return handler.next(response);
        },
      ),
    );

    // 2. Safe exponential backoff retry for idempotent GET requests only
    dio.interceptors.add(IdempotentGetRetryInterceptor(dio: dio));

    // 3. Centralized user-friendly HTTP error mapper & session lifecycle hooks
    dio.interceptors.add(
      createErrorMappingInterceptor(
        onConnectivityChanged: (connected) =>
            onConnectivityChanged?.call(connected),
        onUnauthorized: () => onUnauthorized?.call(),
      ),
    );
  }

  static const String _errorHooksHandledKey = '_api_error_hooks_handled';

  /// Creates the centralized error mapping interceptor.
  /// Exposed for unit testing with custom [Dio] instances and mock adapters.
  static InterceptorsWrapper createErrorMappingInterceptor({
    void Function(bool isConnected)? onConnectivityChanged,
    void Function()? onUnauthorized,
  }) {
    return InterceptorsWrapper(
      onError: (DioException error, handler) {
        if (error.type == DioExceptionType.cancel) {
          return handler.next(error);
        }

        final alreadyHandledHooks =
            error.requestOptions.extra[_errorHooksHandledKey] == true;
        final isLogoutRequest =
            error.requestOptions.path.contains('/auth/logout');
        final isAuthCredentialRequest =
            _isAuthCredentialPath(error.requestOptions.path);
        final requestEpoch = error.requestOptions.extra['_session_epoch'] as int?;
        final isStaleSession =
            requestEpoch != null && requestEpoch != _sessionEpoch;
        final suppressSessionHooks =
            isLogoutRequest || isLoggingOut || alreadyHandledHooks || isStaleSession;

        if (!alreadyHandledHooks) {
          error.requestOptions.extra[_errorHooksHandledKey] = true;
        }

        if (!suppressSessionHooks &&
            (error.type == DioExceptionType.connectionError ||
                error.type == DioExceptionType.connectionTimeout ||
                error.type == DioExceptionType.receiveTimeout ||
                error.type == DioExceptionType.sendTimeout ||
                error.error is SocketException)) {
          onConnectivityChanged?.call(false);
        }

        if (!suppressSessionHooks &&
            !isAuthCredentialRequest &&
            error.response?.statusCode == 401) {
          onUnauthorized?.call();
        }

        final apiException = ApiException.fromDioException(error);

        final mappedError = DioException(
          requestOptions: error.requestOptions,
          response: error.response,
          type: error.type,
          error: apiException,
          message: apiException.message,
        );
        return handler.next(mappedError);
      },
    );
  }

  /// Build an isolated [Dio] configured with [IdempotentGetRetryInterceptor]
  /// and centralized [ApiException] error mapping for unit testing.
  static Dio createDioForTesting({
    required HttpClientAdapter adapter,
    String baseUrl = ApiConstants.productionBaseUrl,
    int maxRetries = 2,
    Duration baseDelay = const Duration(seconds: 1),
    Future<void> Function(Duration delay)? sleep,
    void Function(bool isConnected)? onConnectivityChanged,
    void Function()? onUnauthorized,
  }) {
    final testDio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );
    testDio.httpClientAdapter = adapter;
    testDio.interceptors.add(
      IdempotentGetRetryInterceptor(
        dio: testDio,
        maxRetries: maxRetries,
        baseDelay: baseDelay,
        maxJitterMs: 0,
        sleep: sleep,
      ),
    );
    testDio.interceptors.add(
      createErrorMappingInterceptor(
        onConnectivityChanged: onConnectivityChanged,
        onUnauthorized: onUnauthorized,
      ),
    );
    return testDio;
  }

  /// Map a [DioException] to a centralized human-readable [ApiException].
  static ApiException mapDioException(DioException error) {
    return ApiException.fromDioException(error);
  }

  /// Extract a clean user-facing message from a Laravel JSON error payload.
  static String extractMessageFromResponseData(
    Map data, {
    String fallback = 'Terjadi kesalahan pada server.',
  }) {
    final errors = data['errors'];
    final rawMessage = data['message']?.toString().trim() ?? '';

    if (errors is Map && errors.isNotEmpty) {
      final firstError = errors.values.first;
      if (firstError is List && firstError.isNotEmpty) {
        final firstMsg = firstError.first.toString().trim();
        if (firstMsg.isNotEmpty) return firstMsg;
      } else if (firstError != null && firstError.toString().trim().isNotEmpty) {
        return firstError.toString().trim();
      }
    }

    final normalized = rawMessage.toLowerCase();
    const genericEnglishMessages = {
      'the given data was invalid.',
      'forbidden',
      'forbidden.',
      'access denied',
      'access denied.',
      'this action is unauthorized.',
      'too many attempts',
      'too many attempts.',
      'too many requests',
      'too many requests.',
    };
    if (rawMessage.isNotEmpty && !genericEnglishMessages.contains(normalized)) {
      return rawMessage;
    }

    return fallback;
  }

  /// Extract a clean error message from any thrown error, unwrapping [ApiException]
  /// and [DioException] payloads into human-readable Indonesian messages.
  static String extractErrorMessage(
    Object error, {
    String fallback = 'Terjadi kesalahan. Silakan coba lagi.',
  }) {
    if (error is ApiException) {
      return error.message;
    }

    if (error is DioException) {
      if (error.error is ApiException) {
        return (error.error as ApiException).message;
      }
      final mapped = ApiException.fromDioException(error);
      if (mapped.message.isNotEmpty &&
          mapped.message != ApiException.defaultErrorMessage) {
        return mapped.message;
      }
      final errText = error.error?.toString().trim();
      if (errText != null &&
          errText.isNotEmpty &&
          !errText.startsWith('DioException')) {
        return errText;
      }
      return fallback;
    }

    final raw =
        error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    return raw.isNotEmpty ? raw : fallback;
  }

  /// Returns the machine-readable error code (`MODEL_HAS_UNITS`, ...) for a
  /// mapped error, or `null` when unavailable.
  static String? extractErrorCode(Object error) {
    if (error is ApiException) return error.errorCode;
    if (error is DioException) {
      if (error.error is ApiException) {
        return (error.error as ApiException).errorCode;
      }
      final rawData = error.response?.data;
      if (rawData is Map) {
        final code =
            (rawData['error_code'] ?? rawData['code'])?.toString().trim();
        if (code != null && code.isNotEmpty) return code.toUpperCase();
      }
    }
    return null;
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    if (AppConfig.isProduction) {
      _baseUrl = AppConfig.productionBaseUrl;
      dio.options.baseUrl = _baseUrl;
      return;
    }

    final savedUrl = _prefs?.getString('api_base_url');
    if (savedUrl != null && savedUrl.isNotEmpty) {
      _baseUrl = savedUrl;
      dio.options.baseUrl = savedUrl;
    } else {
      _baseUrl = ApiConstants.defaultBaseUrl;
      dio.options.baseUrl = _baseUrl;
    }
  }

  Future<void> updateBaseUrl(String newUrl) async {
    if (AppConfig.isProduction) {
      // Production builds lock base URL and ignore local server overrides.
      _baseUrl = AppConfig.productionBaseUrl;
      dio.options.baseUrl = _baseUrl;
      return;
    }

    _baseUrl = newUrl;
    dio.options.baseUrl = newUrl;
    final prefs = await _getPrefs();
    await prefs.setString('api_base_url', newUrl);
  }

  String get currentBaseUrl =>
      AppConfig.isProduction ? AppConfig.productionBaseUrl : _baseUrl;
}
