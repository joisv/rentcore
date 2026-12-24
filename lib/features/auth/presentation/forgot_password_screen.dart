import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_text_styles.dart';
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

  late final TextEditingController _emailController;
  final _otpController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  int _step = 0;
  String _submittedEmail = '';
  String? _resetToken;
  bool _isSubmitting = false;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  String? _errorMessage;
  String? _infoMessage;

  Timer? _cooldownTimer;
  int _cooldownRemaining = 0;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail.trim());
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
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
      final message = await repo.requestPasswordResetOtp(email);
      if (!mounted) return;
      setState(() {
        _submittedEmail = email;
        _emailController.text = email;
        _infoMessage = message;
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

  Widget _buildStepIndicator() {
    const labels = ['Email', 'OTP', 'Sandi Baru'];
    return Row(
      children: List.generate(labels.length, (index) {
        final isActive = index == _step;
        final isDone = index < _step;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index < labels.length - 1 ? 8 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isActive || isDone)
                        ? AppColors.accent
                        : AppColors.hairlineBorder,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${index + 1}. ${labels[index]}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    color: isActive
                        ? AppColors.accent
                        : (isDone ? AppColors.inkPrimary : AppColors.inkMuted),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildErrorBanner() {
    if (_errorMessage == null) return const SizedBox.shrink();
    return Container(
      key: const Key('forgot_error_banner'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.dangerLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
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
          backgroundColor: AppColors.accent,
          disabledBackgroundColor: AppColors.accent.withValues(alpha: 0.55),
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
                  fontWeight: FontWeight.w600,
                ),
              ),
      ),
    );
  }

  Widget _buildEmailStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Atur Ulang Kata Sandi',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.inkPrimary,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Masukkan alamat email terdaftar untuk menerima kode OTP 6 digit.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: AppColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 20),
        _buildErrorBanner(),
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
          decoration: airyInputDecoration(
            hintText: 'nama@usaha.com',
            enabled: !_isSubmitting,
            prefixIcon: const Icon(
              Icons.alternate_email_rounded,
              size: 20,
              color: AppColors.inkMuted,
            ),
          ),
        ),
        const SizedBox(height: 20),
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
          'Verifikasi Kode OTP',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.inkPrimary,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.accentBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _infoMessage ??
                    'Kode verifikasi 6 digit telah dikirim jika email terdaftar.',
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: AppColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Periksa kotak masuk (Inbox) dan folder Spam Anda. Kode berlaku selama 10 menit.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    _submittedEmail,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                  InkWell(
                    key: const Key('forgot_edit_email_button'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: _backToEditEmail,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(
                        'Ubah email',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _buildErrorBanner(),
        airyFieldLabel('Kode OTP 6 Digit'),
        const SizedBox(height: 6),
        TextField(
          key: const Key('forgot_otp_field'),
          controller: _otpController,
          enabled: !_isSubmitting,
          keyboardType: TextInputType.number,
          maxLength: 6,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_errorMessage != null) setState(() => _errorMessage = null);
          },
          onSubmitted: (_) => _submitOtp(),
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: 10,
            color: AppColors.inkPrimary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          decoration: airyInputDecoration(
            hintText: '000000',
            enabled: !_isSubmitting,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
          ).copyWith(counterText: ''),
        ),
        const SizedBox(height: 18),
        _buildPrimaryButton(
          key: const Key('forgot_verify_otp_button'),
          label: 'Verifikasi Kode',
          onPressed: _submitOtp,
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            key: const Key('forgot_resend_otp_button'),
            onPressed: canResend ? () => _submitEmail(isResend: true) : null,
            child: Text(
              _cooldownRemaining > 0
                  ? 'Kirim Ulang Kode (${_cooldownRemaining}d)'
                  : 'Kirim Ulang Kode',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: canResend ? AppColors.accent : AppColors.inkMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPasswordStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Buat Kata Sandi Baru',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.inkPrimary,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Gunakan minimal 8 karakter yang sulit ditebak. Semua sesi login sebelumnya akan otomatis keluar.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: AppColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 20),
        _buildErrorBanner(),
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
          decoration: airyInputDecoration(
            hintText: 'Minimal 8 karakter',
            enabled: !_isSubmitting,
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
        const SizedBox(height: 16),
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
          decoration: airyInputDecoration(
            hintText: 'Ulangi kata sandi baru',
            enabled: !_isSubmitting,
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
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          backgroundColor: AppColors.canvas,
          foregroundColor: AppColors.inkPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          title: const Text('Lupa Sandi', style: AppTextStyles.pageHeader),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildStepIndicator(),
                          const SizedBox(height: 24),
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
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
