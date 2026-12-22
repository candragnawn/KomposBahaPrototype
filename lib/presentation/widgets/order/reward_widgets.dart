import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_assets.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/reward_model.dart';
import '../../../data/models/user_model.dart';
import '../../providers/app_provider.dart';
import '../common/custom_button.dart';
import '../common/kb_image.dart';
import '../common/kb_widgets.dart';

/// Mencocokkan nama hadiah ke aset gambar PNG lokal (null jika belum punya aset PNG).
String? rewardAssetOf(Reward r) {
  final lower = r.name.toLowerCase();
  if (lower.contains('beras')) return AppAssets.rewardBeras;
  if (lower.contains('minyak')) return AppAssets.rewardMinyak;
  if (lower.contains('gula')) return AppAssets.rewardGula;
  if (lower.contains('telur')) return AppAssets.rewardTelur;
  if (lower.contains('kopi')) return AppAssets.rewardKopi;
  if (lower.contains('cuci piring') || lower.contains('piring')) return AppAssets.rewardSabunCuci;
  if (lower.contains('sabun')) return AppAssets.rewardSabunMandi;
  return null;
}

/// Ikon khusus untuk hadiah yang memakai tampilan ikon (mis. deterjen, pembersih, atau hadiah kustom).
IconData rewardIconOf(Reward r) {
  final lower = r.name.toLowerCase();
  if (lower.contains('deterjen') || lower.contains('detergen') || lower.contains('cuci baju')) {
    return Icons.local_laundry_service_rounded;
  }
  if (lower.contains('pembersih') || lower.contains('lantai')) {
    return Icons.cleaning_services_rounded;
  }
  return r.icon;
}

/// Thumbnail hadiah: menampilkan gambar PNG jika tersedia, atau ikon kategori.
class RewardThumbnail extends StatelessWidget {
  final Reward reward;
  final double size;
  final double radius;

  const RewardThumbnail({
    super.key,
    required this.reward,
    this.size = 50,
    this.radius = 8,
  });

  @override
  Widget build(BuildContext context) {
    final asset = rewardAssetOf(reward);
    final fallback = Icon(rewardIconOf(reward), color: reward.tone, size: size * 0.45);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size,
        height: size,
        color: reward.toneLight,
        child: asset != null
            ? KbImage(asset, fit: BoxFit.cover, fallback: fallback)
            : Center(child: fallback),
      ),
    );
  }
}

/// Tiket kode penukaran — ditunjukkan ke petugas Kantor Desa.
Future<void> showRedemptionTicket(BuildContext context, Redemption r) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final app = ctx.watch<AppProvider>();
      final current = app.redemptions.firstWhere((e) => e.id == r.id, orElse: () => r);
      final me = app.currentUser;
      final canCancel = current.status == RedemptionStatus.menunggu && me?.role == UserRole.warga;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Kode penukaran', style: AppTypography.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: current.status == RedemptionStatus.menunggu ? AppColors.goldLight : AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: current.status == RedemptionStatus.menunggu
                        ? AppColors.gold.withValues(alpha: 0.55)
                        : AppColors.border,
                  ),
                ),
                child: Column(
                  children: [
                    Text(current.rewardName, style: AppTypography.titleMedium, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: SelectableText(
                        current.code,
                        style: AppTypography.displayMedium.copyWith(
                          letterSpacing: 3,
                          color: AppColors.primaryDark,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    StatusPill(label: current.status.label, color: current.status.color, background: Colors.white),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              InfoRow(label: 'Harga', value: '${Fmt.number(current.price)} poin'),
              InfoRow(label: 'Ditukar', value: Fmt.dateTime(current.createdAt)),
              if (current.status == RedemptionStatus.menunggu)
                InfoRow(label: 'Berlaku sampai', value: Fmt.date(current.expiresAt), valueColor: AppColors.error),
              if (current.completedAt != null && current.status == RedemptionStatus.diambil)
                InfoRow(label: 'Diambil', value: Fmt.dateTime(current.completedAt!)),
              const SizedBox(height: 12),
              if (current.status == RedemptionStatus.menunggu)
                InfoBanner(
                  title: 'Cara mengambil hadiah',
                  message: '1. Datang ke ${app.settings.officeAddress.split(',').first}.\n'
                      '2. Tunjukkan kode ini dan KTP kepada petugas.\n'
                      '3. Jam layanan: ${app.settings.officeHours}.',
                ),
              const SizedBox(height: 16),
              KbButton(
                label: 'Salin kode',
                icon: Icons.copy_rounded,
                variant: KbButtonVariant.soft,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: current.code));
                  showKbSnack(ctx, 'Kode disalin');
                },
              ),
              if (canCancel) ...[
                const SizedBox(height: 10),
                KbButton(
                  label: 'Batalkan penukaran',
                  icon: Icons.undo_rounded,
                  variant: KbButtonVariant.ghost,
                  onPressed: () async {
                    final ok = await showConfirmDialog(
                      ctx,
                      title: 'Batalkan penukaran?',
                      message: '${Fmt.number(current.price)} poin akan dikembalikan ke saldo Anda.',
                      confirmLabel: 'Ya, batalkan',
                      danger: true,
                    );
                    if (!ok || !ctx.mounted) return;
                    final err = await ctx.read<AppProvider>().cancelRedemption(current.id);
                    if (!ctx.mounted) return;
                    if (err != null) {
                      showKbSnack(ctx, err, error: true);
                    } else {
                      Navigator.of(ctx).pop();
                      if (context.mounted) {
                        showKbSnack(context, 'Penukaran dibatalkan, poin dikembalikan');
                      }
                    }
                  },
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// Kartu tiket kecil (kode aktif).
class RedemptionTicketCard extends StatelessWidget {
  final Redemption redemption;
  final VoidCallback onTap;
  const RedemptionTicketCard({super.key, required this.redemption, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = redemption;
    final daysLeft = r.expiresAt.difference(DateTime.now()).inDays;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.65), width: 1.2),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.goldLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.confirmation_number_outlined, color: AppColors.goldDark, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.rewardName, style: AppTypography.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(
                        r.code,
                        style: AppTypography.titleLarge.copyWith(
                          letterSpacing: 1.5,
                          color: AppColors.primaryDark,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        daysLeft <= 0 ? 'Berakhir hari ini' : 'Berlaku $daysLeft hari lagi',
                        style: AppTypography.bodySmall.copyWith(color: AppColors.goldText),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.qr_code_2_rounded, color: AppColors.dark, size: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
