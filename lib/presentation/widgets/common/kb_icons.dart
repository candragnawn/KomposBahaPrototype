import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../core/constants/app_colors.dart';

enum KbIconType {
  home,
  history,
  compost,
  gift,
  book,
  user,
  bell,
  megaphone,
  truck,
  coin,
  feedback,
  chat,
}

/// Ikon vektor SVG custom bergaya duotone tipis (1.75px stroke + tint halus),
/// menggantikan ikon bawaan Material yang terlalu tebal/generik.
class KbIcon extends StatelessWidget {
  final KbIconType type;
  final double size;
  final Color color;
  final Color? fillColor;
  final bool filled;

  const KbIcon(
    this.type, {
    super.key,
    this.size = 22,
    this.color = AppColors.primary,
    this.fillColor,
    this.filled = true,
  });

  static String _hex(Color c) {
    final r = (c.r * 255).round().toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255).round().toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255).round().toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  @override
  Widget build(BuildContext context) {
    final stroke = _hex(color);
    final tint = _hex(fillColor ?? color);
    final fillOpacity = filled ? '0.16' : '0';

    final svg = switch (type) {
      KbIconType.home => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M4 10.5L12 4L20 10.5V19C20 19.8284 19.3284 20.5 18.5 20.5H5.5C4.67157 20.5 4 19.8284 4 19V10.5Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M9.5 20.5V14.5C9.5 13.9477 9.94772 13.5 10.5 13.5H13.5C14.0523 13.5 14.5 13.9477 14.5 14.5V20.5" stroke="$stroke" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>
</svg>''',
      KbIconType.history => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M6 3.5H18C18.8284 3.5 19.5 4.17157 19.5 5V20.5L16.5 18.5L14 20.5L12 18.5L10 20.5L7.5 18.5L4.5 20.5V5C4.5 4.17157 5.17157 3.5 6 3.5Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M8.5 8.5H15.5M8.5 12.5H13.5" stroke="$stroke" stroke-width="1.75" stroke-linecap="round"/>
</svg>''',
      KbIconType.compost => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M19.5 4.5C14 4.5 9.5 6.8 7.5 11.2C6.4 13.6 6.8 16.3 8.5 18C10.2 19.7 12.9 20.1 15.3 19C18.5 17.5 19.8 13 19.5 4.5Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M5 20C6.5 16.5 9.5 13.5 14.5 10.5" stroke="$stroke" stroke-width="1.75" stroke-linecap="round"/>
</svg>''',
      KbIconType.gift => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <rect x="4" y="8.5" width="16" height="4" rx="1.2" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <path d="M5.5 12.5H18.5V19C18.5 19.8284 17.8284 20.5 17 20.5H7C6.17157 20.5 5.5 19.8284 5.5 19V12.5Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <path d="M12 8.5V20.5" stroke="$stroke" stroke-width="1.75"/>
  <path d="M12 8.5H8.8C7.53 8.5 6.5 7.47 6.5 6.2C6.5 4.93 7.53 3.9 8.8 3.9C10.6 3.9 12 6.2 12 8.5Z" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <path d="M12 8.5H15.2C16.47 8.5 17.5 7.47 17.5 6.2C17.5 4.93 16.47 3.9 15.2 3.9C13.4 3.9 12 6.2 12 8.5Z" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
</svg>''',
      KbIconType.book => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M3.5 5.5C3.5 4.94772 3.94772 4.5 4.5 4.5H9.5C10.8807 4.5 12 5.61929 12 7V19.5C12 18.3954 11.1046 17.5 10 17.5H4.5C3.94772 17.5 3.5 17.0523 3.5 16.5V5.5Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <path d="M20.5 5.5C20.5 4.94772 20.0523 4.5 19.5 4.5H14.5C13.1193 4.5 12 5.61929 12 7V19.5C12 18.3954 12.8954 17.5 14 17.5H19.5C20.0523 17.5 20.5 17.0523 20.5 16.5V5.5Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
</svg>''',
      KbIconType.user => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <circle cx="12" cy="8" r="3.75" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75"/>
  <path d="M5 19.5C5.6 16.4 8.3 14.5 12 14.5C15.7 14.5 18.4 16.4 19 19.5" stroke="$stroke" stroke-width="1.75" stroke-linecap="round"/>
</svg>''',
      KbIconType.bell => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M18 10C18 6.68629 15.3137 4 12 4C8.68629 4 6 6.68629 6 10V14.2L4.4 16.4C4.07 16.86 4.4 17.5 4.96 17.5H19.04C19.6 17.5 19.93 16.86 19.6 16.4L18 14.2V10Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <path d="M10 17.5C10.25 19.05 11.05 20 12 20C12.95 20 13.75 19.05 14 17.5" stroke="$stroke" stroke-width="1.75" stroke-linecap="round"/>
</svg>''',
      KbIconType.megaphone => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M18.5 5.2L8.5 9H5.5C4.67157 9 4 9.67157 4 10.5V13.5C4 14.3284 4.67157 15 5.5 15H8.5L18.5 18.8C19.15 19.05 19.85 18.57 19.85 17.87V6.13C19.85 5.43 19.15 4.95 18.5 5.2Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <path d="M8.5 15L9.8 19.2C10.02 19.92 10.95 20.1 11.42 19.52L12.6 18" stroke="$stroke" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>
</svg>''',
      KbIconType.truck => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M3.5 7C3.5 6.17157 4.17157 5.5 5 5.5H14.5V16.5H3.5V7Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <path d="M14.5 9H18.2L20.5 11.8V16.5H14.5V9Z" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <circle cx="7.5" cy="17.5" r="2" fill="#FFFFFF" stroke="$stroke" stroke-width="1.75"/>
  <circle cx="17.5" cy="17.5" r="2" fill="#FFFFFF" stroke="$stroke" stroke-width="1.75"/>
</svg>''',
      KbIconType.coin => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <circle cx="12" cy="12" r="8.5" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75"/>
  <path d="M12 7.5L13.3 10.2L16.3 10.6L14.1 12.7L14.6 15.7L12 14.3L9.4 15.7L9.9 12.7L7.7 10.6L10.7 10.2L12 7.5Z" fill="$stroke"/>
</svg>''',
      KbIconType.feedback => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M5.5 5H18.5C19.3284 5 20 5.67157 20 6.5V15.5C20 16.3284 19.3284 17 18.5 17H9L5 20V17H5.5C4.67157 17 4 16.3284 4 15.5V6.5C4 5.67157 4.67157 5 5.5 5Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <path d="M8.5 9.5H15.5M8.5 13H12.5" stroke="$stroke" stroke-width="1.75" stroke-linecap="round"/>
</svg>''',
      KbIconType.chat => '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M12 4C7.58172 4 4 7.35786 4 11.5C4 13.15 4.57 14.67 5.53 15.9L4.5 19.5L8.35 18.55C9.47 18.85 10.7 19 12 19C16.4183 19 20 15.6421 20 11.5C20 7.35786 16.4183 4 12 4Z" fill="$tint" fill-opacity="$fillOpacity" stroke="$stroke" stroke-width="1.75" stroke-linejoin="round"/>
  <circle cx="9.2" cy="11.5" r="1" fill="$stroke"/>
  <circle cx="12" cy="11.5" r="1" fill="$stroke"/>
  <circle cx="14.8" cy="11.5" r="1" fill="$stroke"/>
</svg>''',
    };

    return SvgPicture.string(svg, width: size, height: size);
  }
}
