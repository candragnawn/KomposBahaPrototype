import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/constants/app_typography.dart';
import 'kb_icons.dart';

enum KbButtonVariant { primary, secondary, danger, gold, ghost, soft }

/// Tombol utama Kompos Baha — besar, jelas, mudah ditekan.
class KbButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final KbButtonVariant variant;
  final IconData? icon;
  final bool loading;
  final bool expand;
  final bool compact;

  const KbButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = KbButtonVariant.primary,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null || loading;

    final (Color bg, Color fg, Color? border) = switch (variant) {
      KbButtonVariant.primary => (AppColors.primary, AppColors.white, null),
      KbButtonVariant.secondary => (AppColors.white, AppColors.primary, AppColors.primary),
      KbButtonVariant.danger => (AppColors.white, AppColors.error, AppColors.border),
      KbButtonVariant.gold => (AppColors.gold, AppColors.dark, null),
      KbButtonVariant.ghost => (Colors.transparent, AppColors.primary, null),
      KbButtonVariant.soft => (AppColors.primarySurface, AppColors.primaryDark, null),
    };

    final height = compact ? 38.0 : AppSpacing.buttonHeight;
    final textStyle = (compact ? AppTypography.buttonSmall : AppTypography.button)
        .copyWith(color: disabled ? AppColors.muted : fg);

    final content = loading
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2.2, color: fg),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: compact ? 16 : 18, color: disabled ? AppColors.muted : fg),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  style: textStyle,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );

    final button = Material(
      color: disabled && variant != KbButtonVariant.ghost ? AppColors.disabled : bg,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: disabled
            ? null
            : () {
                HapticFeedback.lightImpact();
                onPressed!();
              },
        child: Container(
          constraints: BoxConstraints(minHeight: height),
          padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16, vertical: 8),
          decoration: border == null || disabled
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: border,
                    width: variant == KbButtonVariant.secondary ? 1.5 : 1,
                  ),
                ),
          alignment: Alignment.center,
          child: content,
        ),
      ),
    );

    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Tombol ikon bersih dengan border tipis 1px (tanpa shadow blur).
class KbIconButton extends StatelessWidget {
  final IconData icon;
  final KbIconType? svgIcon;
  final VoidCallback? onTap;
  final Color color;
  final Color background;
  final Color? borderColor;
  final bool showDot;
  final String? tooltip;
  final double size;

  const KbIconButton({
    super.key,
    required this.icon,
    this.svgIcon,
    this.onTap,
    this.color = AppColors.dark,
    this.background = AppColors.surface,
    this.borderColor,
    this.showDot = false,
    this.tooltip,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final child = GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor ?? AppColors.border, width: 1),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (svgIcon != null)
              KbIcon(svgIcon!, color: color, size: 18, filled: false)
            else
              Icon(icon, color: color, size: 18),
            if (showDot)
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: AppColors.error,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return tooltip == null ? child : Tooltip(message: tooltip!, child: child);
  }
}
