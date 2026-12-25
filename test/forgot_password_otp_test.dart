import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/config/app_config.dart';
import 'package:sewakasir/core/constants/api_constants.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/presentation/forgot_password_screen.dart';
import 'package:sewakasir/features/auth/presentation/login_screen.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';

class _MockAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _MockAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> body, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

class _FakeForgotAuthRepository extends AuthRepository {
  int requestCalls = 0;
  int verifyCalls = 0;
  int resetCalls = 0;

  String? lastRequestedEmail;
  String? lastVerifiedEmail;
  String? lastVerifiedOtp;
  Map<String, String>? lastResetPayload;

  Future<String> Function(String email)? onRequestOtp;
  Future<String> Function(String email, String otp)? onVerifyOtp;
  Future<String> Function({
    required String email,
    required String resetToken,
    required String password,
    required String passwordConfirmation,
  })? onResetPassword;

  @override
  Future<Map<String, dynamic>?> checkSession() async => null;

  @override
  Future<String> requestPasswordResetOtp(String email) async {
    requestCalls++;
    lastRequestedEmail = email;
    if (onRequestOtp != null) return onRequestOtp!(email);
    return 'Jika email terdaftar di SewaKasir, kami telah mengirimkan kode verifikasi ke inbox Anda.';
  }

  @override
  Future<String> verifyPasswordResetOtp(String email, String otp) async {
    verifyCalls++;
    lastVerifiedEmail = email;
    lastVerifiedOtp = otp;
    if (onVerifyOtp != null) return onVerifyOtp!(email, otp);
    return 'reset_token_64_chars_value';
  }

  @override
  Future<String> resetPassword({
    required String email,
    required String resetToken,
    required String password,
    required String passwordConfirmation,
  }) async {
    resetCalls++;
    lastResetPayload = {
      'email': email,
      'reset_token': resetToken,
      'password': password,
      'password_confirmation': passwordConfirmation,
    };
    if (onResetPassword != null) {
      return onResetPassword!(
        email: email,
        resetToken: resetToken,
        password: password,
        passwordConfirmation: passwordConfirmation,
      );
    }
    return 'Kata sandi berhasil diperbarui. Silakan masuk dengan sandi baru.';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    AppConfig.debugEnvironmentOverride = AppEnvironment.production;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient().init();
  });

  tearDown(() {
    AppConfig.debugEnvironmentOverride = null;
  });

  group('AuthRepository forgot password endpoints', () {
    test('sends expected payloads for all 3 endpoints and parses responses', () async {
      final recorded = <(String, String, dynamic)>[];
      final dio = ApiClient.createDioForTesting(
        adapter: _MockAdapter((options) async {
          recorded.add((options.method, options.path, options.data));
          if (options.path == ApiConstants.forgotPassword) {
            return _jsonBody({
              'success': true,
              'message':
                  'Jika email terdaftar di SewaKasir, kami telah mengirimkan kode verifikasi ke inbox Anda.',
            }, 200);
          }
          if (options.path == ApiConstants.verifyResetOtp) {
            return _jsonBody({
              'success': true,
              'reset_token': 'tok_abc123',
              'data': {'reset_token': 'tok_abc123'},
            }, 200);
          }
          if (options.path == ApiConstants.resetPassword) {
            return _jsonBody({
              'success': true,
              'message':
                  'Kata sandi berhasil diperbarui. Silakan masuk dengan sandi baru.',
            }, 200);
          }
          return _jsonBody({'message': 'Not found'}, 404);
        }),
      );

      final repo = AuthRepository(dio: dio);

      final forgotMsg = await repo.requestPasswordResetOtp('  kasir@toko.id  ');
      expect(forgotMsg, contains('Jika email terdaftar di SewaKasir'));

      final resetToken = await repo.verifyPasswordResetOtp(
        ' kasir@toko.id ',
        ' 123456 ',
      );
      expect(resetToken, 'tok_abc123');

      final resetMsg = await repo.resetPassword(
        email: ' kasir@toko.id ',
        resetToken: resetToken,
        password: 'NewPassword123',
        passwordConfirmation: 'NewPassword123',
      );
      expect(resetMsg, 'Kata sandi berhasil diperbarui. Silakan masuk dengan sandi baru.');

      expect(recorded.length, 3);
      expect(recorded[0].$1, 'POST');
      expect(recorded[0].$2, '/auth/forgot-password');
      expect(recorded[0].$3, {'email': 'kasir@toko.id'});

      expect(recorded[1].$1, 'POST');
      expect(recorded[1].$2, '/auth/verify-reset-otp');
      expect(recorded[1].$3, {'email': 'kasir@toko.id', 'otp': '123456'});

      expect(recorded[2].$1, 'POST');
      expect(recorded[2].$2, '/auth/reset-password');
      expect(recorded[2].$3, {
        'email': 'kasir@toko.id',
        'reset_token': 'tok_abc123',
        'password': 'NewPassword123',
        'password_confirmation': 'NewPassword123',
      });
    });

    test('surfaces clear Indonesian errors for 422 and 429 responses', () async {
      var mode = 422;
      final dio = ApiClient.createDioForTesting(
        adapter: _MockAdapter((options) async {
          if (mode == 422) {
            return _jsonBody({
              'success': false,
              'code': 'OTP_INVALID',
              'message': 'Kode verifikasi tidak valid.',
            }, 422);
          }
          return _jsonBody({'message': 'Too Many Attempts.'}, 429);
        }),
      );
      final repo = AuthRepository(dio: dio);

      try {
        await repo.verifyPasswordResetOtp('kasir@toko.id', '000000');
        fail('Expected 422 DioException');
      } catch (e) {
        expect(ApiClient.extractErrorMessage(e), 'Kode verifikasi tidak valid.');
        expect(ApiClient.extractErrorCode(e), 'OTP_INVALID');
      }

      mode = 429;
      try {
        await repo.requestPasswordResetOtp('kasir@toko.id');
        fail('Expected 429 DioException');
      } catch (e) {
        expect(
          ApiClient.extractErrorMessage(e),
          ApiException.rateLimitedMessage,
        );
      }
    });
  });

  group('ForgotPasswordScreen 3-step flow & LoginScreen integration', () {
    testWidgets(
      'full flow from LoginScreen pre-fills email, resets password, clears old password, and shows SnackBar',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) => errors.add(details);
        addTearDown(() => FlutterError.onError = prevOnError);

        final fakeRepo = _FakeForgotAuthRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appEnvironmentProvider.overrideWithValue(
                AppEnvironment.production,
              ),
              authRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(home: LoginScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Pre-enter email & old password on LoginScreen
        await tester.enterText(
          find.byKey(const Key('login_email_field')),
          'owner@sewakasir.id',
        );
        await tester.enterText(
          find.byKey(const Key('login_password_field')),
          'oldpassword',
        );

        await tester.ensureVisible(
          find.byKey(const Key('login_forgot_password_button')),
        );
        await tester.tap(find.byKey(const Key('login_forgot_password_button')));
        await tester.pumpAndSettle();

        // Step 1: email is pre-filled
        final emailField = tester.widget<TextField>(
          find.byKey(const Key('forgot_email_field')),
        );
        expect(emailField.controller?.text, 'owner@sewakasir.id');

        await tester.ensureVisible(
          find.byKey(const Key('forgot_send_otp_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_send_otp_button')));
        await tester.pumpAndSettle();

        // Step 2: Neutral conditional copy (no account enumeration), typo & Google hints, OTP config, 60s countdown
        expect(
          find.textContaining('Kami telah mengirimkan kode verifikasi'),
          findsNothing,
        );
        expect(
          find.textContaining('terdaftar dengan kata sandi'),
          findsOneWidget,
        );
        expect(find.textContaining('Spam'), findsOneWidget);
        expect(find.textContaining('salah ketik'), findsOneWidget);
        expect(find.textContaining('Masuk dengan Google'), findsOneWidget);
        expect(find.byKey(const Key('forgot_edit_email_button')), findsOneWidget);
        final otpField = tester.widget<TextField>(
          find.byKey(const Key('forgot_otp_field')),
        );
        expect(otpField.maxLength, 6);
        expect(otpField.autofillHints, contains(AutofillHints.oneTimeCode));
        expect(find.text('01:00'), findsOneWidget);
        expect(
          find.text('Belum menerima kode? Kirim ulang (60d)'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('forgot_otp_field')),
          '654321',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_verify_otp_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_verify_otp_button')));
        await tester.pumpAndSettle();

        // Step 3: Enter new password & confirmation
        await tester.enterText(
          find.byKey(const Key('forgot_new_password_field')),
          'NewSecurePass123',
        );
        await tester.enterText(
          find.byKey(const Key('forgot_confirm_password_field')),
          'NewSecurePass123',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_save_password_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_save_password_button')));
        await tester.pumpAndSettle();

        // Popped back to LoginScreen: email preserved, old password cleared, SnackBar shown
        expect(find.byKey(const Key('login_email_field')), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('login_email_field')))
              .controller
              ?.text,
          'owner@sewakasir.id',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('login_password_field')))
              .controller
              ?.text,
          isEmpty,
        );
        expect(
          find.text(
            'Kata sandi berhasil diperbarui. Silakan masuk dengan sandi baru.',
          ),
          findsOneWidget,
        );
        expect(fakeRepo.lastResetPayload, {
          'email': 'owner@sewakasir.id',
          'reset_token': 'reset_token_64_chars_value',
          'password': 'NewSecurePass123',
          'password_confirmation': 'NewSecurePass123',
        });

        final overflowErrors = errors
            .where((e) => e.toString().contains('overflowed'))
            .toList();
        expect(overflowErrors, isEmpty);
      },
    );

    testWidgets(
      'prevents double-tap while sending OTP, ticks 60s countdown to re-enable resend, and allows editing email',
      (tester) async {
        final completer = Completer<String>();
        final fakeRepo = _FakeForgotAuthRepository()
          ..onRequestOtp = (email) {
            if (!completer.isCompleted) return completer.future;
            return Future.value('OTP dikirim ulang.');
          };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
            child: const MaterialApp(
              home: ForgotPasswordScreen(initialEmail: 'staff@sewakasir.id'),
            ),
          ),
        );

        // Tap send button twice while request is in-flight
        final sendBtnFinder = find.byKey(const Key('forgot_send_otp_button'));
        await tester.tap(sendBtnFinder);
        await tester.pump();
        expect(
          tester.widget<ElevatedButton>(sendBtnFinder).onPressed,
          isNull,
        );
        await tester.tap(sendBtnFinder, warnIfMissed: false);
        expect(fakeRepo.requestCalls, 1);

        completer.complete('OTP terkirim.');
        await tester.pumpAndSettle();

        // Countdown starts at 60s and button is disabled
        final resendFinder = find.byKey(const Key('forgot_resend_otp_button'));
        expect(tester.widget<TextButton>(resendFinder).onPressed, isNull);
        expect(
          find.text('Belum menerima kode? Kirim ulang (60d)'),
          findsOneWidget,
        );

        // Advance 30s -> still disabled at 30d
        await tester.pump(const Duration(seconds: 30));
        expect(
          find.text('Belum menerima kode? Kirim ulang (30d)'),
          findsOneWidget,
        );
        expect(tester.widget<TextButton>(resendFinder).onPressed, isNull);

        // Advance remaining 30s -> enabled and resends
        await tester.pump(const Duration(seconds: 30));
        expect(
          find.text('Belum menerima kode? Kirim ulang'),
          findsOneWidget,
        );
        expect(tester.widget<TextButton>(resendFinder).onPressed, isNotNull);

        await tester.tap(resendFinder);
        await tester.pumpAndSettle();
        expect(fakeRepo.requestCalls, 2);
        expect(
          find.text('Belum menerima kode? Kirim ulang (60d)'),
          findsOneWidget,
        );

        // Edit email returns to Step 1
        await tester.tap(find.byKey(const Key('forgot_edit_email_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('forgot_email_field')), findsOneWidget);
      },
    );

    testWidgets(
      'validates password length and mismatch on Step 3 and surfaces 422 / 429 API errors',
      (tester) async {
        var verifyShouldFail = true;
        var requestShouldRateLimit = true;
        final fakeRepo = _FakeForgotAuthRepository()
          ..onRequestOtp = (email) async {
            if (requestShouldRateLimit) {
              requestShouldRateLimit = false;
              throw const ApiException(
                statusCode: 429,
                message: ApiException.rateLimitedMessage,
              );
            }
            return 'OTP terkirim.';
          }
          ..onVerifyOtp = (email, otp) async {
            if (verifyShouldFail) {
              verifyShouldFail = false;
              throw const ApiException(
                statusCode: 422,
                errorCode: 'OTP_INVALID',
                message: 'Kode verifikasi tidak valid.',
              );
            }
            return 'valid_reset_token';
          };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
            child: const MaterialApp(
              home: ForgotPasswordScreen(initialEmail: 'kasir@sewakasir.id'),
            ),
          ),
        );

        // 429 rate-limit error on Step 1
        await tester.tap(find.byKey(const Key('forgot_send_otp_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('forgot_error_banner')), findsOneWidget);
        expect(find.text(ApiException.rateLimitedMessage), findsOneWidget);

        // Retry succeeds -> Step 2
        await tester.tap(find.byKey(const Key('forgot_send_otp_button')));
        await tester.pumpAndSettle();

        // 422 invalid OTP on Step 2
        await tester.enterText(
          find.byKey(const Key('forgot_otp_field')),
          '000000',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_verify_otp_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_verify_otp_button')));
        await tester.pumpAndSettle();
        expect(find.text('Kode verifikasi tidak valid.'), findsOneWidget);

        // Valid OTP -> Step 3
        await tester.enterText(
          find.byKey(const Key('forgot_otp_field')),
          '123456',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_verify_otp_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_verify_otp_button')));
        await tester.pumpAndSettle();

        // Short password rejected locally before calling repository
        await tester.enterText(
          find.byKey(const Key('forgot_new_password_field')),
          'short',
        );
        await tester.enterText(
          find.byKey(const Key('forgot_confirm_password_field')),
          'short',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_save_password_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_save_password_button')));
        await tester.pumpAndSettle();
        expect(find.text('Kata sandi minimal 8 karakter.'), findsOneWidget);
        expect(fakeRepo.resetCalls, 0);

        // Mismatched confirmation rejected locally before calling repository
        await tester.enterText(
          find.byKey(const Key('forgot_new_password_field')),
          'Password123',
        );
        await tester.enterText(
          find.byKey(const Key('forgot_confirm_password_field')),
          'Different123',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_save_password_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_save_password_button')));
        await tester.pumpAndSettle();
        expect(find.text('Konfirmasi kata sandi tidak cocok.'), findsOneWidget);
        expect(fakeRepo.resetCalls, 0);
      },
    );

    testWidgets(
      'backing out of Step 3 clears consumed OTP and forces fresh verification before Step 3',
      (tester) async {
        var verifyCount = 0;
        final fakeRepo = _FakeForgotAuthRepository()
          ..onVerifyOtp = (email, otp) async {
            verifyCount++;
            return 'reset_token_$verifyCount';
          };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
            child: const MaterialApp(
              home: ForgotPasswordScreen(initialEmail: 'owner@sewakasir.id'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Step 1 -> Step 2 -> Step 3
        await tester.tap(find.byKey(const Key('forgot_send_otp_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('forgot_otp_field')),
          '654321',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_verify_otp_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_verify_otp_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('forgot_new_password_field')), findsOneWidget);
        expect(fakeRepo.verifyCalls, 1);

        // Press Back from Step 3 -> Step 2: consumed OTP must be cleared
        await tester.tap(find.byKey(const Key('forgot_back_button')));
        await tester.pumpAndSettle();

        final otpField = tester.widget<TextField>(
          find.byKey(const Key('forgot_otp_field')),
        );
        expect(otpField.controller?.text, isEmpty);

        // Attempting to verify without entering a fresh OTP is rejected locally (no API call)
        await tester.ensureVisible(
          find.byKey(const Key('forgot_verify_otp_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_verify_otp_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Kode verifikasi harus berupa 6 digit angka.'),
          findsOneWidget,
        );
        expect(fakeRepo.verifyCalls, 1);

        // Re-verifying with a new OTP obtains a fresh reset token for Step 3
        await tester.enterText(
          find.byKey(const Key('forgot_otp_field')),
          '999888',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_verify_otp_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_verify_otp_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('forgot_new_password_field')),
          'FreshPassword123',
        );
        await tester.enterText(
          find.byKey(const Key('forgot_confirm_password_field')),
          'FreshPassword123',
        );
        await tester.ensureVisible(
          find.byKey(const Key('forgot_save_password_button')),
        );
        await tester.tap(find.byKey(const Key('forgot_save_password_button')));
        await tester.pumpAndSettle();

        expect(fakeRepo.verifyCalls, 2);
        expect(fakeRepo.lastResetPayload?['reset_token'], 'reset_token_2');
      },
    );

    testWidgets(
      'renders all 3 steps without overflow on 360x800, 390x844, and 768x1024',
      (tester) async {
        const viewports = [Size(360, 800), Size(390, 844), Size(768, 1024)];
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (final size in viewports) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final errors = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) => errors.add(details);

          try {
            final fakeRepo = _FakeForgotAuthRepository();
            await tester.pumpWidget(
              ProviderScope(
                key: ValueKey(size),
                overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
                child: const MaterialApp(
                  home: ForgotPasswordScreen(initialEmail: 'owner@sewakasir.id'),
                ),
              ),
            );
            await tester.pumpAndSettle();

            // Step 1 -> Step 2 -> Step 3
            await tester.ensureVisible(
              find.byKey(const Key('forgot_send_otp_button')),
            );
            await tester.tap(find.byKey(const Key('forgot_send_otp_button')));
            await tester.pumpAndSettle();
            await tester.enterText(
              find.byKey(const Key('forgot_otp_field')),
              '123456',
            );
            await tester.ensureVisible(
              find.byKey(const Key('forgot_verify_otp_button')),
            );
            await tester.tap(find.byKey(const Key('forgot_verify_otp_button')));
            await tester.pumpAndSettle();
            expect(
              find.byKey(const Key('forgot_new_password_field')),
              findsOneWidget,
            );
          } finally {
            FlutterError.onError = prevOnError;
          }

          final overflows = errors
              .where((e) => e.toString().contains('overflowed'))
              .toList();
          expect(overflows, isEmpty, reason: 'Overflow on viewport $size');
        }
      },
    );
  });
}
