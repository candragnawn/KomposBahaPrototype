import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/app_colors.dart';
import 'kb_icons.dart';

class KbNavItem {
  final IconData activeIcon;
  final IconData inactiveIcon;
  final KbIconType? svgIcon;
  final String label;
  final int badge;

  /// Jika true, tombol dirender menonjol bulat di tengah (gaya Duitin).
  final bool isFeatured;

  const KbNavItem({
    required this.activeIcon,
    required this.inactiveIcon,
    this.svgIcon,
    required this.label,
    this.badge = 0,
    this.isFeatured = false,
  });
}

/// Bottom navigation datar & compact dengan garis batas atas 1px (ala Shopee + Duitin).
class KbBottomNav extends StatelessWidget {
  final List<KbNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const KbBottomNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  static const double _barHeight = 54;
  static const double _overhang = 12;

  @override
  Widget build(BuildContext context) {
    final hasFeatured = items.any((e) => e.isFeatured);
    final bottomInset = MediaQuery.of(context).padding.bottom;

    if (!hasFeatured) {
      return Container(
        decoration: const BoxDecoration(
          color: AppColors.white,
          border: Border(top: BorderSide(color: AppColors.border, width: 1)),
        ),
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SizedBox(
          height: _barHeight,
          child: Row(
            children: [
              for (int i = 0; i < items.length; i++)
                _NavButton(
                  item: items[i],
                  isActive: i == currentIndex,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onTap(i);
                  },
                ),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: _barHeight + _overhang + bottomInset,
      child: Stack(
        children: [
          Positioned.fill(
            top: _overhang,
            child: Container(
              decoration: const BoxDecoration(
                color: AppColors.white,
                border: Border(top: BorderSide(color: AppColors.border, width: 1)),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (int i = 0; i < items.length; i++)
                  items[i].isFeatured
                      ? _FeaturedNavButton(
                          item: items[i],
                          isActive: i == currentIndex,
                          height: _barHeight + _overhang,
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            onTap(i);
                          },
                        )
                      : _NavButton(
                          item: items[i],
                          isActive: i == currentIndex,
                          height: _barHeight,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            onTap(i);
                          },
                        ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturedNavButton extends StatelessWidget {
  final KbNavItem item;
  final bool isActive;
  final double height;
  final VoidCallback onTap;

  const _FeaturedNavButton({
    required this.item,
    required this.isActive,
    required this.height,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: isActive,
        label: item.label,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.white,
                    border: Border.all(color: AppColors.border, width: 1),
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isActive ? AppColors.primaryDark : AppColors.primary,
                    ),
                    alignment: Alignment.center,
                    child: item.svgIcon != null
                        ? KbIcon(
                            item.svgIcon!,
                            size: 21,
                            color: AppColors.white,
                            fillColor: AppColors.white,
                            filled: true,
                          )
                        : Icon(
                            isActive ? item.activeIcon : item.inactiveIcon,
                            color: AppColors.white,
                            size: 21,
                          ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    color: isActive ? AppColors.primaryDark : AppColors.primary,
                    fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final KbNavItem item;
  final bool isActive;
  final double height;
  final VoidCallback onTap;

  const _NavButton({
    required this.item,
    required this.isActive,
    this.height = 54,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.primary : AppColors.mutedLight;
    return Expanded(
      child: Semantics(
        button: true,
        selected: isActive,
        label: item.label,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    if (item.svgIcon != null)
                      KbIcon(
                        item.svgIcon!,
                        size: 20,
                        color: color,
                        filled: isActive,
                      )
                    else
                      Icon(
                        isActive ? item.activeIcon : item.inactiveIcon,
                        color: color,
                        size: 20,
                      ),
                    if (item.badge > 0)
                      Positioned(
                        top: -4,
                        right: -9,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          constraints: const BoxConstraints(minWidth: 15),
                          decoration: BoxDecoration(
                            color: AppColors.error,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: Colors.white, width: 1.2),
                          ),
                          child: Text(
                            item.badge > 99 ? '99+' : '${item.badge}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                    color: color,
                    fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
