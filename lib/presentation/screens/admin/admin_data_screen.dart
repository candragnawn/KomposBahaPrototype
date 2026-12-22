import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/config/app_config.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../data/seed/seed_data.dart';
import '../../providers/app_provider.dart';
import '../../widgets/common/custom_button.dart';
import '../../widgets/common/kb_app_bar.dart';
import '../../widgets/common/kb_widgets.dart';
import '../app_root.dart';

/// Data contoh & reset data (Admin).
/// Pada mode produksi / Supabase, fitur demo, reset data, dan daftar kredensial
/// bawaan disembunyikan demi keamanan operasional.
class AdminDataScreen extends StatelessWidget {
  const AdminDataScreen({super.key});

  Future<void> _loadDemo(BuildContext context) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Isi data contoh?',
      message:
          'Menambahkan 7 warga contoh (mewakili 7 Banjar Dinas) beserta riwayat setoran, poin, pengaduan, dan penukaran. '
          'Cocok untuk latihan atau presentasi. Data asli tidak dihapus.',
      confirmLabel: 'Ya, isi data contoh',
      icon: Icons.science_rounded,
    );
    if (!ok || !context.mounted) return;
    final added = await context.read<AppProvider>().loadDemoData();
    if (!context.mounted) return;
    showKbSnack(
      context,
      added == 0
          ? 'Data contoh sudah pernah dimuat.'
          : '$added warga contoh berhasil ditambahkan.',
      error: added == 0,
    );
  }

  Future<void> _reset(BuildContext context) async {
    final ok1 = await showConfirmDialog(
      context,
      title: 'Hapus SEMUA data?',
      message:
          'Semua warga, setoran, poin, penukaran, pengaduan, dan pengaturan akan dihapus permanen.',
      confirmLabel: 'Lanjutkan',
      danger: true,
    );
    if (!ok1 || !context.mounted) return;
    final ok2 = await showConfirmDialog(
      context,
      title: 'Yakin? Tidak bisa dibatalkan',
      message:
          'Aplikasi akan kembali seperti baru dipasang dan Anda akan keluar dari akun.',
      confirmLabel: 'Ya, hapus semua',
      danger: true,
    );
    if (!ok2 || !context.mounted) return;
    final app = context.read<AppProvider>();
    popToRoot(context);
    await app.resetAllData();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final isProdOrServer = AppConfig.isProd || app.isRemote;

    return Scaffold(
      appBar: const KbAppBar(title: 'Data aplikasi'),
      body: KbScrollPage(
        children: [
          KbCard(
            child: Column(
              children: [
                InfoRow(label: 'Pengguna', value: '${app.users.length}'),
                InfoRow(label: 'Setoran', value: '${app.orders.length}'),
                InfoRow(label: 'Hadiah', value: '${app.rewards.length}'),
                InfoRow(label: 'Penukaran', value: '${app.redemptions.length}'),
                InfoRow(label: 'Pengaduan', value: '${app.complaints.length}'),
                InfoRow(
                  label: 'Pengumuman',
                  value: '${app.announcements.length}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (isProdOrServer) ...[
            const InfoBanner.success(
              title: 'Terhubung ke server Desa Baha',
              message:
                  'Data tersimpan aman di server bersama (Supabase PostgreSQL) dengan enkripsi dan kontrol akses per peran. '
                  'Fitur data contoh dan reset lokal dinonaktifkan pada mode produksi.',
            ),
          ] else ...[
            const InfoBanner(
              title: 'Penyimpanan lokal (mode pengembangan)',
              message:
                  'Data tersimpan di perangkat ini untuk pengujian. Hubungkan Supabase via --dart-define agar semua perangkat memakai data yang sama.',
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Akun bawaan (dev)'),
            KbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const InfoRow(
                    label: 'Admin Desa',
                    value: DefaultAccounts.adminPhone,
                  ),
                  const InfoRow(
                    label: 'Petugas TPS 3R',
                    value: DefaultAccounts.tpsPhone,
                  ),
                  const InfoRow(
                    label: 'Driver 1',
                    value: DefaultAccounts.driver1Phone,
                  ),
                  const InfoRow(
                    label: 'Driver 2',
                    value: DefaultAccounts.driver2Phone,
                  ),
                  const InfoRow(
                    label: 'Warga contoh',
                    value: DefaultAccounts.demoWargaPhone,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Hanya aktif pada mode pengembangan (dev). Akun default ini tidak pernah dibuat pada build produksi.',
                    style: AppTypography.bodySmall.copyWith(color: AppColors.error),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            KbButton(
              label: 'Isi data contoh',
              icon: Icons.science_rounded,
              variant: KbButtonVariant.secondary,
              onPressed: () => _loadDemo(context),
            ),
            const SizedBox(height: 12),
            KbButton(
              label: 'Hapus semua data',
              icon: Icons.delete_forever_rounded,
              variant: KbButtonVariant.danger,
              onPressed: () => _reset(context),
            ),
          ],
        ],
      ),
    );
  }
}
