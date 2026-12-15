import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_assets.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/theme/card_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/services/contact_service.dart';
import '../../providers/app_provider.dart';
import '../../widgets/common/custom_button.dart';
import '../../widgets/common/kb_app_bar.dart';
import '../../widgets/common/kb_icons.dart';
import '../../widgets/common/kb_image.dart';
import '../../widgets/common/kb_widgets.dart';
import '../../widgets/order/order_widgets.dart';
import '../common/announcements_screen.dart';
import '../common/notifications_screen.dart';
import '../common/order_detail_screen.dart';
import '../shell/role_shell.dart';
import 'complaint_screens.dart';
import 'guide_screen.dart';

class WargaHomeScreen extends StatelessWidget {
  const WargaHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final u = app.currentUser;
    if (u == null) return const SizedBox.shrink();

    final shell = ShellScope.maybeOf(context);
    final now = DateTime.now();
    final active = app.activeOrdersOfWarga(u.id);
    final monthKg = app.totalKgOfWarga(u.id, month: now);
    final completedCount = app.completedCountOfWarga(u.id);
    final announcements = app.activeAnnouncements;

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        KbSliverHeader(
          title: u.name,
          subtitle: '${Fmt.greeting()} · ${Fmt.banjarLabel(u.banjar)}',
          userName: u.name,
          notifCount: app.unreadCount(u.id),
          onNotifTap: () => NotificationsScreen.open(context),
          onAvatarTap: () => shell?.goTo(4),
        ),
        SliverToBoxAdapter(
          child: KbResponsive(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Kartu Utama: Saldo Poin & Aksi Cepat (flat tajam ala blu + Duitin) ──
                  _MainBalanceCard(
                    points: u.points,
                    monthKg: monthKg,
                    monthLabel: Fmt.monthShort(now.month),
                    completedCount: completedCount,
                    onSetor: () => shell?.goTo(2),
                    onHadiah: () => shell?.goTo(3),
                    onRiwayat: () => shell?.goTo(1),
                    onPanduan: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const GuideScreen()),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // ── Kartu Kabar Desa satu baris (ala blu Highlight) ──
                  if (announcements.isNotEmpty) ...[
                    _HighlightAnnouncementTile(
                      count: announcements.length,
                      latestTitle: announcements.first.title,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const AnnouncementsScreen()),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ] else
                    const SizedBox(height: 6),

                  // ── Spesial Untukmu — kartu bergambar horizontal ala blu ──
                  const SectionHeader(title: 'Spesial untukmu'),
                  SizedBox(
                    height: 114,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      children: [
                        _PromoBannerCard(
                          imagePath: AppAssets.bannerBonusPoin,
                          tag: 'BONUS POIN',
                          title: 'Bonus +${app.settings.bonusPoints} poin',
                          subtitle: 'Setor ≥ ${Fmt.kg(app.settings.bonusMinKg)} kg kompos baik',
                          fallbackColor: AppColors.primaryDark,
                          onTap: () => shell?.goTo(2),
                        ),
                        const SizedBox(width: 8),
                        _PromoBannerCard(
                          imagePath: AppAssets.bannerPanduanKompos,
                          tag: 'PANDUAN',
                          title: 'Kompos matang\n& bebas plastik',
                          subtitle: 'Lihat syarat diterima TPS 3R',
                          fallbackColor: const Color(0xFF115E59),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const GuideScreen()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _PromoBannerCard(
                          imagePath: AppAssets.bannerTukarHadiah,
                          tag: 'HADIAH DESA',
                          title: 'Tukar poin jadi\nsembako & kebutuhan',
                          subtitle: 'Katalog hadiah Kantor Desa',
                          fallbackColor: const Color(0xFF78350F),
                          onTap: () => shell?.goTo(3),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ── Penjemputan Aktif ──
                  SectionHeader(
                    title: 'Penjemputan aktif',
                    actionLabel: active.isEmpty ? null : 'Semua',
                    onAction: () => shell?.goTo(1),
                  ),
                  if (active.isEmpty)
                    _CompactEmptyPickup(onSetor: () => shell?.goTo(2))
                  else
                    for (final o in active) ...[
                      OrderCard(order: o, onTap: () => OrderDetailScreen.open(context, o.id)),
                      const SizedBox(height: 8),
                    ],
                  const SizedBox(height: 14),

                  // ── Layanan & Bantuan (ikon duotone seragam, border 1px) ──
                  const SectionHeader(title: 'Informasi & Bantuan'),
                  Container(
                    decoration: AppCardTheme.card(),
                    child: Column(
                      children: [
                        _CleanMenuRow(
                          icon: KbIconType.book,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.categorySetor,
                          title: 'Panduan membuat kompos',
                          subtitle: 'Syarat mutu agar diterima TPS 3R',
                          badge: 'Penting',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const GuideScreen()),
                          ),
                        ),
                        const Divider(height: 1, indent: 54),
                        _CleanMenuRow(
                          icon: KbIconType.megaphone,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.primarySurface,
                          title: 'Pengumuman desa',
                          subtitle: '${announcements.length} kabar & jadwal terbaru',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const AnnouncementsScreen()),
                          ),
                        ),
                        const Divider(height: 1, indent: 54),
                        _CleanMenuRow(
                          icon: KbIconType.feedback,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.primarySurface,
                          title: 'Pengaduan & saran',
                          subtitle: 'Laporkan kendala penjemputan atau poin',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const ComplaintListScreen()),
                          ),
                        ),
                        const Divider(height: 1, indent: 54),
                        _CleanMenuRow(
                          icon: KbIconType.chat,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.categorySetor,
                          title: 'Hubungi Admin Desa',
                          subtitle: 'Bantuan langsung lewat WhatsApp',
                          onTap: () => ContactService.whatsapp(
                            app.settings.adminPhone,
                            message: 'Halo Admin Desa, saya ${u.name} warga ${Fmt.banjarLabel(u.banjar)}.',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // ── Info Tarif Ringkas ──
                  Text(
                    'Tarif: ${app.settings.pointsPerKg} poin/kg · Bonus +${app.settings.bonusPoints} poin untuk setoran ≥ ${Fmt.kg(app.settings.bonusMinKg)} kg',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Kartu saldo poin & 4 aksi cepat (flat 1px border, ikon duotone seragam ala blu).
class _MainBalanceCard extends StatelessWidget {
  final int points;
  final double monthKg;
  final String monthLabel;
  final int completedCount;
  final VoidCallback onSetor;
  final VoidCallback onHadiah;
  final VoidCallback onRiwayat;
  final VoidCallback onPanduan;

  const _MainBalanceCard({
    required this.points,
    required this.monthKg,
    required this.monthLabel,
    required this.completedCount,
    required this.onSetor,
    required this.onHadiah,
    required this.onRiwayat,
    required this.onPanduan,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppCardTheme.card(),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Inner panel abu-dingin lembut (ala bluAccount)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const KbIcon(
                      KbIconType.coin,
                      size: 18,
                      color: AppColors.goldDark,
                      fillColor: AppColors.gold,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Saldo Poin Kompos',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.dark,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: onHadiah,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Tukar', style: AppTypography.labelMedium),
                              const Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.primary),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      Fmt.number(points),
                      style: AppTypography.displayLarge.copyWith(
                        fontSize: 24,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'poin',
                      style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Divider(height: 1, color: AppColors.primaryBorder),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _MiniMetric(
                        label: 'Kompos $monthLabel',
                        value: '${Fmt.kg(monthKg)} kg',
                      ),
                    ),
                    Container(width: 1, height: 22, color: AppColors.primaryBorder),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: _MiniMetric(
                          label: 'Setoran selesai',
                          value: '$completedCount kali',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 4 Aksi Cepat — 1 keluarga warna hijau emerald
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _QuickActionItem(
                    materialIcon: Icons.recycling_rounded,
                    label: 'Setor',
                    onTap: onSetor,
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1, indent: 6, endIndent: 6, color: AppColors.border),
                Expanded(
                  child: _QuickActionItem(
                    icon: KbIconType.gift,
                    label: 'Hadiah',
                    onTap: onHadiah,
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1, indent: 6, endIndent: 6, color: AppColors.border),
                Expanded(
                  child: _QuickActionItem(
                    icon: KbIconType.history,
                    label: 'Riwayat',
                    onTap: onRiwayat,
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1, indent: 6, endIndent: 6, color: AppColors.border),
                Expanded(
                  child: _QuickActionItem(
                    icon: KbIconType.book,
                    label: 'Panduan',
                    onTap: onPanduan,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  final String label;
  final String value;

  const _MiniMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTypography.bodySmall),
        const SizedBox(height: 2),
        Text(value, style: AppTypography.titleSmall),
      ],
    );
  }
}

class _QuickActionItem extends StatelessWidget {
  final KbIconType? icon;
  final IconData? materialIcon;
  final String label;
  final VoidCallback onTap;

  const _QuickActionItem({
    this.icon,
    this.materialIcon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null)
                KbIcon(icon!, color: AppColors.primary, size: 20)
              else if (materialIcon != null)
                Icon(materialIcon, color: AppColors.primary, size: 20),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.dark,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kartu pengumuman satu baris (ala "Informasi Penting" di blu Highlight).
class _HighlightAnnouncementTile extends StatelessWidget {
  final int count;
  final String latestTitle;
  final VoidCallback onTap;

  const _HighlightAnnouncementTile({
    required this.count,
    required this.latestTitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppCardTheme.card(),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppCardTheme.radiusMedium),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.primarySurface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: const KbIcon(KbIconType.megaphone, size: 17, color: AppColors.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Kabar Desa ($count)', style: AppTypography.titleSmall),
                      const SizedBox(height: 1),
                      Text(
                        latestTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right_rounded, color: AppColors.muted, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tampilan kosong penjemputan yang ringkas dan langsung aksi.
class _CompactEmptyPickup extends StatelessWidget {
  final VoidCallback onSetor;

  const _CompactEmptyPickup({required this.onSetor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: AppCardTheme.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 46,
                  height: 46,
                  color: AppColors.categorySetor,
                  child: const KbImage(
                    AppAssets.illPickupEmpty,
                    fit: BoxFit.cover,
                    fallback: Center(
                      child: KbIcon(KbIconType.truck, color: AppColors.primary, size: 22),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Belum ada penjemputan aktif', style: AppTypography.titleSmall),
                    const SizedBox(height: 1),
                    Text(
                      'Kompos sudah siap? Ajukan jadwal jemput driver desa.',
                      style: AppTypography.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          KbButton(
            label: 'Setor Kompos Sekarang',
            icon: Icons.recycling_rounded,
            compact: true,
            onPressed: onSetor,
          ),
        ],
      ),
    );
  }
}

/// Baris menu bersih untuk daftar Informasi & Bantuan.
class _CleanMenuRow extends StatelessWidget {
  final KbIconType icon;
  final Color iconColor;
  final Color iconBg;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback onTap;

  const _CleanMenuRow({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(7),
                ),
                alignment: Alignment.center,
                child: KbIcon(icon, color: iconColor, size: 17),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: AppTypography.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (badge != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.categorySetor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              badge!,
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.primaryDark,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: AppTypography.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, color: AppColors.mutedLight, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kartu banner bergambar horizontal (ala "Spesial Untukmu" di blu).
class _PromoBannerCard extends StatelessWidget {
  final String imagePath;
  final String tag;
  final String title;
  final String subtitle;
  final Color fallbackColor;
  final VoidCallback onTap;

  const _PromoBannerCard({
    required this.imagePath,
    required this.tag,
    required this.title,
    required this.subtitle,
    required this.fallbackColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Material(
          color: fallbackColor,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                KbImage(
                  imagePath,
                  fit: BoxFit.cover,
                  fallback: ColoredBox(color: fallbackColor),
                ),
                // Scrim halus di sisi kiri agar teks putih tetap tajam terbaca
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      stops: const [0.0, 0.58, 1.0],
                      colors: [
                        Colors.black.withValues(alpha: 0.58),
                        Colors.black.withValues(alpha: 0.28),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          tag,
                          style: AppTypography.labelSmall.copyWith(
                            color: Colors.white,
                            fontSize: 9.5,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const Spacer(),
                      SizedBox(
                        width: 136,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.titleSmall.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            height: 1.22,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      SizedBox(
                        width: 140,
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodySmall.copyWith(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ],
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
