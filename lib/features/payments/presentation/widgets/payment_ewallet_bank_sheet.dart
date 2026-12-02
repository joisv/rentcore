import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../auth/providers/business_provider.dart';
import '../../models/payment_context.dart';

class PaymentEwalletBankSheet extends ConsumerWidget {
  final PaymentContext ctx;
  final List<Map<String, dynamic>> paymentMethods;
  final bool isEwalletMasterEnabled;
  final bool isBankTransferEnabled;
  final bool isShopeePayEnabled;
  final bool isDanaEnabled;
  final bool isLinkAjaEnabled;
  final bool isOvoEnabled;
  final bool isGopayEnabled;
  final bool isProcessing;
  final String Function() getSelectedOption;
  final ValueChanged<String> onSelectOption;
  final Widget nonCashReferenceSection;
  final AsyncValue<Map<String, dynamic>> Function(WidgetRef ref, int? branchId)
  watchShiftForBranch;
  final bool Function(Map<String, dynamic>? shiftData) requiresOpenShift;
  final Widget Function(BuildContext sheetContext, int? branchId)
  buildShiftWarningBanner;
  final VoidCallback onProcessPayment;

  const PaymentEwalletBankSheet({
    super.key,
    required this.ctx,
    required this.paymentMethods,
    required this.isEwalletMasterEnabled,
    required this.isBankTransferEnabled,
    required this.isShopeePayEnabled,
    required this.isDanaEnabled,
    required this.isLinkAjaEnabled,
    required this.isOvoEnabled,
    required this.isGopayEnabled,
    required this.isProcessing,
    required this.getSelectedOption,
    required this.onSelectOption,
    required this.nonCashReferenceSection,
    required this.watchShiftForBranch,
    required this.requiresOpenShift,
    required this.buildShiftWarningBanner,
    required this.onProcessPayment,
  });

  Widget _buildDynamicTileGrid(List<Widget> tiles, {int columns = 3}) {
    final rows = <Widget>[];
    for (int i = 0; i < tiles.length; i += columns) {
      final end = (i + columns < tiles.length) ? i + columns : tiles.length;
      final rowItems = tiles.sublist(i, end);
      rows.add(
        Row(
          children: [
            for (int j = 0; j < rowItems.length; j++) ...[
              if (j > 0) const SizedBox(width: 8),
              Expanded(child: rowItems[j]),
            ],
            for (int k = rowItems.length; k < columns; k++) ...[
              const SizedBox(width: 8),
              const Expanded(child: SizedBox()),
            ],
          ],
        ),
      );
      if (end < tiles.length) {
        rows.add(const SizedBox(height: 8));
      }
    }
    return Column(children: rows);
  }

  Widget _buildOptionTile(
    String id,
    Widget badge,
    void Function(void Function()) setSheetState,
  ) {
    final isSelected = getSelectedOption() == id;
    return InkWell(
      key: ValueKey('tile_$id'),
      onTap: () {
        setSheetState(() {
          onSelectOption(id);
        });
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? Colors.black : const Color(0xFFE2E8F0),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Center(child: badge),
      ),
    );
  }

  Widget _buildBankBadge(String name) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(
          Icons.account_balance_rounded,
          size: 15,
          color: Color(0xFF1E293B),
        ),
        const SizedBox(width: 6),
        Text(
          name,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: Color(0xFF0F172A),
            fontSize: 12,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _buildShopeeBadge() {
    return SvgPicture.asset(
      'assets/logos/ShopeePay Logo - Colored - zonalogo.com.svg',
      height: 20,
      fit: BoxFit.contain,
    );
  }

  Widget _buildDanaBadge() {
    return SvgPicture.asset(
      'assets/logos/Dana Logo - Colored - zonalogo.com.svg',
      height: 18,
      fit: BoxFit.contain,
    );
  }

  Widget _buildGopayBadge() {
    return SvgPicture.asset(
      'assets/logos/GoPay Logo - Colored - zonalogo.com.svg',
      height: 18,
      fit: BoxFit.contain,
    );
  }

  Widget _buildOvoBadge() {
    return SvgPicture.asset(
      'assets/logos/OVO Logo - Colored - zonalogo.com.svg',
      height: 18,
      fit: BoxFit.contain,
    );
  }

  Widget _buildLinkAjaBadge() {
    return SvgPicture.asset(
      'assets/logos/LinkAja Logo - Colored - zonalogo.com.svg',
      height: 18,
      fit: BoxFit.contain,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bizState = ref.watch(businessProvider);
    final effectiveBranchId = ctx.branchId ?? bizState.activeBranchId;
    final currentShiftData = watchShiftForBranch(ref, effectiveBranchId).value;
    final needsShift = requiresOpenShift(currentShiftData);

    return StatefulBuilder(
      builder: (context, setSheetState) {
        final availableOptionIds = <String>[
          if (isShopeePayEnabled) 'ShopeePay',
          if (isDanaEnabled) 'DANA',
          if (isGopayEnabled) 'GoPay',
          if (isOvoEnabled) 'OVO',
          if (isLinkAjaEnabled) 'LinkAja!',
          if (isBankTransferEnabled) ...['BCA', 'Mandiri', 'BRI', 'BNI'],
        ];

        if (!availableOptionIds.contains(getSelectedOption()) &&
            availableOptionIds.isNotEmpty) {
          onSelectOption(availableOptionIds.first);
        }

        final activeEwalletTiles = <Widget>[
          if (isShopeePayEnabled)
            _buildOptionTile('ShopeePay', _buildShopeeBadge(), setSheetState),
          if (isDanaEnabled)
            _buildOptionTile('DANA', _buildDanaBadge(), setSheetState),
          if (isGopayEnabled)
            _buildOptionTile('GoPay', _buildGopayBadge(), setSheetState),
          if (isOvoEnabled)
            _buildOptionTile('OVO', _buildOvoBadge(), setSheetState),
          if (isLinkAjaEnabled)
            _buildOptionTile('LinkAja!', _buildLinkAjaBadge(), setSheetState),
        ];

        final activeBankTiles = <Widget>[
          if (isBankTransferEnabled) ...[
            _buildOptionTile('BCA', _buildBankBadge('BCA'), setSheetState),
            _buildOptionTile(
              'Mandiri',
              _buildBankBadge('Mandiri'),
              setSheetState,
            ),
            _buildOptionTile('BRI', _buildBankBadge('BRI'), setSheetState),
            _buildOptionTile('BNI', _buildBankBadge('BNI'), setSheetState),
          ],
        ];

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Drag Handle
                  Center(
                    child: Container(
                      width: 44,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Title: PEMBAYARAN LAINNYA
                  const Center(
                    child: Text(
                      'PEMBAYARAN LAINNYA',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Colors.black,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Dompet Digital (E-Wallet) Box
                  if (isEwalletMasterEnabled &&
                      activeEwalletTiles.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF71717A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Dompet Digital',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: Colors.black,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildDynamicTileGrid(activeEwalletTiles, columns: 3),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Bank Transfer Card Box
                  if (isBankTransferEnabled && activeBankTiles.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF71717A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Transfer Bank',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: Colors.black,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildDynamicTileGrid(activeBankTiles, columns: 2),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],

                  if ((!isEwalletMasterEnabled || activeEwalletTiles.isEmpty) &&
                      (!isBankTransferEnabled || activeBankTiles.isEmpty)) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFEF4444)),
                      ),
                      child: const Center(
                        child: Text(
                          'Tidak ada metode pembayaran lainnya yang aktif.',
                          style: TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (availableOptionIds.isNotEmpty) ...[
                    nonCashReferenceSection,
                    const SizedBox(height: 16),
                  ],

                  if (needsShift) ...[
                    buildShiftWarningBanner(context, effectiveBranchId),
                    const SizedBox(height: 12),
                  ],

                  // Button: PROSES PEMBAYARAN
                  ElevatedButton(
                    key: const Key('ewallet_sheet_process_button'),
                    onPressed:
                        (isProcessing ||
                            availableOptionIds.isEmpty ||
                            needsShift)
                        ? null
                        : onProcessPayment,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF18181B),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(
                        0xFF18181B,
                      ).withValues(alpha: 0.4),
                      disabledForegroundColor: Colors.white.withValues(
                        alpha: 0.7,
                      ),
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: isProcessing
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Text(
                            'PROSES PEMBAYARAN',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              letterSpacing: 0.5,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
