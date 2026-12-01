import 'package:flutter/material.dart';

/// Centralized 60-30-10 Airy Minimalist + Cobalt Blue Design Tokens for SewaKasir.
///
/// - **60% Neutral Canvas & Surfaces:** [canvas] (`#FFFFFF`), [surface] (`#F8FAFC`), [hairlineBorder] (`#E2E8F0`)
/// - **30% Obsidian Typography & Structure:** [inkPrimary] (`#0F172A`), [inkSecondary] (`#475569`), [inkMuted] (`#64748B`)
/// - **10% Cobalt Blue Brand Accent & Semantic Statuses:** [accent] (`#2563EB`), [accentPressed] (`#1D4ED8`),
///   [accentSoft] (`#EFF6FF`), [accentBorder] (`#BFDBFE`), plus isolated semantic statuses.
class AppColors {
  // 60% Canvas & Surfaces
  static const Color canvas = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFF8FAFC);
  static const Color hairlineBorder = Color(0xFFE2E8F0);

  // 30% Obsidian Typography & Structure
  static const Color inkPrimary = Color(0xFF0F172A);
  static const Color inkSecondary = Color(0xFF475569);
  static const Color inkMuted = Color(0xFF64748B);

  // 10% Cobalt Blue Brand Accent
  static const Color accent = Color(0xFF2563EB);
  static const Color accentPressed = Color(0xFF1D4ED8);
  static const Color accentSoft = Color(0xFFEFF6FF);
  static const Color accentBorder = Color(0xFFBFDBFE);

  // Semantic Status Tokens (isolated to status pills & destructive actions)
  static const Color success = Color(0xFF059669); // Emerald for Ready / Paid
  static const Color successLight = Color(0xFFECFDF5);
  static const Color warning = Color(0xFFD97706); // Warm Amber for Due Today
  static const Color warningLight = Color(0xFFFFFBEB);
  static const Color danger = Color(0xFFDC2626); // Red for Overdue / Destructive
  static const Color dangerLight = Color(0xFFFEF2F2);

  // Legacy aliases mapped cleanly onto the 60-30-10 tokens
  static const Color background = canvas;
  static const Color surfaceMuted = surface;
  static const Color obsidian = inkPrimary;
  static const Color obsidianLight = Color(0xFF1E293B);
  static const Color border = hairlineBorder;
  static const Color borderSubtle = Color(0xFFF1F5F9);
  static const Color textPrimary = inkPrimary;
  static const Color textSecondary = inkSecondary;
  static const Color textMuted = inkMuted;
  static const Color textOnObsidian = Color(0xFFFFFFFF);
  static const Color info = accent;
  static const Color infoLight = accentSoft;
}
