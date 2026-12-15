import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/formatters.dart';
import 'custom_button.dart';
import 'kb_icons.dart';

/// AppBar standar (halaman turunan) — ringkas, bersih, dengan garis bawah 1px.
class KbAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final bool showBack;
  final Widget? trailing;
  final Color backgroundColor;

  const KbAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.showBack = true,
    this.trailing,
    this.backgroundColor = AppColors.white,
  });

  @override
  Size get preferredSize => const Size.fromHeight(50);

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Container(
      height: preferredSize.height + MediaQuery.of(context).padding.top,
      padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
      decoration: BoxDecoration(
        color: backgroundColor,
        border: const Border(bottom: BorderSide(color: AppColors.border, width: 1)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: showBack && canPop
                ? Center(
                    child: Semantics(
                      button: true,
                      label: 'Kembali',
                      child: InkWell(
                        onTap: () => Navigator.of(context).maybePop(),
                        borderRadius: BorderRadius.circular(8),
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: AppColors.dark),
                        ),
                      ),
                    ),
                  )
                : null,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: AppTypography.titleLarge,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: AppTypography.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 48,
            child: trailing == null ? null : Center(child: trailing),
          ),
        ],
      ),
    );
  }
}

/// Header utama tab (SliverAppBar) — ringkas dan bersih ala blu/Duitin.
class KbSliverHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final String userName;
  final int notifCount;
  final VoidCallback? onNotifTap;
  final VoidCallback? onAvatarTap;
  final Widget? trailing;

  const KbSliverHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.userName,
    this.notifCount = 0,
    this.onNotifTap,
    this.onAvatarTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: const Color(0xFF0A5A38),
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      toolbarHeight: 48 + 20 * scale,
      flexibleSpace: ClipRect(
        child: CustomPaint(
          painter: _HeaderWavePainter(),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: onAvatarTap,
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.08),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        Fmt.initials(userName),
                        style: AppTypography.labelMedium.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppTypography.titleLarge.copyWith(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subtitle,
                          style: AppTypography.bodySmall.copyWith(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: 11.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (trailing != null) ...[trailing!, const SizedBox(width: 8)],
                  if (onNotifTap != null)
                    KbIconButton(
                      icon: Icons.notifications_none_rounded,
                      svgIcon: KbIconType.bell,
                      size: 36,
                      color: Colors.white,
                      background: Colors.white.withValues(alpha: 0.14),
                      borderColor: Colors.white.withValues(alpha: 0.32),
                      tooltip: 'Notifikasi',
                      showDot: notifCount > 0,
                      onTap: onNotifTap,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Latar gelombang hijau emerald berlapis halus untuk header utama.
class _HeaderWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. Gradien dasar emerald dalam ke emerald segar
    final basePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF074D30),
          Color(0xFF0D6942),
          Color(0xFF158352),
        ],
        stops: [0.0, 0.55, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    // 2. Gelombang diagonal utama (kanan atas melengkung ke kiri bawah)
    final wave1 = Path()
      ..moveTo(size.width * 0.88, 0)
      ..cubicTo(
        size.width * 0.66,
        size.height * 0.36,
        size.width * 0.42,
        size.height * 0.72,
        0,
        size.height * 0.90,
      )
      ..lineTo(0, size.height)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width, 0)
      ..close();

    final wave1Paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          const Color(0xFF1EA366).withValues(alpha: 0.42),
          const Color(0xFF158352).withValues(alpha: 0.18),
        ],
      ).createShader(rect);
    canvas.drawPath(wave1, wave1Paint);

    // 3. Gelombang bawah lembut naik dari kiri bawah ke kanan tengah
    final wave2 = Path()
      ..moveTo(0, size.height * 0.82)
      ..cubicTo(
        size.width * 0.28,
        size.height * 1.04,
        size.width * 0.68,
        size.height * 0.74,
        size.width,
        size.height * 0.44,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final wave2Paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        colors: [
          const Color(0xFF28B874).withValues(alpha: 0.24),
          const Color(0xFF1C9A5F).withValues(alpha: 0.34),
        ],
      ).createShader(rect);
    canvas.drawPath(wave2, wave2Paint);

    // 4. Kilau halus di tepi kanan bawah untuk kedalaman
    final wave3 = Path()
      ..moveTo(size.width * 0.52, size.height)
      ..quadraticBezierTo(
        size.width * 0.82,
        size.height * 0.72,
        size.width,
        size.height * 0.62,
      )
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      wave3,
      Paint()..color = const Color(0xFF34D388).withValues(alpha: 0.14),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
