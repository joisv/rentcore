import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../features/auth/providers/business_provider.dart';

/// Shared required branch selector rendered on branch-scoped write forms
/// when the user is operating in Consolidated ("Semua Cabang") mode.
class BranchTargetDropdown extends StatelessWidget {
  final Key? dropdownKey;
  final String label;
  final String hintText;
  final List<Map<String, dynamic>> branches;
  final int? selectedBranchId;
  final ValueChanged<int?> onChanged;
  final String? Function(int?)? validator;
  final String? errorText;

  const BranchTargetDropdown({
    super.key,
    this.dropdownKey,
    this.label = 'Cabang Tujuan *',
    this.hintText = 'Pilih Cabang Tujuan...',
    required this.branches,
    required this.selectedBranchId,
    required this.onChanged,
    this.validator,
    this.errorText,
  });

  static String formatBranchOptionLabel(Map<String, dynamic> branch) {
    final id = parseEntityIntId(branch['id']);
    final rawName = (branch['name']?.toString() ?? '').trim();
    final name = rawName.isNotEmpty ? rawName : 'Cabang #${id ?? '-'}';
    final code = (branch['code']?.toString() ?? '').trim();
    return code.isNotEmpty ? '$name ($code)' : name;
  }

  @override
  Widget build(BuildContext context) {
    final validIds = <int>{
      for (final b in branches)
        if (parseEntityIntId(b['id']) != null) parseEntityIntId(b['id'])!,
    };
    final effectiveValue =
        selectedBranchId != null && validIds.contains(selectedBranchId)
            ? selectedBranchId
            : null;

    const defaultBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: Color(0xFFE2E8F0), width: 1),
    );
    const focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: Color(0xFF0F172A), width: 1.5),
    );
    const errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: AppColors.danger, width: 1),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
            color: Color(0xFF1E293B),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<int>(
          key: dropdownKey,
          // ignore: deprecated_member_use
          value: effectiveValue,
          isExpanded: true,
          dropdownColor: Colors.white,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: Color(0xFF64748B),
            size: 20,
          ),
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A),
          ),
          decoration: InputDecoration(
            hintText: hintText,
            hintStyle: const TextStyle(
              fontSize: 13,
              color: Color(0xFF94A3B8),
              fontWeight: FontWeight.normal,
            ),
            errorText: errorText,
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: defaultBorder,
            enabledBorder: defaultBorder,
            focusedBorder: focusedBorder,
            errorBorder: errorBorder,
            focusedErrorBorder: errorBorder,
          ),
          items: [
            for (final branch in branches)
              if (parseEntityIntId(branch['id']) != null)
                DropdownMenuItem<int>(
                  value: parseEntityIntId(branch['id'])!,
                  child: Text(
                    formatBranchOptionLabel(branch),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
          ],
          onChanged: onChanged,
          validator:
              validator ??
              (val) => val == null ? 'Pilih cabang terlebih dahulu.' : null,
        ),
      ],
    );
  }
}
