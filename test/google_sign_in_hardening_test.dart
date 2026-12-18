import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/constants/api_constants.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/services/secure_token_storage.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/presentation/login_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    SecureTokenStorage().resetCache();
    AuthRepository.resetSharedGoogleSignIn();
  });

  group('Google Sign-In error code parsing & release formatting', () {
    test('extracts ApiException numeric codes and formats actionable release messages', () {
      final err10 = PlatformException(
        code: 'sign_in_failed',
        message: 'com.google.android.gms.common.api.ApiException: 10: ',
      );
      expect(LoginScreen.extractGoogleSignInErrorCode(err10), '10');
      expect(LoginScreen.isGoogleSignInCancelled(err10), isFalse);
      final msg10 = LoginScreen.formatGoogleSignInReleaseError(err10);
      expect(msg10, contains('(Kode: 10)'));
      expect(msg10.toLowerCase(), contains('konfigurasi'));

      final err12500 = PlatformException(
        code: 'sign_in_failed',
        message: 'com.google.android.gms.common.api.ApiException: 12500: ',
      );
      expect(LoginScreen.extractGoogleSignInErrorCode(err12500), '12500');
      expect(
        LoginScreen.formatGoogleSignInReleaseError(err12500),
        contains('(Kode: 12500)'),
      );

      final err7 = PlatformException(
        code: 'network_error',
        message: 'com.google.android.gms.common.api.ApiException: 7: ',
      );
      expect(LoginScreen.extractGoogleSignInErrorCode(err7), '7');
      final msg7 = LoginScreen.formatGoogleSignInReleaseError(err7);
      expect(msg7, contains('(Kode: 7)'));
      expect(msg7.toLowerCase(), contains('internet'));

      final errOther = PlatformException(code: 'custom_google_err');
      expect(
        LoginScreen.formatGoogleSignInReleaseError(errOther),
        contains('(Kode: custom_google_err)'),
      );
    });

    test('detects user-cancelled Google Sign-In errors', () {
      expect(
        LoginScreen.isGoogleSignInCancelled(
          PlatformException(
            code: 'sign_in_failed',
            message: 'ApiException: 12501: ',
          ),
        ),
        isTrue,
      );
      expect(
        LoginScreen.isGoogleSignInCancelled(
          PlatformException(code: 'sign_in_canceled'),
        ),
        isTrue,
      );
    });
  });

  group('ApiException 500 GOOGLE_AUTH_NOT_CONFIGURED handling', () {
    test('surfaces backend message for GOOGLE_AUTH_NOT_CONFIGURED and masks generic 500', () {
      final requestOptions = RequestOptions(path: ApiConstants.googleSignIn);

      final configMissing = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: requestOptions,
          statusCode: 500,
          data: {
            'success': false,
            'code': 'GOOGLE_AUTH_NOT_CONFIGURED',
            'message':
                'Konfigurasi Google Client ID belum diatur di server backend (.env GOOGLE_CLIENT_ID).',
          },
        ),
      );
      final mappedConfig = ApiException.fromDioException(configMissing);
      expect(mappedConfig.errorCode, 'GOOGLE_AUTH_NOT_CONFIGURED');
      expect(mappedConfig.message, contains('GOOGLE_CLIENT_ID'));

      final generic500 = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: requestOptions,
          statusCode: 500,
          data: {'message': 'SQLSTATE[HY000]: internal crash'},
        ),
      );
      final mappedGeneric = ApiException.fromDioException(generic500);
      expect(mappedGeneric.message, ApiException.serverErrorMessage);
    });
  });

  group('AuthRepository.googleSignIn payload & session persistence', () {
    test('posts id_token to /auth/google and persists returned Sanctum token', () async {
      RequestOptions? capturedRequest;
      final dio = Dio(BaseOptions(baseUrl: 'https://sewakasir.online/api/v1'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            capturedRequest = options;
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'token': 'sanctum_google_tok_123',
                    'user': {
                      'id': 'u-1',
                      'name': 'Budi',
                      'email': 'budi@example.com',
                      'role': 'owner',
                    },
                    'businesses': [],
                  },
                },
              ),
            );
          },
        ),
      );

      final repo = AuthRepository(dio: dio);
      final data = await repo.googleSignIn(
        idToken: 'eyJhbGciOiJSUzI1NiJ9.payload.sig',
      );

      expect(capturedRequest?.path, ApiConstants.googleSignIn);
      expect(capturedRequest?.data['id_token'], 'eyJhbGciOiJSUzI1NiJ9.payload.sig');
      expect(capturedRequest?.data.containsKey('email'), isFalse);
      expect(capturedRequest?.data.containsKey('name'), isFalse);
      expect(capturedRequest?.data.containsKey('avatar_url'), isFalse);
      expect(data['token'], 'sanctum_google_tok_123');
      expect(await SecureTokenStorage().getToken(), 'sanctum_google_tok_123');
    });

    test('preserves staff assigned non-first affiliate branch from /auth/google user payload', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://sewakasir.online/api/v1'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'success': true,
                  'data': {
                    'token': 'sanctum_staff_tok_456',
                    'user': {
                      'id': 'u-2',
                      'name': 'Kasir Cabang B',
                      'email': 'kasir.b@example.com',
                      'google_id': 'google_sub_staff_b',
                      'role': 'staff',
                      'affiliate_id': 20,
                      'affiliate': {
                        'id': 20,
                        'code': 'CBG-B',
                        'name': 'Cabang Selatan',
                        'city': 'Surabaya',
                        'is_central': false,
                      },
                    },
                    'businesses': [
                      {
                        'id': 1,
                        'name': 'Rental Nusantara',
                        'role': 'staff',
                        'branches': [
                          {'id': 10, 'code': 'PST', 'name': 'Pusat'},
                          {'id': 20, 'code': 'CBG-B', 'name': 'Cabang Selatan'},
                        ],
                      },
                    ],
                  },
                },
              ),
            );
          },
        ),
      );

      final repo = AuthRepository(dio: dio);
      await repo.googleSignIn(idToken: 'eyJhbGciOiJSUzI1NiJ9.payload.sig');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('active_branch_id'), 20);
      expect(prefs.getString('branch_name'), 'Cabang Selatan');
      expect(prefs.getString('branch_code'), 'CBG-B');
    });
  });

  group('Shared GoogleSignIn helper & logout SDK sign-out', () {
    test('sharedGoogleSignIn reuses cached instance and recreates only when serverClientId changes', () {
      final first = AuthRepository.sharedGoogleSignIn(
        serverClientId: 'client-a.apps.googleusercontent.com',
      );
      final second = AuthRepository.sharedGoogleSignIn(
        serverClientId: 'client-a.apps.googleusercontent.com',
      );
      final implicit = AuthRepository.sharedGoogleSignIn();
      final changed = AuthRepository.sharedGoogleSignIn(
        serverClientId: 'client-b.apps.googleusercontent.com',
      );

      expect(identical(first, second), isTrue);
      expect(identical(first, implicit), isTrue);
      expect(identical(first, changed), isFalse);
    });

    test('logout invokes Google SDK sign-out and clears local session even if SDK sign-out throws', () async {
      await SecureTokenStorage().saveToken('active_sanctum_token');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('active_business_id', 7);
      await prefs.setString('user_email', 'owner@example.com');

      var googleSignOutCalls = 0;
      final repo = AuthRepository(
        googleSignOut: () async {
          googleSignOutCalls++;
          throw PlatformException(code: 'network_error', message: 'offline');
        },
      );

      await repo.logout();

      expect(googleSignOutCalls, 1);
      expect(await SecureTokenStorage().getToken(), isNull);
      expect(prefs.getInt('active_business_id'), isNull);
      expect(prefs.getString('user_email'), isNull);
    });
  });
}
