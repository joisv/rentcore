part of '../store_settings_screen.dart';

class _SettingsSubmenuItem {
  final Key? key;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? rightCaption;
  final VoidCallback onTap;

  const _SettingsSubmenuItem({
    this.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.rightCaption,
    required this.onTap,
  });
}

class _SettingsListHub extends StatelessWidget {
  final String title;
  final String? description;
  final List<_SettingsSubmenuItem> items;

  const _SettingsListHub({
    required this.title,
    this.description,
    required this.items,
  });

  Widget _buildRow(_SettingsSubmenuItem item, {required bool isSplitDetail}) {
    return InkWell(
      key: item.key,
      onTap: item.onTap,
      child: Padding(
        padding: isSplitDetail
            ? const EdgeInsets.symmetric(horizontal: 18, vertical: 15)
            : const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            SizedBox(
              width: isSplitDetail ? 24 : 28,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Icon(
                  item.icon,
                  color: AppColors.inkPrimary,
                  size: isSplitDetail ? 20 : 22,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: AppColors.inkPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (item.subtitle != null && item.subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (item.rightCaption != null && item.rightCaption!.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                item.rightCaption!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkMuted,
                ),
              ),
            ],
            const SizedBox(width: 6),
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

  @override
  Widget build(BuildContext context) {
    final isSplitDetail = ResponsiveNavigationScope.isSplitDetailOf(context);
    if (isSplitDetail) {
      return Scaffold(
        backgroundColor: AppColors.surface,
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.only(bottom: 12),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: AppColors.hairlineBorder),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.3,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                        if (description != null && description!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            description!,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.inkMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    key: const Key('settings_hub_list_card'),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.hairlineBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < items.length; i++) ...[
                          if (i > 0)
                            const Divider(
                              height: 1,
                              thickness: 1,
                              color: AppColors.borderSubtle,
                            ),
                          _buildRow(items[i], isSplitDetail: true),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: RentCoreAppBar(
        title: title,
        backgroundColor: AppColors.canvas,
        showBottomBorder: true,
      ),
      body: ListView.separated(
        padding: const EdgeInsets.only(top: 4, bottom: 20),
        itemCount: items.length,
        separatorBuilder: (_, _) => const Divider(
          height: 1,
          thickness: 1,
          indent: 62,
          endIndent: 20,
          color: AppColors.borderSubtle,
        ),
        itemBuilder: (context, index) =>
            _buildRow(items[index], isSplitDetail: false),
      ),
    );
  }
}

class _EmbeddedPolicyPage extends StatelessWidget {
  final String title;
  final String? backLabel;
  final Widget child;

  const _EmbeddedPolicyPage({
    required this.title,
    this.backLabel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isSplitDetail = ResponsiveNavigationScope.isSplitDetailOf(context);
    if (isSplitDetail) {
      return Scaffold(
        backgroundColor: AppColors.surface,
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 728),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 14, 24, 4),
                  child: Row(
                    children: [
                      const RentCoreBackButton(),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Text(
                          backLabel ?? title,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.inkSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.hairlineBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: child,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: RentCoreAppBar(
        title: title,
        backgroundColor: AppColors.canvas,
        showBottomBorder: true,
      ),
      body: child,
    );
  }
}

class _StoreProfileCatalogHubScreen extends ConsumerWidget {
  const _StoreProfileCatalogHubScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bState = ref.watch(businessProvider);
    final user = ref.watch(authProvider).user;
    final isSuperAdmin =
        user?['is_platform_admin'] == true || user?['role'] == 'super_admin';
    final userRole =
        bState.currentBusiness?['role']?.toString().toLowerCase() ??
        user?['role']?.toString().toLowerCase() ??
        '';
    final isOwnerOrAdmin =
        userRole == 'owner' || userRole == 'admin' || isSuperAdmin;
    final canEditCatalog = bState.canEditCatalog(user: user);
    final activeBranchLabel = bState.isConsolidated && bState.hasMultipleBranches
        ? 'Semua Cabang'
        : bState.resolvedBranchName;
    final catalogSubtitle = bState.isCatalogEnabled && bState.catalogUrl != null
        ? 'Aktif • ${CatalogHelper.displayUrlWithoutScheme(bState.catalogUrl!)}'
        : 'Nonaktif';

    return _SettingsListHub(
      title: 'Profil Usaha & Katalog',
      description:
          'Identitas bisnis, cabang aktif, dan etalase katalog online SewaKasir.',
      items: [
        _SettingsSubmenuItem(
          key: const Key('tab_store_profile'),
          icon: Icons.storefront_outlined,
          title: 'Profil Usaha & Cabang',
          subtitle: activeBranchLabel.isNotEmpty
              ? activeBranchLabel
              : 'Nama toko, alamat & header struk',
          rightCaption: isOwnerOrAdmin ? null : 'Lihat saja',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const StoreProfileScreen()),
          ),
        ),
        _SettingsSubmenuItem(
          key: const Key('menu_web_catalog'),
          icon: Icons.public_outlined,
          title: 'Katalog Web',
          subtitle: catalogSubtitle,
          rightCaption: canEditCatalog ? null : 'Lihat saja',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const WebCatalogSettingsScreen()),
          ),
        ),
      ],
    );
  }
}

class _RentalRulesHubScreen extends ConsumerWidget {
  final bool isOwnerOrAdmin;

  const _RentalRulesHubScreen({required this.isOwnerOrAdmin});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bState = ref.watch(businessProvider);
    final bizId = bState.activeBusinessId;
    final currentBiz = bState.currentBusiness;
    final readOnlyCaption = isOwnerOrAdmin ? null : 'Lihat saja';

    return _SettingsListHub(
      title: 'Aturan Sewa',
      description:
          'Kelola kebijakan booking, denda keterlambatan, jaminan, dan jadwal shift.',
      items: [
        _SettingsSubmenuItem(
          key: const Key('menu_booking_policy'),
          icon: Icons.event_busy_outlined,
          title: 'Kebijakan Booking & No-Show',
          subtitle: 'Toleransi tunggu, auto-expire & jadwal kembali',
          rightCaption: readOnlyCaption,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (pageCtx) => bizId != null
                  ? _EmbeddedPolicyPage(
                      title: 'Kebijakan Booking & No-Show',
                      backLabel: 'Kembali ke Aturan Sewa',
                      child: _BookingPolicyBottomSheet(
                        businessId: bizId,
                        business: currentBiz,
                        isOwnerOrAdmin: isOwnerOrAdmin,
                        embedded: true,
                        onOpenBookingRules: () => Navigator.push(
                          pageCtx,
                          MaterialPageRoute(
                            builder: (_) => const BookingRulesSettingsScreen(),
                          ),
                        ),
                      ),
                    )
                  : const BookingRulesSettingsScreen(),
            ),
          ),
        ),
        _SettingsSubmenuItem(
          key: const Key('menu_late_fee_policy'),
          icon: Icons.calculate_outlined,
          title: 'Aturan Denda Keterlambatan',
          subtitle: 'Grace period, pembulatan & tarif default',
          rightCaption: readOnlyCaption,
          onTap: () {
            if (bizId == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Pilih bisnis rental terlebih dahulu.'),
                  backgroundColor: AppColors.danger,
                ),
              );
              return;
            }
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => _EmbeddedPolicyPage(
                  title: 'Aturan Denda Keterlambatan',
                  backLabel: 'Kembali ke Aturan Sewa',
                  child: _LateFeePolicyBottomSheet(
                    businessId: bizId,
                    business: currentBiz,
                    isOwnerOrAdmin: isOwnerOrAdmin,
                    embedded: true,
                  ),
                ),
              ),
            );
          },
        ),
        _SettingsSubmenuItem(
          key: const Key('menu_collateral_settings'),
          icon: Icons.verified_user_outlined,
          title: 'Jaminan & Deposit',
          subtitle: bState.isCollateralEnabled
              ? 'Aktif • ${bState.activeCollateralTypes.length} tipe'
              : 'Nonaktif',
          rightCaption: readOnlyCaption,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  CollateralSettingsScreen(isReadOnly: !isOwnerOrAdmin),
            ),
          ),
        ),
        _SettingsSubmenuItem(
          key: const Key('menu_shift_schedule'),
          icon: Icons.schedule_rounded,
          title: 'Jam Operasional Shift',
          subtitle: bState.shiftEnforcementEnabled
              ? 'Aktif • Wajib buka/tutup shift'
              : 'Opsional',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ShiftScheduleScreen()),
          ),
        ),
      ],
    );
  }
}

class _CustomerPromoDataHubScreen extends StatelessWidget {
  final bool isOwnerOrAdmin;

  const _CustomerPromoDataHubScreen({required this.isOwnerOrAdmin});

  @override
  Widget build(BuildContext context) {
    return _SettingsListHub(
      title: 'Pelanggan, Promo & Data',
      description:
          'Kelola direktori penyewa, kode voucher promo, dan pemulihan data terhapus.',
      items: [
        _SettingsSubmenuItem(
          key: const Key('tab_customers'),
          icon: Icons.people_alt_outlined,
          title: 'Direktori Pelanggan & Blacklist',
          subtitle: 'Riwayat penyewa & daftar hitam',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CustomerDirectoryScreen()),
          ),
        ),
        _SettingsSubmenuItem(
          key: const Key('tab_vouchers'),
          icon: Icons.confirmation_number_outlined,
          title: 'Voucher & Promo',
          subtitle: 'Kelola kode diskon & promo sewa',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const VoucherScreen()),
          ),
        ),
        if (isOwnerOrAdmin)
          _SettingsSubmenuItem(
            key: const Key('menu_trash_restore'),
            icon: Icons.restore_from_trash_outlined,
            title: 'Sampah & Pemulihan',
            subtitle: 'Pulihkan unit, model, kategori & voucher yang dihapus',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const TrashScreen()),
            ),
          ),
      ],
    );
  }
}
