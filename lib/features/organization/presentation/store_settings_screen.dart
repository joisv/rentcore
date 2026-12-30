import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/providers/app_config_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/catalog_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/string_formatter.dart';
import '../../../core/widgets/spotlight_tour_overlay.dart';
import '../../../shared/widgets/business_selector_sheet.dart';
import '../../../shared/widgets/rentcore_app_bar.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../auth/presentation/user_profile_screen.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';
import '../../customers/presentation/customer_directory_screen.dart';
import '../../help/presentation/help_support_screen.dart';
import '../../printer/providers/printer_provider.dart';
import '../../printer/presentation/printer_settings_screen.dart';
import '../../trash/presentation/trash_screen.dart';
import '../../vouchers/presentation/voucher_screen.dart';
import 'booking_rules_settings_screen.dart';
import 'collateral_settings_screen.dart';
import 'manage_organization_screen.dart';
import 'payment_method_settings_screen.dart';
import 'shift_schedule_screen.dart';
import 'store_profile_screen.dart';
import 'web_catalog_settings_screen.dart';

part 'widgets/settings_hub_screens.dart';
part 'widgets/store_policy_sheets.dart';

class StoreSettingsScreen extends ConsumerStatefulWidget {
  const StoreSettingsScreen({super.key});

  static Future<void> showLateFeePolicySheet(
    BuildContext context, {
    required int businessId,
    required Map<String, dynamic>? business,
    required bool isOwnerOrAdmin,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) => _LateFeePolicyBottomSheet(
        businessId: businessId,
        business: business,
        isOwnerOrAdmin: isOwnerOrAdmin,
      ),
    );
  }

  @override
  ConsumerState<StoreSettingsScreen> createState() =>
      _StoreSettingsScreenState();
}

class _StoreSettingsScreenState extends ConsumerState<StoreSettingsScreen> {
  String _selectedSplitPane = 'store_profile';
  int _splitNavResetTick = 0;

  void _confirmLogout(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
        ),
        title: const Row(
          children: [
            Icon(Icons.logout_rounded, color: AppColors.danger, size: 22),
            SizedBox(width: 8),
            Text(
              'Keluar Akun',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ],
        ),
        content: const Text(
          'Apakah Anda yakin ingin keluar dari akun ini? Sesi Anda pada perangkat ini akan diakhiri.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.45,
            color: AppColors.inkSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Batal',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.inkMuted,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              final authNotifier = ref.read(authProvider.notifier);
              Navigator.pop(ctx);
              await authNotifier.logout();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
              elevation: 0,
            ),
            child: const Text(
              'Keluar',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _replayHomeTour(
    BuildContext hostContext, {
    TransitionRoute<dynamic>? routeToWait,
  }) async {
    await HomeSpotlightTour.resetCompletion();
    HomeSpotlightTour.onSwitchToHomeTab?.call(0);
    if (routeToWait != null) {
      await routeToWait.completed;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (hostContext.mounted) HomeSpotlightTour.show(hostContext);
    });
  }

  void _openSettingsDestination(
    BuildContext context, {
    required String paneId,
    required WidgetBuilder pageBuilder,
  }) {
    if (context.isSplit) {
      setState(() {
        if (_selectedSplitPane == paneId) {
          _splitNavResetTick++;
        } else {
          _selectedSplitPane = paneId;
        }
      });
    } else {
      Navigator.push(context, MaterialPageRoute(builder: pageBuilder));
    }
  }

  Widget _buildSplitDetailPane({
    required BusinessState bState,
    required bool isOwnerOrAdmin,
    required String activeBusinessDisplayName,
  }) {
    final Widget pane;
    switch (_selectedSplitPane) {
      case 'user_profile':
        pane = const UserProfileScreen();
      case 'payment_methods':
        pane = const PaymentMethodSettingsScreen();
      case 'rental_rules':
        pane = _RentalRulesHubScreen(isOwnerOrAdmin: isOwnerOrAdmin);
      case 'manage_org':
        final bizId = bState.activeBusinessId;
        pane = (bizId != null && isOwnerOrAdmin)
            ? ManageOrganizationScreen(
                businessId: bizId,
                businessName: activeBusinessDisplayName,
              )
            : const _StoreProfileCatalogHubScreen();
      case 'printer':
        pane = const PrinterSettingsScreen();
      case 'customers_promo_data':
        pane = _CustomerPromoDataHubScreen(isOwnerOrAdmin: isOwnerOrAdmin);
      case 'help_support':
        pane = HelpSupportScreen(
          onReplayHomeTour: () => _replayHomeTour(context),
        );
      case 'store_profile':
      default:
        pane = const _StoreProfileCatalogHubScreen();
    }
    return KeyedSubtree(
      key: ValueKey('${_selectedSplitPane}_${bState.activeBusinessId}'),
      child: pane,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSplit = context.isSplit;
    final authState = ref.watch(authProvider);
    final user = authState.user;
    final bState = ref.watch(businessProvider);
    final printerState = ref.watch(printerProvider);

    final isSuperAdmin =
        user?['is_platform_admin'] == true || user?['role'] == 'super_admin';
    final currentBiz = bState.currentBusiness;
    final userRole =
        currentBiz?['role']?.toString().toLowerCase() ??
        user?['role']?.toString().toLowerCase() ??
        '';
    final isOwnerOrAdmin =
        userRole == 'owner' || userRole == 'admin' || isSuperAdmin;
    final catalogSubtitle = bState.isCatalogEnabled && bState.catalogUrl != null
        ? 'Katalog aktif • ${CatalogHelper.displayUrlWithoutScheme(bState.catalogUrl!)}'
        : 'Profil usaha & katalog online';

    final userName = user?['name']?.toString() ?? 'Pengguna';
    final userEmail = user?['email']?.toString() ?? '-';
    final roleDisplay = _formatRoleLabel(userRole);
    final resolvedStore = bState.resolvedStoreName;
    final resolvedBranch = bState.resolvedBranchName;
    final hasMultiBranches = bState.hasMultipleBranches;
    final activeBranchLabel = bState.isConsolidated && hasMultiBranches
        ? 'Semua Cabang'
        : resolvedBranch;
    final storeName = resolvedStore.isEmpty
        ? 'Belum ada usaha terpilih'
        : (activeBranchLabel.isNotEmpty
              ? '$resolvedStore • $activeBranchLabel'
              : resolvedStore);
    final activeBusinessDisplayName = resolvedStore.isNotEmpty
        ? resolvedStore
        : 'Usaha Rental';

    final connectedPrinterName =
        printerState.connectedDevice?.name.trim() ?? '';
    final printerSubtitle =
        printerState.isPairedOrConnected && connectedPrinterName.isNotEmpty
        ? 'Terhubung: $connectedPrinterName'
        : 'Koneksi Bluetooth ESC/POS';
    final appVersion = ref.watch(
      appConfigProvider.select((s) => s.installedVersion),
    );

    final isAccountSelected = isSplit && _selectedSplitPane == 'user_profile';
    final masterMenuList = ListView(
      key: const Key('settings_screen_list'),
      padding: isSplit
          ? const EdgeInsets.fromLTRB(18, 18, 16, 24)
          : const EdgeInsets.only(top: 4, bottom: 20),
      children: [
        if (isSplit) ...[
          Padding(
            padding: const EdgeInsets.only(left: 2, right: 2, bottom: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Pengaturan',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.4,
                    color: AppColors.inkPrimary,
                  ),
                ),
                Container(
                  key: const Key('settings_tablet_version_tag'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.hairlineBorder),
                  ),
                  child: Text(
                    'v$appVersion',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        // Compact Top Account & Active Store Header
        InkWell(
          key: const Key('settings_account_header'),
          borderRadius: isSplit ? BorderRadius.circular(12) : BorderRadius.zero,
          onTap: () => _openSettingsDestination(
            context,
            paneId: 'user_profile',
            pageBuilder: (_) => const UserProfileScreen(),
          ),
          child: Container(
            decoration: isSplit
                ? BoxDecoration(
                    color: isAccountSelected
                        ? AppColors.accentSoft
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isAccountSelected
                          ? AppColors.accentBorder
                          : AppColors.hairlineBorder,
                    ),
                  )
                : null,
            padding: isSplit
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
                : const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: isSplit ? 38 : 46,
                  height: isSplit ? 38 : 46,
                  decoration: const BoxDecoration(
                    color: AppColors.inkPrimary,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    StringFormatters.initials(userName),
                    style: TextStyle(
                      color: AppColors.canvas,
                      fontSize: isSplit ? 13 : 16,
                      fontWeight: isSplit ? FontWeight.w600 : FontWeight.w700,
                    ),
                  ),
                ),
                SizedBox(width: isSplit ? 10 : 14),
                Expanded(
                  child: isSplit
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              roleDisplay.isNotEmpty
                                  ? '$userName • $roleDisplay'
                                  : userName,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 1),
                            Text(
                              storeName,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.inkMuted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              userName,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.inkPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              roleDisplay.isNotEmpty
                                  ? '$userEmail • $roleDisplay'
                                  : userEmail,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.inkMuted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(
                                  Icons.storefront_outlined,
                                  size: 13.5,
                                  color: AppColors.inkSecondary,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    storeName,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.inkSecondary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                ),
                const SizedBox(width: 8),
                if (hasMultiBranches) ...[
                  OutlinedButton(
                    key: const Key('footer_switch_business_button'),
                    onPressed: () => BusinessSelectorSheet.show(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.inkPrimary,
                      backgroundColor: AppColors.canvas,
                      side: const BorderSide(color: AppColors.hairlineBorder),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text(
                      'Ganti',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Icon(
                  Icons.chevron_right_rounded,
                  size: isSplit ? 16 : 18,
                  color: AppColors.inkMuted,
                ),
              ],
            ),
          ),
        ),
        if (!isSplit) _buildSectionDivider(),

        // SECTION 1: TOKO & OPERASIONAL (4 items; 3 for staff)
        _buildGroupHeader('TOKO & OPERASIONAL', isSplit: isSplit),
        _buildMenuRow(
          key: const Key('menu_store_profile_catalog'),
          icon: Icons.storefront_outlined,
          title: 'Profil Usaha & Katalog',
          subtitle: catalogSubtitle,
          rightCaption: isOwnerOrAdmin ? null : 'Lihat saja',
          selected: isSplit && _selectedSplitPane == 'store_profile',
          isSplit: isSplit,
          onTap: () => _openSettingsDestination(
            context,
            paneId: 'store_profile',
            pageBuilder: (_) => const _StoreProfileCatalogHubScreen(),
          ),
        ),
        if (!isSplit) _buildRowDivider(),
        _buildMenuRow(
          key: const Key('menu_payment_methods'),
          icon: Icons.payments_outlined,
          title: 'Metode Pembayaran',
          subtitle: 'QRIS, Tunai, Bank & E-Wallet',
          rightCaption: isOwnerOrAdmin ? null : 'Lihat saja',
          selected: isSplit && _selectedSplitPane == 'payment_methods',
          isSplit: isSplit,
          onTap: () => _openSettingsDestination(
            context,
            paneId: 'payment_methods',
            pageBuilder: (_) => const PaymentMethodSettingsScreen(),
          ),
        ),
        if (!isSplit) _buildRowDivider(),
        _buildMenuRow(
          key: const Key('menu_rental_rules'),
          icon: Icons.tune_rounded,
          title: 'Aturan Sewa',
          subtitle: 'Booking, denda, jaminan & shift',
          rightCaption: isOwnerOrAdmin ? null : 'Lihat saja',
          selected: isSplit && _selectedSplitPane == 'rental_rules',
          isSplit: isSplit,
          onTap: () => _openSettingsDestination(
            context,
            paneId: 'rental_rules',
            pageBuilder: (_) =>
                _RentalRulesHubScreen(isOwnerOrAdmin: isOwnerOrAdmin),
          ),
        ),
        if (isOwnerOrAdmin) ...[
          if (!isSplit) _buildRowDivider(),
          _buildMenuRow(
            key: const Key('menu_manage_org'),
            icon: Icons.group_outlined,
            title: 'Kelola Tim & Staf',
            selected: isSplit && _selectedSplitPane == 'manage_org',
            isSplit: isSplit,
            onTap: () {
              final bizId = bState.activeBusinessId;
              if (bizId != null) {
                _openSettingsDestination(
                  context,
                  paneId: 'manage_org',
                  pageBuilder: (_) => ManageOrganizationScreen(
                    businessId: bizId,
                    businessName: activeBusinessDisplayName,
                  ),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Pilih bisnis rental terlebih dahulu.'),
                    backgroundColor: AppColors.danger,
                  ),
                );
              }
            },
          ),
        ],
        if (!isSplit) _buildSectionDivider(),

        // SECTION 2: PERANGKAT, DATA & AKUN (4 items)
        _buildGroupHeader('PERANGKAT, DATA & AKUN', isSplit: isSplit),
        _buildMenuRow(
          key: const Key('menu_printer_settings'),
          icon: Icons.print_outlined,
          title: 'Printer Thermal',
          subtitle: printerSubtitle,
          selected: isSplit && _selectedSplitPane == 'printer',
          isSplit: isSplit,
          onTap: () => _openSettingsDestination(
            context,
            paneId: 'printer',
            pageBuilder: (_) => const PrinterSettingsScreen(),
          ),
        ),
        if (!isSplit) _buildRowDivider(),
        _buildMenuRow(
          key: const Key('menu_customers_promo_data'),
          icon: Icons.people_alt_outlined,
          title: 'Pelanggan, Promo & Data',
          subtitle: isOwnerOrAdmin
              ? 'Pelanggan, voucher & sampah'
              : 'Pelanggan & voucher',
          selected: isSplit && _selectedSplitPane == 'customers_promo_data',
          isSplit: isSplit,
          onTap: () => _openSettingsDestination(
            context,
            paneId: 'customers_promo_data',
            pageBuilder: (_) =>
                _CustomerPromoDataHubScreen(isOwnerOrAdmin: isOwnerOrAdmin),
          ),
        ),
        if (!isSplit) _buildRowDivider(),
        _buildMenuRow(
          key: const Key('menu_help_support'),
          icon: Icons.support_agent_rounded,
          title: 'Bantuan & Panduan',
          subtitle: 'FAQ, tur aplikasi & kebijakan privasi',
          selected: isSplit && _selectedSplitPane == 'help_support',
          isSplit: isSplit,
          onTap: () {
            if (isSplit) {
              setState(() {
                if (_selectedSplitPane == 'help_support') {
                  _splitNavResetTick++;
                } else {
                  _selectedSplitPane = 'help_support';
                }
              });
            } else {
              late final MaterialPageRoute<void> route;
              route = MaterialPageRoute<void>(
                builder: (_) => HelpSupportScreen(
                  onReplayHomeTour: () =>
                      _replayHomeTour(context, routeToWait: route),
                ),
              );
              Navigator.push(context, route);
            }
          },
        ),
        if (!isSplit) _buildRowDivider(),
        _buildMenuRow(
          key: const Key('footer_logout_button'),
          icon: Icons.logout_rounded,
          title: 'Keluar Akun',
          iconColor: AppColors.danger,
          titleColor: AppColors.danger,
          showChevron: false,
          isSplit: isSplit,
          onTap: () => _confirmLogout(context, ref),
        ),
        if (!isSplit) ...[
          _buildSectionDivider(),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'SewaKasir • Versi $appVersion',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.inkMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ],
    );

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: isSplit
          ? null
          : AppBar(
              backgroundColor: AppColors.canvas,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              centerTitle: false,
              titleSpacing: 20,
              title: const Text(
                'Pengaturan',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: AppColors.inkPrimary,
                ),
              ),
            ),
      body: isSplit
          ? Row(
              key: const Key('settings_tablet_split_view'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 350,
                  child: SafeArea(bottom: false, child: masterMenuList),
                ),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: AppColors.hairlineBorder,
                ),
                Expanded(
                  child: ResponsiveNavigationScope(
                    hasBottomDock: false,
                    isSplitDetail: true,
                    // Dedicated right-pane Navigator keeps the left Settings rail
                    // visible when pushing submenu destinations on tablet.
                    child: Navigator(
                      key: ValueKey(
                        'settings_detail_nav_${_selectedSplitPane}_${bState.activeBusinessId}_$_splitNavResetTick',
                      ),
                      onGenerateRoute: (_) => MaterialPageRoute<void>(
                        builder: (_) => _buildSplitDetailPane(
                          bState: bState,
                          isOwnerOrAdmin: isOwnerOrAdmin,
                          activeBusinessDisplayName: activeBusinessDisplayName,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : masterMenuList,
    );
  }

  Widget _buildGroupHeader(String title, {bool isSplit = false}) {
    return Padding(
      padding: isSplit
          ? const EdgeInsets.fromLTRB(8, 14, 8, 4)
          : const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: isSplit ? 10.5 : 12,
          fontWeight: FontWeight.w600,
          color: AppColors.inkMuted,
          letterSpacing: isSplit ? 0.5 : 0.4,
        ),
      ),
    );
  }

  Widget _buildMenuRow({
    Key? key,
    required IconData icon,
    required String title,
    String? subtitle,
    String? rightCaption,
    required VoidCallback onTap,
    Color? iconColor,
    Color? titleColor,
    bool showChevron = true,
    bool selected = false,
    bool isSplit = false,
  }) {
    final effectiveIconColor =
        iconColor ??
        (isSplit
            ? (selected ? AppColors.accent : AppColors.inkSecondary)
            : AppColors.inkPrimary);
    final effectiveTitleColor =
        titleColor ??
        (isSplit && selected ? AppColors.accent : AppColors.inkPrimary);
    final effectiveSubtitleColor = isSplit && selected
        ? AppColors.accentPressed
        : AppColors.inkMuted;

    return Padding(
      padding: isSplit ? const EdgeInsets.only(bottom: 4) : EdgeInsets.zero,
      child: InkWell(
        key: key,
        borderRadius: isSplit ? BorderRadius.circular(10) : BorderRadius.zero,
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: selected
                ? (isSplit ? AppColors.accentSoft : AppColors.surface)
                : Colors.transparent,
            borderRadius: isSplit ? BorderRadius.circular(10) : null,
          ),
          padding: isSplit
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 9)
              : const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              SizedBox(
                width: isSplit ? 20 : 28,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(
                    icon,
                    color: effectiveIconColor,
                    size: isSplit ? 19 : 22,
                  ),
                ),
              ),
              SizedBox(width: isSplit ? 10 : 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: isSplit ? 13.5 : 15,
                        fontWeight: isSplit && selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: effectiveTitleColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null && subtitle.isNotEmpty) ...[
                      SizedBox(height: isSplit ? 1 : 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: isSplit ? 11 : 12.5,
                          color: effectiveSubtitleColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (rightCaption != null && rightCaption.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  rightCaption,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.inkMuted,
                  ),
                ),
              ],
              if (showChevron && !isSplit) ...[
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppColors.inkMuted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRowDivider() {
    return const Divider(
      height: 1,
      thickness: 1,
      indent: 62,
      endIndent: 20,
      color: AppColors.borderSubtle,
    );
  }

  Widget _buildSectionDivider() {
    return const Divider(
      height: 1,
      thickness: 1,
      color: AppColors.hairlineBorder,
    );
  }

  String _formatRoleLabel(String role) {
    switch (role) {
      case 'owner':
        return 'Owner';
      case 'admin':
      case 'affiliate_admin':
        return 'Admin';
      case 'cashier':
        return 'Kasir';
      case 'staff':
        return 'Staff';
      case 'super_admin':
        return 'Super Admin';
      default:
        if (role.isEmpty) return '';
        return role[0].toUpperCase() + role.substring(1);
    }
  }
}


