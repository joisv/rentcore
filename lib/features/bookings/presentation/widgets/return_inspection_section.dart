import 'package:flutter/material.dart';

class ChecklistItemDef {
  final String key;
  final String label;

  const ChecklistItemDef({required this.key, required this.label});
}

class ReturnAddonItem {
  final String key;
  final List<int> itemIds;
  final String name;
  final int quantity;

  const ReturnAddonItem({
    required this.key,
    this.itemIds = const [],
    required this.name,
    required this.quantity,
  });
}

class ReturnAccountClearanceSection extends StatelessWidget {
  final bool accountCleared;
  final bool isQuarantined;
  final ValueChanged<bool> onAccountClearedChanged;
  final VoidCallback onToggleQuarantine;

  const ReturnAccountClearanceSection({
    super.key,
    required this.accountCleared,
    required this.isQuarantined,
    required this.onAccountClearedChanged,
    required this.onToggleQuarantine,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Pemeriksaan Akun Perangkat',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accountCleared
                          ? const Color(0xFFECFDF5)
                          : (isQuarantined
                              ? const Color(0xFFFFFBEB)
                              : const Color(0xFFFEF2F2)),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: accountCleared
                            ? const Color(0xFFA7F3D0)
                            : (isQuarantined
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFFFECACA)),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      accountCleared
                          ? 'Terverifikasi'
                          : (isQuarantined ? 'Karantina' : 'Wajib'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: accountCleared
                            ? const Color(0xFF047857)
                            : (isQuarantined
                                ? const Color(0xFFB45309)
                                : const Color(0xFFDC2626)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: Colors.white,
                  activeTrackColor: const Color(0xFF059669),
                  title: const Text(
                    'Akun Perangkat (iCloud / Google / FRP) Sudah Dikeluarkan',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  subtitle: const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Text(
                      'Wajib dipastikan sebelum unit diterima kembali',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                  value: accountCleared,
                  onChanged: onAccountClearedChanged,
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onToggleQuarantine,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: isQuarantined
                        ? const Color(0xFFFFFBEB)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isQuarantined
                          ? const Color(0xFFFDE68A)
                          : const Color(0xFFE2E8F0),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isQuarantined
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 20,
                        color: isQuarantined
                            ? const Color(0xFFB45309)
                            : const Color(0xFF64748B),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Unit Terkunci / Lupa Sandi (Masuk Karantina)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isQuarantined
                                    ? const Color(0xFF92400E)
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Unit akan dialihkan ke status Maintenance. Wajib mengisi catatan staf di bawah.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isQuarantined
                                    ? const Color(0xFFB45309)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
      ],
    );
  }
}

class ReturnConditionChecklistSection extends StatelessWidget {
  final String conditionGrade;
  final List<ChecklistItemDef> checklistDefs;
  final Map<String, bool> checklistStates;
  final ValueChanged<String> onGradeChanged;
  final void Function(String key, bool value) onChecklistItemChanged;

  const ReturnConditionChecklistSection({
    super.key,
    required this.conditionGrade,
    required this.checklistDefs,
    required this.checklistStates,
    required this.onGradeChanged,
    required this.onChecklistItemChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'KONDISI & KELENGKAPAN',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Kondisi & Kelengkapan',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 40,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: ['A', 'B', 'C'].map((grade) {
                final isSel = conditionGrade == grade;
                return Expanded(
                  child: InkWell(
                    onTap: () => onGradeChanged(grade),
                    borderRadius: BorderRadius.circular(8),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSel ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: isSel
                            ? Border.all(
                                color: const Color(0xFFE2E8F0),
                                width: 1,
                              )
                            : null,
                      ),
                      child: Text(
                        'Grade $grade',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSel ? FontWeight.w600 : FontWeight.w500,
                          color: isSel
                              ? const Color(0xFF0F172A)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),
          Theme(
            data: Theme.of(context).copyWith(
              checkboxTheme: CheckboxThemeData(
                fillColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return const Color(0xFF0F172A);
                  }
                  return Colors.transparent;
                }),
                checkColor: WidgetStateProperty.all(Colors.white),
                side: const BorderSide(
                  color: Color(0xFFCBD5E1),
                  width: 1.5,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: checklistDefs.map((item) {
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      item.label,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFF0F172A),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    value: checklistStates[item.key] ?? false,
                    onChanged: (v) =>
                        onChecklistItemChanged(item.key, v ?? false),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ReturnAddonChecklistSection extends StatelessWidget {
  final List<ReturnAddonItem> addonItems;
  final Set<String> checkedAddonKeys;
  final bool allAddonsChecked;
  final VoidCallback onCheckAll;
  final void Function(String key, bool checked) onToggleAddon;

  const ReturnAddonChecklistSection({
    super.key,
    required this.addonItems,
    required this.checkedAddonKeys,
    required this.allAddonsChecked,
    required this.onCheckAll,
    required this.onToggleAddon,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          key: const Key('addon_checklist_card'),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Kelengkapan Add-on (${checkedAddonKeys.length}/${addonItems.length})',
                      key: const Key('addon_checklist_header'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  if (!allAddonsChecked)
                    InkWell(
                      key: const Key('addon_check_all_button'),
                      onTap: onCheckAll,
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          'Centang Semua',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Theme(
                data: Theme.of(context).copyWith(
                  checkboxTheme: CheckboxThemeData(
                    fillColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.selected)) {
                        return const Color(0xFF0F172A);
                      }
                      return Colors.transparent;
                    }),
                    checkColor: WidgetStateProperty.all(Colors.white),
                    side: const BorderSide(
                      color: Color(0xFFCBD5E1),
                      width: 1.5,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: addonItems.map((addon) {
                      final isChecked = checkedAddonKeys.contains(addon.key);
                      return CheckboxListTile(
                        key: Key('addon_checkbox_${addon.key}'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          '${addon.name} • ${addon.quantity}x',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        value: isChecked,
                        onChanged: (val) =>
                            onToggleAddon(addon.key, val == true),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
      ],
    );
  }
}
