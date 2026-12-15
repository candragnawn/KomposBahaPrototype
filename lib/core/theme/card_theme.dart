import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// KOMPOS BAHA Card Theme — 100% flat & tajam dengan border 1px (tanpa blur)
// ─────────────────────────────────────────────────────────────────────────────

class AppCardTheme {
  AppCardTheme._();

  static const double radiusSmall = 6.0;
  static const double radiusMedium = 10.0;
  static const double radiusLarge = 12.0;
  static const double radiusXL = 14.0;

  /// Kartu standar — putih murni, border 1px tajam, tanpa shadow blur.
  static BoxDecoration card() => BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(radiusMedium),
        border: Border.all(color: AppColors.border, width: 1),
      );

  /// Kartu dengan warna latar lembut tanpa shadow.
  static BoxDecoration tinted({required Color color, Color? borderColor}) => BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radiusMedium),
        border: Border.all(color: borderColor ?? AppColors.border, width: 1),
      );

  /// Kartu hero — hijau gelap tegas tanpa blur berlebihan.
  static BoxDecoration heroCard() => BoxDecoration(
        color: AppColors.primaryDark,
        borderRadius: BorderRadius.circular(radiusLarge),
      );

  /// Kartu emas — untuk saldo poin & hadiah (datar, border tipis).
  static BoxDecoration goldCard() => BoxDecoration(
        color: AppColors.goldLight,
        borderRadius: BorderRadius.circular(radiusLarge),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.4), width: 1),
      );

  /// Kartu statistik ringkasan — bersih dengan border tipis 1px.
  static BoxDecoration statsCard() => BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(radiusMedium),
        border: Border.all(color: AppColors.border, width: 1),
      );
}
