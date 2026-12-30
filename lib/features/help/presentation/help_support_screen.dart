import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/providers/app_config_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/legal_links.dart';
import '../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../shared/widgets/airy_settings_widgets.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';
import '../../onboarding/presentation/feature_walkthrough_screen.dart';
import '../data/help_content.dart';

class HelpSupportScreen extends ConsumerStatefulWidget {
  final VoidCallback? onReplayHomeTour;

  const HelpSupportScreen({super.key, this.onReplayHomeTour});

  @override
  ConsumerState<HelpSupportScreen> createState() => _HelpSupportScreenState();
}

class _HelpSupportScreenState extends ConsumerState<HelpSupportScreen> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _roleLabel(BusinessState business, Map<String, dynamic>? user) {
    if (user?['is_platform_admin'] == true || user?['role'] == 'super_admin') {
      return 'Super Admin';
    }
    switch (business.currentUserRole) {
      case 'owner':
        return 'Owner';
      case 'admin':
      case 'affiliate_admin':
        return 'Admin';
      case 'staff':
        return 'Staf';
      default:
        return 'Kasir';
    }
  }

  String _businessLabel(BusinessState business) {
    final name = business.resolvedStoreName.isEmpty
        ? '-'
        : business.resolvedStoreName;
    final id = business.activeBusinessId;
    return id == null ? name : '$name (ID: $id)';
  }

  String _branchLabel(BusinessState business) {
    if (business.activeBusinessId != null && business.activeBranchId == null) {
      return 'Semua Cabang';
    }
    final name = business.resolvedBranchName.isEmpty
        ? '-'
        : business.resolvedBranchName;
    final id = business.activeBranchId;
    return id == null ? name : '$name (ID: $id)';
  }

  String _diagnosticText({
    required String businessLabel,
    required String branchLabel,
    required String role,
    required String version,
  }) {
    return 'Info Diagnostik SewaKasir\n'
        'Usaha: $businessLabel\n'
        'Cabang: $branchLabel\n'
        'Peran: $role\n'
        'Versi Aplikasi: ${version.isEmpty ? '-' : version}';
  }

  String _roleHint(String role) {
    switch (role) {
      case 'Owner':
        return 'Panduan Owner: pengaturan tim, cabang, kebijakan denda, dan laporan gabungan.';
      case 'Admin':
        return 'Panduan Admin: operasional cabang yang ditugaskan serta persetujuan unit dan pengeluaran.';
      case 'Super Admin':
        return 'Panduan Super Admin: seluruh usaha dan cabang pada platform.';
      default:
        return 'Panduan Staf/Kasir: transaksi, shift kasir, dan pengembalian unit.';
    }
  }

  Future<void> _copyDiagnostics(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Info diagnostik disalin ke clipboard.'),
          backgroundColor: AppColors.inkPrimary,
        ),
      );
  }

  Future<void> _contactSupport(String diagnostics) async {
    final uri = Uri.parse(
      'https://wa.me/$supportWhatsAppNumber'
      '?text=${Uri.encodeComponent('Halo SewaKasir, saya butuh bantuan.\n\n$diagnostics')}',
    );
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!mounted || launched) return;

    await Clipboard.setData(ClipboardData(text: diagnostics));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'WhatsApp tidak tersedia. Info diagnostik sudah disalin, silakan kirim ke tim bantuan.',
          ),
          backgroundColor: AppColors.inkPrimary,
        ),
      );
  }

  void _openTopic(HelpCategory category, HelpTopic topic) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      builder: (_) => _HelpTopicSheet(category: category, topic: topic),
    );
  }

  @override
  Widget build(BuildContext context) {
    final business = ref.watch(businessProvider);
    final user = ref.watch(authProvider).user;
    final version = ref.watch(appConfigProvider).installedVersion;
    final role = _roleLabel(business, user);
    final diagnosticRows = <(String, String)>[
      ('Usaha', _businessLabel(business)),
      ('Cabang', _branchLabel(business)),
      ('Peran', role),
      ('Versi Aplikasi', version.isEmpty ? '-' : version),
    ];
    final diagnostics = _diagnosticText(
      businessLabel: diagnosticRows[0].$2,
      branchLabel: diagnosticRows[1].$2,
      role: role,
      version: version,
    );
    final isSearching = _query.trim().isNotEmpty;
    final results = searchHelpCategories(_query);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const RentCoreAppBar(title: 'Bantuan & Panduan'),
      bottomNavigationBar: airyStickyFooter(
        child: airyPrimaryCta(
          buttonKey: const Key('help_contact_support_button'),
          label: 'Hubungi Bantuan',
          icon: Icons.chat_bubble_outline_rounded,
          onPressed: () => _contactSupport(diagnostics),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: TextField(
                key: const Key('help_search_field'),
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkPrimary,
                ),
                decoration: airyInputDecoration(
                  hintText: 'Cari panduan, fitur, atau kendala...',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: AppColors.inkMuted,
                  ),
                  suffixIcon: isSearching
                      ? IconButton(
                          key: const Key('help_clear_search_button'),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.inkMuted,
                          ),
                        )
                      : null,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                key: const Key('help_topics_list'),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                children: [
                  _buildDiagnosticCard(diagnosticRows, diagnostics),
                  if (!isSearching) ...[
                    const SizedBox(height: 14),
                    _buildRoleHint(role),
                  ],
                  const SizedBox(height: 20),
                  if (results.isEmpty)
                    _buildEmptyState()
                  else
                    for (final category in results) ...[
                      _buildCategorySection(category),
                      const SizedBox(height: 20),
                    ],
                  if (!isSearching) ...[
                    _buildGuidesAndLegalSection(),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGuidesAndLegalSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'TUR APLIKASI & LEGAL',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: AppColors.inkMuted,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: AppColors.canvas,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.hairlineBorder),
          ),
          child: Column(
            children: [
              _buildActionRow(
                key: const Key('menu_home_spotlight_tour'),
                icon: Icons.touch_app_outlined,
                title: 'Panduan Interaktif Layar Utama',
                subtitle: 'Putar ulang sorotan fitur utama di beranda',
                onTap: () async {
                  if (widget.onReplayHomeTour != null) {
                    if (Navigator.canPop(context)) Navigator.pop(context);
                    widget.onReplayHomeTour!();
                    return;
                  }
                  await HomeSpotlightTour.resetCompletion();
                  HomeSpotlightTour.onSwitchToHomeTab?.call(0);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) HomeSpotlightTour.show(context);
                  });
                },
              ),
              const Divider(height: 1, color: AppColors.borderSubtle),
              _buildActionRow(
                key: const Key('menu_reset_all_screen_tours'),
                icon: Icons.replay_rounded,
                title: 'Putar Ulang Semua Panduan Layar',
                subtitle: 'Reset sorotan Beranda, Daftar Aset, Antrean, & Kasir',
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await ScreenTourManager.resetAllTours();
                  if (!mounted) return;
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Semua panduan layar berhasil direset dan siap ditampilkan kembali.',
                      ),
                      backgroundColor: AppColors.inkPrimary,
                    ),
                  );
                },
              ),
              const Divider(height: 1, color: AppColors.borderSubtle),
              _buildActionRow(
                key: const Key('menu_app_guide'),
                icon: Icons.help_outline_rounded,
                title: 'Panduan Aplikasi',
                subtitle: 'Lihat ulang alur operasional SewaKasir',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        const FeatureWalkthroughScreen(replayMode: true),
                  ),
                ),
              ),
              const Divider(height: 1, color: AppColors.borderSubtle),
              _buildActionRow(
                key: const Key('menu_privacy_policy'),
                icon: Icons.privacy_tip_outlined,
                title: 'Kebijakan Privasi',
                subtitle: 'Lihat kebijakan privasi SewaKasir',
                onTap: () => LegalLinks.openExternal(
                  context,
                  LegalLinks.privacyPolicyUri,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActionRow({
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.inkPrimary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiagnosticCard(List<(String, String)> rows, String diagnostics) {
    return Container(
      key: const Key('help_diagnostics_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(
                Icons.troubleshoot_rounded,
                size: 18,
                color: AppColors.accent,
              ),
              SizedBox(width: 8),
              Text(
                'Info Diagnostik',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final row in rows) _DiagnosticRow(label: row.$1, value: row.$2),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('help_copy_diagnostics_button'),
              style: OutlinedButton.styleFrom(
                backgroundColor: AppColors.canvas,
                foregroundColor: AppColors.inkPrimary,
                elevation: 0,
                side: const BorderSide(color: AppColors.hairlineBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                ),
              ),
              onPressed: () => _copyDiagnostics(diagnostics),
              icon: const Icon(Icons.copy_all_rounded, size: 16),
              label: const Text(
                'Salin Info Diagnostik',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleHint(String role) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.accentBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.verified_user_outlined,
            size: 16,
            color: AppColors.accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _roleHint(role),
              style: const TextStyle(
                fontSize: 12,
                height: 1.35,
                color: AppColors.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategorySection(HelpCategory category) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(category.icon, size: 18, color: AppColors.inkSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                category.title.toUpperCase(),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: AppColors.inkSecondary,
                ),
              ),
            ),
            Text(
              '${category.topics.length} panduan',
              style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (var index = 0; index < category.topics.length; index++) ...[
                if (index > 0)
                  const Divider(
                    height: 1,
                    thickness: 1,
                    indent: 16,
                    endIndent: 16,
                    color: AppColors.borderSubtle,
                  ),
                _buildTopicTile(category, category.topics[index]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopicTile(HelpCategory category, HelpTopic topic) {
    return InkWell(
      key: Key('help_topic_${topic.id}'),
      onTap: () => _openTopic(category, topic),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    topic.title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    topic.summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      key: const Key('help_empty_state'),
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            size: 40,
            color: AppColors.inkMuted,
          ),
          const SizedBox(height: 12),
          const Text(
            'Tidak ada panduan yang cocok',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.inkPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Coba kata kunci lain seperti "QRIS", "denda", atau "import".',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: AppColors.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  final String label;
  final String value;

  const _DiagnosticRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: AppColors.inkMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HelpTopicSheet extends StatelessWidget {
  final HelpCategory category;
  final HelpTopic topic;

  const _HelpTopicSheet({required this.category, required this.topic});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            key: const Key('help_topic_sheet'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.hairlineBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      category.icon,
                      size: 20,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          category.title.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                            color: AppColors.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          topic.title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                topic.body,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.55,
                  color: AppColors.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
