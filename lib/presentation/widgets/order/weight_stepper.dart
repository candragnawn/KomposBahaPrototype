import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/formatters.dart';

/// Pengatur berat dengan tombol − / + besar (tanpa perlu mengetik).
class WeightStepper extends StatelessWidget {
  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final double step;
  final String unit;

  const WeightStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = 100,
    this.step = 1,
    this.unit = 'kg',
  });

  void _set(double v) {
    final clamped = v.clamp(min, max).toDouble();
    if (clamped != value) {
      HapticFeedback.selectionClick();
      onChanged(clamped);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _RoundButton(icon: Icons.remove_rounded, onTap: value > min ? () => _set(value - step) : null, label: 'Kurangi'),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      Fmt.kg(value),
                      style: AppTypography.displayLarge.copyWith(
                        fontSize: 24,
                        color: AppColors.primaryDark,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(unit, style: AppTypography.bodySmall),
                  ],
                ),
              ),
              _RoundButton(icon: Icons.add_rounded, onTap: value < max ? () => _set(value + step) : null, label: 'Tambah'),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final q in const [5.0, 10.0, 15.0, 20.0, 30.0])
                if (q >= min && q <= max)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: GestureDetector(
                        onTap: () => _set(q),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: value == q ? AppColors.primary : AppColors.primarySurface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: value == q ? AppColors.primary : AppColors.border,
                            ),
                          ),
                          child: Text(
                            '${Fmt.kg(q)} $unit',
                            maxLines: 1,
                            style: AppTypography.labelSmall.copyWith(
                              fontSize: 11,
                              color: value == q ? Colors.white : AppColors.dark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String label;
  const _RoundButton({required this.icon, required this.onTap, required this.label});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: enabled ? AppColors.primary : AppColors.disabled,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(icon, color: Colors.white, size: 18),
          ),
        ),
      ),
    );
  }
}
