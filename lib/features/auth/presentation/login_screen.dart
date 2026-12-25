import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/legal_links.dart';
import '../../../shared/widgets/airy_settings_widgets.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../onboarding/presentation/intro_onboarding_screen.dart';
import '../data/auth_repository.dart';
import '../providers/auth_provider.dart';
import 'forgot_password_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @visibleForTesting
  static String? extractGoogleSignInErrorCode(Object error) {
    final text = error is PlatformException
        ? '${error.code} ${error.message ?? ''} ${error.details ?? ''}'
        : error.toString();
    final apiMatch = RegExp(r'ApiException:\s*(\d+)').firstMatch(text);
    if (apiMatch != null) return apiMatch.group(1);
    if (error is PlatformException) {
      final code = error.code.trim();
      if (code.isNotEmpty) return code;
    }
    return null;
  }

  @visibleForTesting
  static bool isGoogleSignInCancelled(Object error) {
    final code = extractGoogleSignInErrorCode(error)?.toLowerCase();
    return code == '12501' ||
        code == 'sign_in_canceled' ||
        code == 'sign_in_cancelled';
  }

  @visibleForTesting
  static String formatGoogleSignInReleaseError(Object error) {
    final code = extractGoogleSignInErrorCode(error);
    if (code == '10' || code == '12500') {
      return 'Konfigurasi autentikasi Google belum sesuai (Kode: $code). Hubungi tim dukungan atau masuk dengan email dan kata sandi.';
    }
    if (code == '7' || code == 'network_error') {
      return 'Koneksi internet bermasalah saat autentikasi Google (Kode: $code). Periksa jaringan Anda lalu coba lagi.';
    }
    if (code != null && code.isNotEmpty) {
      return 'Autentikasi Google gagal (Kode: $code). Silakan coba lagi atau masuk dengan email dan kata sandi.';
    }
    return 'Autentikasi Google gagal. Silakan coba lagi atau masuk dengan email dan kata sandi.';
  }

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isDemoExpanded = true;
  bool _isGoogleSigningIn = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool get _isDevelopmentMode =>
      kDebugMode &&
      ref.read(appEnvironmentProvider) == AppEnvironment.development &&
      AppConfig.isDevelopment;

  void _login() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Harap masukkan email dan kata sandi.')),
      );
      return;
    }

    final success = await ref
        .read(authProvider.notifier)
        .login(email, password);
    if (!success && mounted) {
      final error = ref.read(authProvider).errorMessage ?? 'Login gagal.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error),
          backgroundColor: AppColors.danger,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  Future<String> _getEffectiveServerClientId() async {
    if (!_isDevelopmentMode) {
      return ApiConstants.googleServerClientId.trim();
    }
    final prefs = await SharedPreferences.getInstance();
    final custom = prefs.getString('google_server_client_id')?.trim();
    if (custom != null && custom.isNotEmpty) {
      return custom;
    }
    return ApiConstants.googleServerClientId.trim();
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isGoogleSigningIn) return;
    setState(() => _isGoogleSigningIn = true);
    var serverClientId = ApiConstants.googleServerClientId.trim();

    try {
      serverClientId = await _getEffectiveServerClientId();
      if (serverClientId.isEmpty) {
        if (!mounted) return;
        if (_isDevelopmentMode) {
          _showConfigGoogleClientIdDialog();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Konfigurasi Google Sign-In belum tersedia.'),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }

      final googleSignIn = AuthRepository.sharedGoogleSignIn(
        serverClientId: serverClientId,
      );

      // Logout already signs out the SDK; only clear a lingering Google session
      // (e.g. after a prior backend 403/409 rejection) so the account picker opens.
      try {
        if (await googleSignIn.isSignedIn()) {
          await googleSignIn.signOut().timeout(const Duration(seconds: 2));
        }
      } catch (_) {}

      final account = await googleSignIn.signIn();
      if (account == null) {
        return;
      }

      final auth = await account.authentication;
      final idToken = auth.idToken;

      if (idToken == null || idToken.isEmpty) {
        if (mounted) {
          _showDiagnosticErrorDialog(
            title: _isDevelopmentMode
                ? 'ID Token Tidak Diterima'
                : 'Gagal Masuk dengan Google',
            message: kDebugMode && _isDevelopmentMode
                ? 'Google Play Services berhasil memilih akun (${account.email}), tetapi tidak mengembalikan ID Token.\n\n'
                      'Langkah Perbaikan di Google Cloud Console:\n'
                      '1. Pastikan Web Client ID yang digunakan ($serverClientId) benar dari menu Credentials > OAuth 2.0 Client IDs > Web application.\n'
                      '2. Pastikan Android Client ID sudah dibuat dengan:\n'
                      '   - Package name: id.sewakasir.mobile\n'
                      '   - Debug SHA-1: 98:8C:86:65:AA:EF:A8:F8:57:E2:F0:89:E1:1C:E1:D3:BD:7B:96:D6\n'
                      '   - Release Upload SHA-1: 78:BD:2E:CA:9B:D4:B1:63:C5:FB:F5:39:E0:87:22:61:D6:C4:6F:9B\n'
                      '   - Play App Signing SHA-1: 26:8D:40:81:23:4E:00:26:CC:A5:1E:CD:C2:98:6D:CE:F3:B3:EF:C3'
                : 'Autentikasi Google belum dapat diproses saat ini (Kode: NO_ID_TOKEN). Silakan coba lagi atau masuk menggunakan email dan kata sandi.',
          );
        }
        return;
      }

      final success = await ref
          .read(authProvider.notifier)
          .googleSignIn(idToken: idToken);

      if (!success && mounted) {
        final error =
            ref.read(authProvider).errorMessage ?? 'Autentikasi Google gagal.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error),
            backgroundColor: AppColors.danger,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (!mounted || LoginScreen.isGoogleSignInCancelled(e)) return;
      final errorStr = e.toString();
      final errorCode = LoginScreen.extractGoogleSignInErrorCode(e);
      if (kDebugMode &&
          _isDevelopmentMode &&
          (errorCode == '10' || errorStr.contains('10:'))) {
        _showDiagnosticErrorDialog(
          title: 'Google Sign-In Error 10 (DEVELOPER_ERROR)',
          message:
              'Google Play Services menolak autentikasi karena konfigurasi belum sesuai di Google Cloud Console.\n\n'
              'Pastikan di Google Cloud Console:\n'
              '1. Android Client ID terdaftar:\n'
              '   Package: id.sewakasir.mobile\n'
              '   Debug SHA-1: 98:8C:86:65:AA:EF:A8:F8:57:E2:F0:89:E1:1C:E1:D3:BD:7B:96:D6\n'
              '   Release Upload SHA-1: 78:BD:2E:CA:9B:D4:B1:63:C5:FB:F5:39:E0:87:22:61:D6:C4:6F:9B\n'
              '   Play App Signing SHA-1: 26:8D:40:81:23:4E:00:26:CC:A5:1E:CD:C2:98:6D:CE:F3:B3:EF:C3\n'
              '2. Web Client ID terdaftar & cocok dengan serverClientId:\n'
              '   $serverClientId\n'
              '3. OAuth consent screen sudah diatur dan menyertakan akun Google uji coba sebagai Test User (jika status masih Testing).',
        );
      } else {
        _showDiagnosticErrorDialog(
          title: 'Gagal Masuk dengan Google',
          message: _isDevelopmentMode
              ? errorStr
                    .replaceAll('Exception: ', '')
                    .replaceAll('PlatformException(', '')
              : LoginScreen.formatGoogleSignInReleaseError(e),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isGoogleSigningIn = false);
      }
    }
  }

  void _showDiagnosticErrorDialog({
    required String title,
    required String message,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AppColors.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: SelectableText(
          message,
          style: const TextStyle(
            fontSize: 13,
            height: 1.45,
            color: Color(0xFF475569),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
          if (_isDevelopmentMode)
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                _showServerSettings(context);
              },
              child: const Text('Buka Pengaturan'),
            ),
        ],
      ),
    );
  }

  void _showConfigGoogleClientIdDialog() async {
    if (!_isDevelopmentMode) return;
    final currentId = await _getEffectiveServerClientId();
    final ctrl = TextEditingController(text: currentId);

    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Row(
          children: [
            Icon(Icons.vpn_key_rounded, color: Color(0xFF0F172A)),
            SizedBox(width: 8),
            Text(
              'Konfigurasi Web Client ID',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Untuk mengaktifkan autentikasi Google Sign-In asli di HP Android, masukkan Web OAuth Client ID dari Google Cloud Console:',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: airyInputDecoration(
                hintText: 'xxxx.apps.googleusercontent.com',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final newId = ctrl.text.trim();
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('google_server_client_id', newId);
              if (ctx.mounted) Navigator.pop(ctx);
              if (newId.isNotEmpty) {
                _handleGoogleSignIn();
              }
            },
            child: const Text('Simpan & Masuk'),
          ),
        ],
      ),
    );
  }

  void _quickFill(String email) {
    setState(() {
      _emailController.text = email;
      _passwordController.text = 'password';
    });
  }

  void _showServerSettings(BuildContext context) async {
    if (!_isDevelopmentMode) return;
    final prefs = await SharedPreferences.getInstance();
    final urlCtrl = TextEditingController(text: ApiClient().currentBaseUrl);
    final googleIdCtrl = TextEditingController(
      text:
          prefs.getString('google_server_client_id') ??
          ApiConstants.googleServerClientId,
    );

    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: const Text(
            'Pengaturan Server & OAuth',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                airyFieldLabel('1. Base URL Backend Laravel'),
                const SizedBox(height: 6),
                TextField(
                  controller: urlCtrl,
                  decoration: airyInputDecoration(
                    hintText: 'http://192.168.1.101:8000/api/v1',
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.usb_rounded, size: 14),
                      label: const Text(
                        '127.0.0.1 (USB)',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      onPressed: () =>
                          urlCtrl.text = ApiConstants.usbReverseBaseUrl,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.wifi_rounded, size: 14),
                      label: const Text(
                        '192.168.1.101 (LAN)',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      onPressed: () =>
                          urlCtrl.text = ApiConstants.currentLanPcBaseUrl,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.smart_screen_rounded, size: 14),
                      label: const Text(
                        '10.0.2.2 (Emulator)',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      onPressed: () =>
                          urlCtrl.text = ApiConstants.emulatorBaseUrl,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.language_rounded, size: 14),
                      label: const Text(
                        'Laragon vhost',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      onPressed: () =>
                          urlCtrl.text = ApiConstants.laragonVhostUrl,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                airyFieldLabel('2. Google Web OAuth Client ID'),
                const SizedBox(height: 6),
                TextField(
                  controller: googleIdCtrl,
                  decoration: airyInputDecoration(
                    hintText: 'xxxx.apps.googleusercontent.com',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                elevation: 0,
                minimumSize: const Size(88, 42),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () async {
                final newUrl = urlCtrl.text.trim();
                final newClientId = googleIdCtrl.text.trim();
                await ApiClient().updateBaseUrl(newUrl);
                await prefs.setString('google_server_client_id', newClientId);
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Pengaturan disimpan: $newUrl')),
                  );
                }
              },
              child: const Text('Simpan'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openForgotPassword() async {
    final result = await Navigator.of(context).push<ForgotPasswordResult>(
      MaterialPageRoute(
        builder: (_) => ForgotPasswordScreen(
          initialEmail: _emailController.text.trim(),
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _emailController.text = result.email;
      _passwordController.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: AppColors.success,
      ),
    );
  }

  void _showRegistrationOnboardingSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Daftar Akun Usaha Gratis',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Buat workspace rental baru dalam 3 langkah singkat: pilih akun Google Anda, isi profil usaha & cabang utama, lalu pilih preset katalog awal.',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  _handleGoogleSignIn();
                },
                icon: const Icon(Icons.g_mobiledata_rounded, size: 22),
                label: const Text(
                  'Daftar dengan Google',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Nanti Saja',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDevTopBar(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Container(
          key: const Key('login_dev_badge'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: const Color(0xFFFDE68A), width: 1),
          ),
          child: const Text(
            'DEV',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: Color(0xFFB45309),
            ),
          ),
        ),
        IconButton(
          key: const Key('login_server_config_button'),
          icon: const Icon(
            Icons.dns_outlined,
            size: 20,
            color: Color(0xFF64748B),
          ),
          tooltip: 'Pengaturan Server API',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          onPressed: () => _showServerSettings(context),
        ),
      ],
    );
  }

  Widget _buildDemoSection() {
    return Container(
      key: const Key('login_demo_section'),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const Key('login_demo_toggle'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _isDemoExpanded = !_isDemoExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'PILIHAN AKUN DEMO RESMI',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                  Icon(
                    _isDemoExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: const Color(0xFF64748B),
                  ),
                ],
              ),
            ),
          ),
          if (_isDemoExpanded) ...[
            const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ActionChip(
                    key: const Key('demo_fill_kasir'),
                    label: const Text(
                      'Kasir Genteng',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    onPressed: () => _quickFill('kasir.genteng@rentcore.id'),
                  ),
                  ActionChip(
                    key: const Key('demo_fill_manager'),
                    label: const Text(
                      'Manager Genteng',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    onPressed: () => _quickFill('manager.genteng@rentcore.id'),
                  ),
                  ActionChip(
                    key: const Key('demo_fill_owner'),
                    label: const Text(
                      'Owner',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    onPressed: () => _quickFill('superadmin@rentcore.id'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  int _tabletSlideIndex = 0;

  Widget _buildTabletShowcasePane() {
    const slides = IntroOnboardingScreen.slides;
    final slide = slides[_tabletSlideIndex];
    return Container(
      key: const Key('login_tablet_showcase_pane'),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          right: BorderSide(color: AppColors.hairlineBorder, width: 1),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'SK',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'SewaKasir',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.inkPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                ],
              ),
              Text(
                '${_tabletSlideIndex + 1} / ${slides.length}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkMuted,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      height: 260,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: AppColors.hairlineBorder),
                      ),
                      child: Image.asset(
                        slide.imageAsset,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.storefront_rounded,
                          size: 64,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        slide.label,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      slide.title,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkPrimary,
                        letterSpacing: -0.5,
                        height: 1.22,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      slide.description,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.inkSecondary,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.canvas,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.hairlineBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < slides.length; i++)
                                GestureDetector(
                                  onTap: () =>
                                      setState(() => _tabletSlideIndex = i),
                                  child: Container(
                                    width: i == _tabletSlideIndex ? 18 : 7,
                                    height: 7,
                                    margin: EdgeInsets.only(
                                      left: i == 0 ? 0 : 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: i == _tabletSlideIndex
                                          ? AppColors.accent
                                          : const Color(0xFFCBD5E1),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: _tabletSlideIndex > 0
                                  ? () => setState(() => _tabletSlideIndex--)
                                  : null,
                              style: IconButton.styleFrom(
                                backgroundColor: AppColors.canvas,
                                side: const BorderSide(
                                  color: AppColors.hairlineBorder,
                                ),
                              ),
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: _tabletSlideIndex < slides.length - 1
                                  ? () => setState(() => _tabletSlideIndex++)
                                  : null,
                              style: IconButton.styleFrom(
                                backgroundColor: AppColors.canvas,
                                side: const BorderSide(
                                  color: AppColors.hairlineBorder,
                                ),
                              ),
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final env = ref.watch(appEnvironmentProvider);
    final isDevelopment = kDebugMode && env == AppEnvironment.development;
    final isWide = context.isWide;

    final formPane = LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWide ? 400 : 430),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                          if (isDevelopment) ...[
                            _buildDevTopBar(context),
                            const SizedBox(height: 16),
                          ],

                          const Text(
                            'Masuk ke SewaKasir',
                            style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              color: AppColors.inkPrimary,
                              letterSpacing: -0.9,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Kelola sewa, unit, dan transaksi dengan mudah.',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w400,
                              color: AppColors.inkMuted,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 32),

                          // Borderless Airy Minimalist Form
                        airyFieldLabel('Email'),
                        const SizedBox(height: 6),
                        TextField(
                          key: const Key('login_email_field'),
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          style: const TextStyle(
                            fontSize: 14.5,
                            color: Color(0xFF0F172A),
                            fontWeight: FontWeight.w500,
                          ),
                          decoration: airyInputDecoration(
                            hintText: 'nama@usaha.com',
                            prefixIcon: const Icon(
                              Icons.alternate_email_rounded,
                              size: 20,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        airyFieldLabel('Kata Sandi'),
                        const SizedBox(height: 6),
                        TextField(
                          key: const Key('login_password_field'),
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _login(),
                          style: const TextStyle(
                            fontSize: 14.5,
                            color: Color(0xFF0F172A),
                            fontWeight: FontWeight.w500,
                          ),
                          decoration: airyInputDecoration(
                            hintText: 'Masukkan kata sandi',
                            prefixIcon: const Icon(
                              Icons.lock_outline_rounded,
                              size: 20,
                              color: Color(0xFF64748B),
                            ),
                            suffixIcon: IconButton(
                              key: const Key(
                                'login_password_visibility_toggle',
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 20,
                                color: const Color(0xFF64748B),
                              ),
                              onPressed: () {
                                setState(() {
                                  _obscurePassword = !_obscurePassword;
                                });
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            key: const Key('login_forgot_password_button'),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _openForgotPassword,
                            child: const Text(
                              'Lupa Kata Sandi?',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Primary Sign-In CTA
                        SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            key: const Key('login_submit_button'),
                            onPressed: authState.isLoading ? null : _login,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F172A),
                              disabledBackgroundColor: const Color(0xFF0F172A)
                                  .withValues(alpha: 0.65),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              minimumSize: const Size(double.infinity, 48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: authState.isLoading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    'Masuk',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Hairline Divider
                        const Row(
                          children: [
                            Expanded(
                              child: Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFFF1F5F9),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 14),
                              child: Text(
                                'atau',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFFF1F5F9),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // Google Sign-In Secondary CTA
                        SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            key: const Key('login_google_button'),
                            onPressed: (authState.isLoading || _isGoogleSigningIn)
                                ? null
                                : _handleGoogleSignIn,
                            icon: const Icon(
                              Icons.g_mobiledata_rounded,
                              size: 24,
                              color: Color(0xFF0F172A),
                            ),
                            label: const Text(
                              'Masuk dengan Google',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFFFFFFFF),
                              side: const BorderSide(
                                color: Color(0xFFE2E8F0),
                                width: 1,
                              ),
                              elevation: 0,
                              minimumSize: const Size(double.infinity, 48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),

                        // Registration Footer
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 4,
                          children: [
                            const Text(
                              'Belum punya akun usaha?',
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            InkWell(
                              key: const Key('login_register_button'),
                              borderRadius: BorderRadius.circular(6),
                              onTap: _showRegistrationOnboardingSheet,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 4,
                                ),
                                child: Text(
                                  'Daftar Gratis',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        if (kDebugMode && isDevelopment) ...[
                          const SizedBox(height: 24),
                          _buildDemoSection(),
                        ],

                        const SizedBox(height: 16),
                        Center(
                          child: TextButton.icon(
                            key: const Key('login_privacy_policy_button'),
                            onPressed: () => LegalLinks.openExternal(
                              context,
                              LegalLinks.privacyPolicyUri,
                            ),
                            icon: const Icon(
                              Icons.privacy_tip_outlined,
                              size: 15,
                              color: Color(0xFF64748B),
                            ),
                            label: const Text(
                              'Kebijakan Privasi',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF64748B),
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: const Color(0xFFFFFFFF),
        body: SafeArea(
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 105, child: _buildTabletShowcasePane()),
                    Expanded(flex: 95, child: formPane),
                  ],
                )
              : formPane,
        ),
      ),
    );
  }
}
