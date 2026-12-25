import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../shared/widgets/airy_settings_widgets.dart';
import '../providers/auth_repository_provider.dart';

class ForgotPasswordResult {
  final String email;
  final String message;

  const ForgotPasswordResult({
    required this.email,
    required this.message,
  });
}

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  final String initialEmail;

  @visibleForTesting
  final int resendCooldownSeconds;

  const ForgotPasswordScreen({
    super.key,
    this.initialEmail = '',
    this.resendCooldownSeconds = 60,
  });

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  static final _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static const _stepTitles = ['Lupa Sandi', 'Verifikasi', 'Sandi Baru'];

  late final TextEditingController _emailController;
  final _otpController = TextEditingController();
  final _otpFocusNode = FocusNode();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  int _step = 0;
  String _submittedEmail = '';
  String? _resetToken;
  bool _isSubmitting = false;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  String? _errorMessage;

  Timer? _cooldownTimer;
  int _cooldownRemaining = 0;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail.trim());
    _otpFocusNode.addListener(_onOtpFocusChanged);
  }

  void _onOtpFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _otpFocusNode.removeListener(_onOtpFocusChanged);
    _otpFocusNode.dispose();
    _emailController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _cooldownRemaining = widget.resendCooldownSeconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownRemaining <= 1) {
        timer.cancel();
        setState(() => _cooldownRemaining = 0);
      } else {
        setState(() => _cooldownRemaining -= 1);
      }
    });
  }

  String _formatCountdown(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _submitEmail({bool isResend = false}) async {
    if (_isSubmitting) return;
    final email = (isResend ? _submittedEmail : _emailController.text).trim();
    if (email.isEmpty || !_emailRegex.hasMatch(email)) {
      setState(() => _errorMessage = 'Masukkan alamat email yang valid.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final repo = ref.read(authRepositoryProvider);
      await repo.requestPasswordResetOtp(email);
      if (!mounted) return;
      setState(() {
        _submittedEmail = email;
        _emailController.text = email;
        if (!isResend) {
          _otpController.clear();
          _resetToken = null;
          _step = 1;
        }
      });
      _startCooldown();
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = ApiClient.extractErrorMessage(e));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _submitOtp() async {
    if (_isSubmitting) return;
    final otp = _otpController.text.trim();
    if (otp.length != 6 || !RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(
        () => _errorMessage = 'Kode verifikasi harus berupa 6 digit angka.',
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final repo = ref.read(authRepositoryProvider);
      final token = await repo.verifyPasswordResetOtp(_submittedEmail, otp);
      if (!mounted) return;
      _cooldownTimer?.cancel();
      setState(() {
        _resetToken = token;
        _cooldownRemaining = 0;
        _newPasswordController.clear();
        _confirmPasswordController.clear();
        _step = 2;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = ApiClient.extractErrorMessage(e));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _submitNewPassword() async {
    if (_isSubmitting) return;
    final password = _newPasswordController.text;
    final confirm = _confirmPasswordController.text;

    if (password.length < 8) {
      setState(() => _errorMessage = 'Kata sandi minimal 8 karakter.');
      return;
    }
    if (password != confirm) {
      setState(
        () => _errorMessage = 'Konfirmasi kata sandi tidak cocok.',
      );
      return;
    }

    final token = _resetToken;
    if (token == null || token.isEmpty) {
      setState(() {
        _step = 0;
        _errorMessage = 'Sesi reset telah berakhir. Silakan ulangi permintaan.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final repo = ref.read(authRepositoryProvider);
      final message = await repo.resetPassword(
        email: _submittedEmail,
        resetToken: token,
        password: password,
        passwordConfirmation: confirm,
      );
      if (!mounted) return;
      Navigator.of(context).pop(
        ForgotPasswordResult(email: _submittedEmail, message: message),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = ApiClient.extractErrorMessage(e));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _backToEditEmail() {
    if (_isSubmitting) return;
    _cooldownTimer?.cancel();
    setState(() {
      _step = 0;
      _cooldownRemaining = 0;
      _errorMessage = null;
      _resetToken = null;
    });
  }

  void _handleBack() {
    if (_isSubmitting) return;
    if (_step == 0) {
      Navigator.of(context).maybePop();
      return;
    }
    if (_step == 1) {
      _backToEditEmail();
      return;
    }
    // Clear the consumed OTP and reset token so a spent code cannot be resubmitted.
    _otpController.clear();
    setState(() {
      _step = 1;
      _resetToken = null;
      _errorMessage = null;
    });
  }

  InputDecoration _forgotInputDecoration({
    required String hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    return airyInputDecoration(
      hintText: hintText,
      enabled: !_isSubmitting,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
    ).copyWith(
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
      ),
    );
  }

  Widget _buildTopHeader() {
    final progress = (_step + 1) / 3;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Column(
        children: [
          SizedBox(
            height: 36,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    key: const Key('forgot_back_button'),
                    onPressed: _isSubmitting ? null : _handleBack,
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      size: 21,
                      color: AppColors.inkPrimary,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    tooltip: 'Kembali',
                  ),
                ),
                Text(
                  _stepTitles[_step],
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.24,
                    color: AppColors.inkPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 4,
              width: double.infinity,
              color: AppColors.borderSubtle,
              child: LayoutBuilder(
                builder: (context, constraints) => Align(
                  alignment: Alignment.centerLeft,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    width: constraints.maxWidth * progress,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    if (_errorMessage == null) return const SizedBox.shrink();
    return Container(
      key: const Key('forgot_error_banner'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.dangerLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: AppColors.danger,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage!,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrimaryButton({
    required Key key,
    required String label,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      height: 48,
      child: ElevatedButton(
        key: key,
        onPressed: _isSubmitting ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.inkPrimary,
          disabledBackgroundColor: AppColors.inkPrimary.withValues(alpha: 0.55),
          foregroundColor: AppColors.canvas,
          elevation: 0,
          minimumSize: const Size(double.infinity, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: _isSubmitting
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: AppColors.canvas,
                ),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
      ),
    );
  }

  Widget _buildOtpBoxes() {
    final code = _otpController.text;
    final hasFocus = _otpFocusNode.hasFocus;
    final activeIndex = code.length.clamp(0, 5);

    return GestureDetector(
      onTap: () {
        if (!_isSubmitting) {
          _otpFocusNode.requestFocus();
        }
      },
      child: SizedBox(
        height: 54,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Single real TextField preserves native 6-digit autofill, paste, and backspace.
            Positioned.fill(
              child: Opacity(
                opacity: 0.01,
                child: TextField(
                  key: const Key('forgot_otp_field'),
                  controller: _otpController,
                  focusNode: _otpFocusNode,
                  enabled: !_isSubmitting,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textInputAction: TextInputAction.done,
                  enableInteractiveSelection: false,
                  showCursor: false,
                  decoration: const InputDecoration(
                    counterText: '',
                    border: InputBorder.none,
                  ),
                  onChanged: (_) {
                    setState(() {
                      if (_errorMessage != null) _errorMessage = null;
                    });
                  },
                  onSubmitted: (_) => _submitOtp(),
                ),
              ),
            ),
            IgnorePointer(
              child: Row(
                children: List.generate(6, (index) {
                  final char = index < code.length ? code[index] : '';
                  final isFilled = char.isNotEmpty;
                  final isFocusedCell = hasFocus && index == activeIndex;
                  final isHighlighted = isFilled || isFocusedCell;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: index < 5 ? 8 : 0),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isHighlighted
                              ? AppColors.canvas
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isHighlighted
                                ? AppColors.accent
                                : AppColors.hairlineBorder,
                            width: 1.5,
                          ),
                        ),
                        child: Text(
                          char,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmailStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Atur Ulang\nKata Sandi',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            height: 1.22,
            letterSpacing: -0.7,
            color: AppColors.inkPrimary,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Masukkan alamat email terdaftar untuk menerima kode OTP 6 digit.',
          style: TextStyle(
            fontSize: 14.5,
            height: 1.5,
            color: AppColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 18),
        airyFieldLabel('Email'),
        const SizedBox(height: 6),
        TextField(
          key: const Key('forgot_email_field'),
          controller: _emailController,
          enabled: !_isSubmitting,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_errorMessage != null) setState(() => _errorMessage = null);
          },
          onSubmitted: (_) => _submitEmail(),
          style: const TextStyle(
            fontSize: 14.5,
            color: AppColors.inkPrimary,
            fontWeight: FontWeight.w500,
          ),
          decoration: _forgotInputDecoration(
            hintText: 'nama@usaha.com',
            prefixIcon: const Icon(
              Icons.alternate_email_rounded,
              size: 20,
              color: AppColors.inkMuted,
            ),
          ),
        ),
        const SizedBox(height: 22),
        _buildPrimaryButton(
          key: const Key('forgot_send_otp_button'),
          label: 'Kirim Kode OTP',
          onPressed: _submitEmail,
        ),
      ],
    );
  }

  Widget _buildOtpStep() {
    final canResend = _cooldownRemaining == 0 && !_isSubmitting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Masukkan\nKode Verifikasi',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            height: 1.22,
            letterSpacing: -0.7,
            color: AppColors.inkPrimary,
          ),
        ),
        const SizedBox(height: 20),
        _buildOtpBoxes(),
        const SizedBox(height: 18),
        Text(
          _formatCountdown(_cooldownRemaining),
          key: const Key('forgot_otp_timer'),
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.accent,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 18),
        Text.rich(
          TextSpan(
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: AppColors.inkSecondary,
            ),
            children: [
              const TextSpan(
                text: 'Jika email ',
              ),
              TextSpan(
                text: _submittedEmail,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkPrimary,
                ),
              ),
              const TextSpan(
                text:
                    ' terdaftar dengan kata sandi, kode verifikasi telah dikirim. '
                    'Periksa inbox atau folder Spam, pastikan alamat email tidak salah ketik, '
                    'atau gunakan Masuk dengan Google jika akun Anda tertaut Google. ',
              ),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: InkWell(
                  key: const Key('forgot_edit_email_button'),
                  onTap: _backToEditEmail,
                  child: const Text(
                    'Ubah email',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accent,
                      decoration: TextDecoration.underline,
                      decorationColor: AppColors.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('forgot_resend_otp_button'),
            onPressed: canResend ? () => _submitEmail(isResend: true) : null,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              _cooldownRemaining > 0
                  ? 'Belum menerima kode? Kirim ulang (${_cooldownRemaining}d)'
                  : 'Belum menerima kode? Kirim ulang',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: canResend ? AppColors.accent : AppColors.inkMuted,
                decoration: canResend
                    ? TextDecoration.underline
                    : TextDecoration.none,
                decorationColor: AppColors.accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        _buildPrimaryButton(
          key: const Key('forgot_verify_otp_button'),
          label: 'Verifikasi Kode',
          onPressed: _submitOtp,
        ),
      ],
    );
  }

  Widget _buildPasswordStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Buat Kata\nSandi Baru',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            height: 1.22,
            letterSpacing: -0.7,
            color: AppColors.inkPrimary,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Gunakan minimal 8 karakter yang sulit ditebak. Semua sesi login sebelumnya akan otomatis keluar.',
          style: TextStyle(
            fontSize: 14.5,
            height: 1.5,
            color: AppColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 18),
        airyFieldLabel('Kata Sandi Baru'),
        const SizedBox(height: 6),
        TextField(
          key: const Key('forgot_new_password_field'),
          controller: _newPasswordController,
          enabled: !_isSubmitting,
          obscureText: _obscureNewPassword,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            if (_errorMessage != null) setState(() => _errorMessage = null);
          },
          style: const TextStyle(
            fontSize: 14.5,
            color: AppColors.inkPrimary,
            fontWeight: FontWeight.w500,
          ),
          decoration: _forgotInputDecoration(
            hintText: 'Minimal 8 karakter',
            prefixIcon: const Icon(
              Icons.lock_outline_rounded,
              size: 20,
              color: AppColors.inkMuted,
            ),
            suffixIcon: IconButton(
              key: const Key('forgot_new_password_visibility'),
              icon: Icon(
                _obscureNewPassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
                color: AppColors.inkMuted,
              ),
              onPressed: () =>
                  setState(() => _obscureNewPassword = !_obscureNewPassword),
            ),
          ),
        ),
        const SizedBox(height: 18),
        airyFieldLabel('Konfirmasi Kata Sandi'),
        const SizedBox(height: 6),
        TextField(
          key: const Key('forgot_confirm_password_field'),
          controller: _confirmPasswordController,
          enabled: !_isSubmitting,
          obscureText: _obscureConfirmPassword,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_errorMessage != null) setState(() => _errorMessage = null);
          },
          onSubmitted: (_) => _submitNewPassword(),
          style: const TextStyle(
            fontSize: 14.5,
            color: AppColors.inkPrimary,
            fontWeight: FontWeight.w500,
          ),
          decoration: _forgotInputDecoration(
            hintText: 'Ulangi kata sandi baru',
            prefixIcon: const Icon(
              Icons.lock_outline_rounded,
              size: 20,
              color: AppColors.inkMuted,
            ),
            suffixIcon: IconButton(
              key: const Key('forgot_confirm_password_visibility'),
              icon: Icon(
                _obscureConfirmPassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
                color: AppColors.inkMuted,
              ),
              onPressed: () => setState(
                () => _obscureConfirmPassword = !_obscureConfirmPassword,
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        _buildPrimaryButton(
          key: const Key('forgot_save_password_button'),
          label: 'Simpan Sandi Baru',
          onPressed: _submitNewPassword,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) {
          _handleBack();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: AppColors.canvas,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  children: [
                    _buildTopHeader(),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildErrorBanner(),
                            if (_step == 0)
                              _buildEmailStep()
                            else if (_step == 1)
                              _buildOtpStep()
                            else
                              _buildPasswordStep(),
                          ],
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
  }
}
