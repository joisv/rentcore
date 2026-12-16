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
        email: 'budi@example.com',
        name: 'Budi',
        avatarUrl: 'https://lh3.googleusercontent.com/avatar',
      );

      expect(capturedRequest?.path, ApiConstants.googleSignIn);
      expect(capturedRequest?.data['id_token'], 'eyJhbGciOiJSUzI1NiJ9.payload.sig');
      expect(capturedRequest?.data['email'], 'budi@example.com');
      expect(data['token'], 'sanctum_google_tok_123');
      expect(await SecureTokenStorage().getToken(), 'sanctum_google_tok_123');
    });
  });
}
