import 'package:flutter/material.dart';

/// KOMPOS BAHA Brand Color Palette
/// Hijau emerald segar + abu dingin bersih (ala blu & Duitin) + emas untuk poin.
abstract class AppColors {
  // ─── Primary Green Ramp (segar & tegas) ─────────────────────────────────
  static const Color primary = Color(0xFF157A4F);
  static const Color primaryDark = Color(0xFF0F5C3B);
  static const Color primaryDeep = Color(0xFF0A3F28);
  static const Color primaryMedium = Color(0xFF239664);
  static const Color primaryLight = Color(0xFF8BD3B3);
  static const Color primarySurface = Color(0xFFF3F6F8);
  static const Color primaryBorder = Color(0xFFDCE5E9);

  // ─── Sage / Soft neutral ────────────────────────────────────────────────
  static const Color sage = Color(0xFFCBD5E1);
  static const Color sageLight = Color(0xFFF1F5F9);

  // ─── Soil / Earth accent ────────────────────────────────────────────────
  static const Color soil = Color(0xFF475569);
  static const Color soilMedium = Color(0xFF64748B);
  static const Color soilLight = Color(0xFFF1F5F9);

  // ─── Gold / Accent (khusus poin & hadiah) ───────────────────────────────
  static const Color gold = Color(0xFFE5A00D);
  static const Color goldLight = Color(0xFFFEF8E6);
  static const Color goldDark = Color(0xFFB4690E);
  static const Color goldText = Color(0xFF7C4A03);

  // ─── Neutrals (crisp cool slate) ────────────────────────────────────────
  static const Color dark = Color(0xFF111827);
  static const Color surface = Color(0xFFF5F7F9);
  static const Color white = Color(0xFFFFFFFF);
  static const Color muted = Color(0xFF64748B);
  static const Color mutedLight = Color(0xFF94A3B8);
  static const Color border = Color(0xFFE5E9EE);
  static const Color disabled = Color(0xFFCBD5E1);

  // ─── Semantic ───────────────────────────────────────────────────────────
  static const Color success = Color(0xFF15803D);
  static const Color successLight = Color(0xFFECFDF3);
  static const Color error = Color(0xFFDC2626);
  static const Color errorLight = Color(0xFFFEF2F2);
  static const Color warning = Color(0xFFD97706);
  static const Color warningLight = Color(0xFFFFFBEB);
  static const Color info = Color(0xFF0284C7);
  static const Color infoLight = Color(0xFFF0F9FF);

  // ─── Category Colors ────────────────────────────────────────────────────
  static const Color categorySetor = Color(0xFFECFDF3);
  static const Color categoryHadiah = Color(0xFFFEF8E6);
  static const Color categoryRiwayat = Color(0xFFF1F5F9);

  // ─── Gradient ───────────────────────────────────────────────────────────
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primaryDark, primary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient goldGradient = LinearGradient(
    colors: [gold, goldDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient soilGradient = LinearGradient(
    colors: [soilMedium, soil],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
