part of '../store_settings_screen.dart';

class _BookingPolicyBottomSheet extends ConsumerStatefulWidget {
  final int businessId;
  final Map<String, dynamic>? business;
  final bool isOwnerOrAdmin;
  final bool embedded;
  final VoidCallback? onOpenBookingRules;

  const _BookingPolicyBottomSheet({
    required this.businessId,
    required this.business,
    required this.isOwnerOrAdmin,
    this.embedded = false,
    this.onOpenBookingRules,
  });

  @override
  ConsumerState<_BookingPolicyBottomSheet> createState() =>
      _BookingPolicyBottomSheetState();
}

class _BookingPolicyBottomSheetState
    extends ConsumerState<_BookingPolicyBottomSheet> {
  static const List<int> _graceOptions = [15, 30, 60, 120];

  late int _gracePeriodMinutes;
  late bool _autoExpireUnpaid;
  late String _endTimeMode;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _syncFromBusiness(widget.business);
  }

  void _syncFromBusiness(Map<String, dynamic>? biz) {
    final rawGrace = (biz?['booking_grace_period_minutes'] as num?)?.toInt();
    _gracePeriodMinutes =
        (rawGrace != null && _graceOptions.contains(rawGrace)) ? rawGrace : 60;
    _autoExpireUnpaid = biz?['auto_expire_unpaid_booking'] != false;
    final rawMode = biz?['late_pickup_end_time_mode']?.toString();
    _endTimeMode = rawMode == 'shift_if_available'
        ? 'shift_if_available'
        : 'keep_original_end';
  }

  Future<void> _savePolicy() async {
    setState(() => _isSaving = true);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await ref.read(authRepositoryProvider).updateBusiness(widget.businessId, {
        'booking_grace_period_minutes': _gracePeriodMinutes,
        'auto_expire_unpaid_booking': _autoExpireUnpaid,
        'late_pickup_end_time_mode': _endTimeMode,
      });
      await ref.read(businessProvider.notifier).refresh();
      if (!mounted) return;
      if (widget.embedded) {
        setState(() => _isSaving = false);
      } else {
        nav.pop();
      }
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Kebijakan booking & no-show berhasil disimpan.'),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan kebijakan: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = widget.isOwnerOrAdmin;
    final content = Column(
          key: const Key('booking_policy_bottom_sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.embedded) ...[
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
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Kebijakan Booking & No-Show',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Toleransi tunggu, auto-expire & jadwal kembali',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.borderSubtle,
                      foregroundColor: AppColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ],
            if (!canEdit) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.hairlineBorder),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 16,
                      color: AppColors.inkMuted,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Hanya Owner atau Admin yang dapat mengubah kebijakan ini.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            const Text(
              'Toleransi Pengambilan (Grace Period)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _graceOptions.map((mins) {
                final selected = _gracePeriodMinutes == mins;
                return ChoiceChip(
                  key: Key('policy_grace_$mins'),
                  label: Text('${mins}m'),
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: AppColors.inkPrimary,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: selected
                        ? AppColors.inkPrimary
                        : AppColors.hairlineBorder,
                  ),
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : AppColors.inkPrimary,
                  ),
                  onSelected: canEdit
                      ? (_) => setState(() => _gracePeriodMinutes = mins)
                      : null,
                );
              }).toList(),
            ),
            const Divider(height: 28, color: AppColors.borderSubtle),
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Auto-Batalkan Booking Belum Bayar',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Otomatis tandai No-Show dan lepas unit jika belum bayar/DP melewati grace period.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.inkMuted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Switch.adaptive(
                  key: const Key('policy_toggle_auto_expire_unpaid'),
                  value: _autoExpireUnpaid,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.inkPrimary,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor: AppColors.hairlineBorder,
                  trackOutlineColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                  onChanged: canEdit
                      ? (val) => setState(() => _autoExpireUnpaid = val)
                      : null,
                ),
              ],
            ),
            const Divider(height: 28, color: AppColors.borderSubtle),
            const Text(
              'Jadwal Kembali Saat Ambil Terlambat',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('policy_end_mode_keep'),
                  label: const Text('Sesuai Jadwal Awal'),
                  selected: _endTimeMode == 'keep_original_end',
                  showCheckmark: false,
                  selectedColor: AppColors.inkPrimary,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: _endTimeMode == 'keep_original_end'
                        ? AppColors.inkPrimary
                        : AppColors.hairlineBorder,
                  ),
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _endTimeMode == 'keep_original_end'
                        ? Colors.white
                        : AppColors.inkPrimary,
                  ),
                  onSelected: canEdit
                      ? (_) =>
                          setState(() => _endTimeMode = 'keep_original_end')
                      : null,
                ),
                ChoiceChip(
                  key: const Key('policy_end_mode_shift'),
                  label: const Text('Geser Jika Tersedia'),
                  selected: _endTimeMode == 'shift_if_available',
                  showCheckmark: false,
                  selectedColor: AppColors.inkPrimary,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: _endTimeMode == 'shift_if_available'
                        ? AppColors.inkPrimary
                        : AppColors.hairlineBorder,
                  ),
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _endTimeMode == 'shift_if_available'
                        ? Colors.white
                        : AppColors.inkPrimary,
                  ),
                  onSelected: canEdit
                      ? (_) =>
                          setState(() => _endTimeMode = 'shift_if_available')
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 16),
            InkWell(
              key: const Key('open_branch_booking_rules_link'),
              onTap: () {
                if (widget.onOpenBookingRules != null) {
                  widget.onOpenBookingRules!();
                  return;
                }
                if (!widget.embedded) Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const BookingRulesSettingsScreen(),
                  ),
                );
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.hairlineBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        ref.watch(businessProvider).hasMultipleBranches
                            ? 'Aturan Floating Unit & Cabang'
                            : 'Aturan Floating Unit',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.inkSecondary,
                        ),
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
            ),
            if (canEdit) ...[
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('policy_save_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.inkPrimary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _isSaving ? null : _savePolicy,
                  child: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Simpan Kebijakan',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
            ],
          ],
        );

    if (widget.embedded) {
      return _buildEmbeddedPolicyScaffold(
        title: 'Kebijakan Booking & No-Show',
        subtitle:
            'Toleransi tunggu pengambilan unit, auto-expire booking, & jadwal kembali.',
        cardChild: content,
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: content,
      ),
    );
  }
}

Widget _buildEmbeddedPolicyScaffold({
  required String title,
  required String subtitle,
  required Widget cardChild,
}) {
  return Container(
    color: AppColors.surface,
    child: SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: ResponsiveContentBox(
          maxWidth: 680,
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
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.canvas,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.hairlineBorder),
                ),
                child: cardChild,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _LateFeePolicyBottomSheet extends ConsumerStatefulWidget {
  final int businessId;
  final Map<String, dynamic>? business;
  final bool isOwnerOrAdmin;
  final bool embedded;

  const _LateFeePolicyBottomSheet({
    required this.businessId,
    required this.business,
    required this.isOwnerOrAdmin,
    this.embedded = false,
  });

  @override
  ConsumerState<_LateFeePolicyBottomSheet> createState() =>
      _LateFeePolicyBottomSheetState();
}

class _LateFeePolicyBottomSheetState
    extends ConsumerState<_LateFeePolicyBottomSheet> {
  static const List<int> _graceOptions = [0, 10, 15, 30];

  late int _returnGraceMinutes;
  late String _graceMode;
  late String _roundingMode;
  late bool _capAtDailyRate;
  late String _defaultRateType;
  late bool _allowCashierWaiver;
  late final TextEditingController _defaultRateController;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _defaultRateController = TextEditingController();
    _syncFromBusiness(widget.business);
  }

  @override
  void dispose() {
    _defaultRateController.dispose();
    super.dispose();
  }

  void _syncFromBusiness(Map<String, dynamic>? biz) {
    final rawGrace = (biz?['late_fee_grace_minutes'] as num?)?.toInt() ??
        (biz?['return_grace_period_minutes'] as num?)?.toInt();
    _returnGraceMinutes =
        (rawGrace != null && _graceOptions.contains(rawGrace)) ? rawGrace : 15;

    final rawGraceMode = biz?['late_fee_grace_mode']?.toString();
    _graceMode = rawGraceMode == 'deductive' ? 'deductive' : 'forfeit';

    final rawMode = (biz?['late_fee_rounding'] ?? biz?['late_fee_rounding_mode'])
        ?.toString();
    if (rawMode == 'half_hourly_ceil' || rawMode == 'exact_minute') {
      _roundingMode = rawMode!;
    } else {
      _roundingMode = 'hourly_ceil';
    }

    _capAtDailyRate = (biz?['late_fee_cap_daily'] ??
            biz?['cap_late_fee_at_daily_rate']) !=
        false;

    final rawType = biz?['late_fee_default_type']?.toString();
    _defaultRateType = rawType == 'percent_daily' ? 'percent_daily' : 'fixed';

    _allowCashierWaiver = biz?['allow_cashier_late_fee_waiver'] != false;

    final rawDefaultRate = double.tryParse(
      (biz?['late_fee_default_rate'] ?? biz?['default_hourly_late_fee'])
              ?.toString() ??
          '',
    );
    _defaultRateController.text =
        (rawDefaultRate != null && rawDefaultRate > 0)
            ? (rawDefaultRate % 1 == 0
                ? rawDefaultRate.toInt().toString()
                : rawDefaultRate.toString())
            : '';
  }

  Future<void> _savePolicy() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final rawRate = _defaultRateController.text.trim();
    double parsedRate = 0.0;
    if (rawRate.isNotEmpty) {
      if (_defaultRateType == 'percent_daily') {
        final pct = double.tryParse(rawRate.replaceAll(',', '.'));
        if (pct == null || pct < 0 || pct > 100) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Persentase denda harus antara 0% hingga 100%.'),
              backgroundColor: AppColors.danger,
            ),
          );
          return;
        }
        parsedRate = pct;
      } else {
        if (rawRate.startsWith('-')) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Nominal denda tidak boleh bernilai negatif.'),
              backgroundColor: AppColors.danger,
            ),
          );
          return;
        }
        parsedRate = CurrencyFormatter.parse(rawRate);
        if (parsedRate < 0 || parsedRate > 100000000) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Nominal denda harus antara Rp 0 hingga Rp 100.000.000.'),
              backgroundColor: AppColors.danger,
            ),
          );
          return;
        }
      }
    }

    setState(() => _isSaving = true);
    try {
      final payload = <String, dynamic>{
        'return_grace_period_minutes': _returnGraceMinutes,
        'late_fee_grace_minutes': _returnGraceMinutes,
        'late_fee_grace_mode': _graceMode,
        'late_fee_rounding_mode': _roundingMode,
        'late_fee_rounding': _roundingMode,
        'cap_late_fee_at_daily_rate': _capAtDailyRate,
        'late_fee_cap_daily': _capAtDailyRate,
        'default_hourly_late_fee': parsedRate,
        'late_fee_default_rate': parsedRate,
        'late_fee_default_type': _defaultRateType,
        'allow_cashier_late_fee_waiver': _allowCashierWaiver,
      };
      final updatedBiz = await ref
          .read(authRepositoryProvider)
          .updateBusiness(widget.businessId, payload);
      await ref.read(businessProvider.notifier).updateActiveBusinessProfile(
        widget.businessId,
        {...payload, ...updatedBiz},
      );
      await ref.read(businessProvider.notifier).refresh();
      if (!mounted) return;
      if (widget.embedded) {
        setState(() => _isSaving = false);
      } else {
        nav.pop();
      }
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Aturan denda keterlambatan berhasil disimpan.'),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan aturan denda: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Widget _buildOptionChip({
    required Key key,
    required String label,
    required bool selected,
    required bool enabled,
    required VoidCallback onSelected,
  }) {
    return ChoiceChip(
      key: key,
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      selectedColor: AppColors.inkPrimary,
      backgroundColor: AppColors.surface,
      side: BorderSide(
        color: selected ? AppColors.inkPrimary : AppColors.hairlineBorder,
      ),
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: selected ? Colors.white : AppColors.inkPrimary,
      ),
      onSelected: enabled ? (_) => onSelected() : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = widget.isOwnerOrAdmin;
    final isPercentDefault = _defaultRateType == 'percent_daily';
    final content = Column(
          key: const Key('late_fee_policy_bottom_sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.embedded) ...[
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
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Aturan Denda Keterlambatan',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Toleransi, pembulatan, batas harian & izin kasir',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.borderSubtle,
                      foregroundColor: AppColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ],
            if (!canEdit) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.hairlineBorder),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 16,
                      color: AppColors.inkMuted,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Hanya Owner atau Admin yang dapat mengubah aturan denda ini.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            const Text(
              'Toleransi Keterlambatan',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _graceOptions.map((mins) {
                return _buildOptionChip(
                  key: Key('late_fee_grace_$mins'),
                  label: '$mins menit',
                  selected: _returnGraceMinutes == mins,
                  enabled: canEdit,
                  onSelected: () => setState(() => _returnGraceMinutes = mins),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            const Text(
              'Perilaku Toleransi',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _graceMode == 'forfeit'
                  ? 'Jika melewati toleransi, seluruh durasi keterlambatan dihitung penuh.'
                  : 'Durasi keterlambatan dikurangi menit toleransi terlebih dahulu.',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.inkMuted,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildOptionChip(
                  key: const Key('late_fee_grace_mode_forfeit'),
                  label: 'Hangus Jika Lewat',
                  selected: _graceMode == 'forfeit',
                  enabled: canEdit,
                  onSelected: () => setState(() => _graceMode = 'forfeit'),
                ),
                _buildOptionChip(
                  key: const Key('late_fee_grace_mode_deductive'),
                  label: 'Potong Durasi Telat',
                  selected: _graceMode == 'deductive',
                  enabled: canEdit,
                  onSelected: () => setState(() => _graceMode = 'deductive'),
                ),
              ],
            ),
            const Divider(height: 28, color: AppColors.borderSubtle),
            const Text(
              'Pembulatan Waktu Denda',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildOptionChip(
                  key: const Key('late_fee_rounding_hourly'),
                  label: 'Per Jam',
                  selected: _roundingMode == 'hourly_ceil',
                  enabled: canEdit,
                  onSelected: () => setState(() => _roundingMode = 'hourly_ceil'),
                ),
                _buildOptionChip(
                  key: const Key('late_fee_rounding_half'),
                  label: 'Per 30 Menit',
                  selected: _roundingMode == 'half_hourly_ceil',
                  enabled: canEdit,
                  onSelected: () =>
                      setState(() => _roundingMode = 'half_hourly_ceil'),
                ),
                _buildOptionChip(
                  key: const Key('late_fee_rounding_exact'),
                  label: 'Prorata Menit',
                  selected: _roundingMode == 'exact_minute',
                  enabled: canEdit,
                  onSelected: () => setState(() => _roundingMode = 'exact_minute'),
                ),
              ],
            ),
            const Divider(height: 28, color: AppColors.borderSubtle),
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Batas Maksimal Tarif 1 Hari',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Batasi total denda per siklus 24 jam agar tidak melebihi tarif sewa harian model.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.inkMuted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Switch.adaptive(
                  key: const Key('late_fee_toggle_daily_cap'),
                  value: _capAtDailyRate,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.inkPrimary,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor: AppColors.hairlineBorder,
                  trackOutlineColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                  onChanged: canEdit
                      ? (val) => setState(() => _capAtDailyRate = val)
                      : null,
                ),
              ],
            ),
            const Divider(height: 28, color: AppColors.borderSubtle),
            const Text(
              'Tarif Denda Default Toko',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildOptionChip(
                  key: const Key('late_fee_default_type_fixed'),
                  label: 'Nominal Tetap / Jam',
                  selected: !isPercentDefault,
                  enabled: canEdit,
                  onSelected: () => setState(() => _defaultRateType = 'fixed'),
                ),
                _buildOptionChip(
                  key: const Key('late_fee_default_type_percent'),
                  label: '% Tarif Harian',
                  selected: isPercentDefault,
                  enabled: canEdit,
                  onSelected: () =>
                      setState(() => _defaultRateType = 'percent_daily'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('late_fee_default_rate_input'),
              controller: _defaultRateController,
              enabled: canEdit,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.inkPrimary,
              ),
              decoration: InputDecoration(
                prefixText: isPercentDefault ? null : 'Rp ',
                suffixText: isPercentDefault ? '% / jam' : null,
                hintText: isPercentDefault
                    ? 'Contoh: 10 (10% tarif harian per jam)'
                    : '0 (jika model tidak mengatur tarif)',
                filled: true,
                fillColor: AppColors.surface,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColors.hairlineBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: AppColors.inkPrimary,
                    width: 1.5,
                  ),
                ),
                disabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColors.hairlineBorder),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              key: const Key('late_fee_hierarchy_note'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.hairlineBorder,
                  width: 1,
                ),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: AppColors.inkMuted,
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tarif default toko berlaku untuk semua model, kecuali model tersebut memiliki tarif denda khusus di katalog.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.inkSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 28, color: AppColors.borderSubtle),
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Izinkan Kasir Bebaskan Denda',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Jika nonaktif, hanya Owner yang dapat menyesuaikan atau membebaskan denda saat pengembalian.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.inkMuted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Switch.adaptive(
                  key: const Key('late_fee_toggle_allow_waiver'),
                  value: _allowCashierWaiver,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.inkPrimary,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor: AppColors.hairlineBorder,
                  trackOutlineColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                  onChanged: canEdit
                      ? (val) => setState(() => _allowCashierWaiver = val)
                      : null,
                ),
              ],
            ),
            if (canEdit) ...[
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('late_fee_save_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.inkPrimary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _isSaving ? null : _savePolicy,
                  child: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Simpan Aturan Denda',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
            ],
          ],
        );

    if (widget.embedded) {
      return _buildEmbeddedPolicyScaffold(
        title: 'Aturan Denda Keterlambatan',
        subtitle: 'Toleransi, pembulatan, batas harian & izin pembebasan kasir.',
        cardChild: content,
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: content,
      ),
    );
  }
}
