import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../providers/onboarding_provider.dart';

class IntroSlideData {
  final String imageAsset;
  final String label;
  final String title;
  final String description;

  const IntroSlideData({
    required this.imageAsset,
    required this.label,
    required this.title,
    required this.description,
  });
}

class IntroOnboardingScreen extends ConsumerStatefulWidget {
  static const List<IntroSlideData> slides = [
    IntroSlideData(
      imageAsset: 'assets/onboarding/slide_1_katalog.png',
      label: 'Katalog Mandiri',
      title: 'Biar Customer Cek Unit Kosong Sendiri',
      description:
          'Bagikan 1 link di bio TikTok, IG, atau WA. Customer lihat unit ready, harga, dan syarat sewa tanpa perlu tanya berulang.',
    ),
    IntroSlideData(
      imageAsset: 'assets/onboarding/slide_2_jadwal.png',
      label: 'Anti Bentrok',
      title: 'Jadwal Rapi, Bebas Double Booking',
      description:
          'Unit yang dibooking otomatis terkunci. Pantau mana unit kosong, sedang disewa, dan telat kembali dalam satu layar.',
    ),
    IntroSlideData(
      imageAsset: 'assets/onboarding/slide_3_keamanan.png',
      label: 'Keamanan Aset',
      title: 'Aset Lebih Aman dengan Data & Blacklist',
      description:
          'Simpan foto KTP, jaminan, dan riwayat tiap penyewa. Tandai penyewa bermasalah agar langsung terdeteksi saat sewa lagi.',
    ),
    IntroSlideData(
      imageAsset: 'assets/onboarding/slide_4_struk.png',
      label: 'Struk & Omzet',
      title: 'Nota Instan ke WA & Denda Otomatis',
      description:
          'Denda keterlambatan terhitung otomatis, kirim struk rapi langsung ke WhatsApp penyewa, dan pantau omzet tanpa rekap manual.',
    ),
  ];

  final VoidCallback? onCompleted;

  const IntroOnboardingScreen({super.key, this.onCompleted});

  @override
  ConsumerState<IntroOnboardingScreen> createState() =>
      _IntroOnboardingScreenState();
}

class _IntroOnboardingScreenState extends ConsumerState<IntroOnboardingScreen> {
  static const List<IntroSlideData> _slides = IntroOnboardingScreen.slides;

  final _pageController = PageController();
  int _currentSlide = 0;
  bool _isFinishing = false;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToSlide(int index) {
    final target = index.clamp(0, _slides.length - 1);
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _finishIntro() async {
    if (_isFinishing) return;
    setState(() => _isFinishing = true);
    await ref.read(introOnboardingProvider.notifier).markSeen();
    if (!mounted) return;
    widget.onCompleted?.call();
    if (mounted) {
      setState(() => _isFinishing = false);
    }
  }

  Widget _buildDots() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(_slides.length, (index) {
          final isActive = index == _currentSlide;
          return GestureDetector(
            key: Key('intro_dot_$index'),
            onTap: () => _goToSlide(index),
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 2),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: isActive ? 16 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: isActive ? AppColors.accent : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildSlide(IntroSlideData slide) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxImageHeight = (constraints.maxHeight * 0.44).clamp(
          160.0,
          310.0,
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 40).clamp(0.0, double.infinity),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxImageHeight),
                    child: Image.asset(
                      slide.imageAsset,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 160,
                        child: Icon(
                          Icons.storefront_outlined,
                          size: 64,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Center(child: _buildDots()),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        slide.label,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.24,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        slide.title,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                          letterSpacing: -0.65,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        slide.description,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.55,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomBar() {
    final isLast = _currentSlide == _slides.length - 1;
    if (!isLast) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              key: const Key('intro_skip_button'),
              onPressed: _isFinishing ? null : _finishIntro,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.inkMuted,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Lewati',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            SizedBox(
              width: 52,
              height: 52,
              child: ElevatedButton(
                key: const Key('intro_next_button'),
                onPressed: _isFinishing
                    ? null
                    : () => _goToSlide(_currentSlide + 1),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.inkPrimary,
                  foregroundColor: AppColors.canvas,
                  elevation: 0,
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                ),
                child: const Icon(Icons.arrow_forward_rounded, size: 22),
              ),
            ),
          ],
        ),
      );
    }

    // shortcut: Slide 4 routes both CTAs to LoginScreen so Google Sign-In +
    // ApiException diagnostics live in one place; extract shared helper if
    // direct Google sign-in from Slide 4 is ever needed.
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 48,
            child: ElevatedButton(
              key: const Key('intro_google_cta_button'),
              onPressed: _isFinishing ? null : _finishIntro,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.inkPrimary,
                foregroundColor: AppColors.canvas,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: AppColors.canvas,
                    child: Text(
                      'G',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.accent,
                        height: 1,
                      ),
                    ),
                  ),
                  SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Masuk dengan Google',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              key: const Key('intro_email_cta_button'),
              onPressed: _isFinishing ? null : _finishIntro,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.inkMuted,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Atau masuk dengan Email',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Column(
                children: [
                  Expanded(
                    child: PageView.builder(
                      key: const Key('intro_onboarding_pageview'),
                      controller: _pageController,
                      itemCount: _slides.length,
                      onPageChanged: (index) =>
                          setState(() => _currentSlide = index),
                      itemBuilder: (context, index) =>
                          _buildSlide(_slides[index]),
                    ),
                  ),
                  _buildBottomBar(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
