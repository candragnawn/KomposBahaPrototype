import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/theme/card_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/order_model.dart';
import '../../providers/app_provider.dart';
import '../../widgets/common/kb_app_bar.dart';
import '../../widgets/common/kb_widgets.dart';
import '../../widgets/order/order_widgets.dart';
import '../common/notifications_screen.dart';
import '../common/order_detail_screen.dart';

class DriverHistoryScreen extends StatefulWidget {
  const DriverHistoryScreen({super.key});

  @override
  State<DriverHistoryScreen> createState() => _DriverHistoryScreenState();
}

class _DriverHistoryScreenState extends State<DriverHistoryScreen> {
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final u = app.currentUser;
    if (u == null) return const SizedBox.shrink();

    final now = DateTime.now();
    final finished = app
        .ordersOfDriver(u.id)
        .where((o) =>
            o.status == OrderStatus.diantar ||
            o.status == OrderStatus.selesai ||
            o.status == OrderStatus.ditolak ||
            o.status == OrderStatus.gagal)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final filtered = switch (_filter) {
      1 => finished.where((o) => o.status != OrderStatus.gagal).toList(),
      2 => finished.where((o) => o.status == OrderStatus.gagal).toList(),
      _ => finished,
    };

    final weekStart = Fmt.dateOnly(now).subtract(Duration(days: now.weekday - 1));
    int weekCount = 0;
    double weekKg = 0;
    int monthCount = 0;
    for (final o in finished) {
      if (o.status == OrderStatus.gagal) continue;
      final t = o.timeOf(OrderStatus.diantar) ?? o.updatedAt;
      if (!t.isBefore(weekStart)) {
        weekCount++;
        weekKg += o.officialKg ?? o.estimatedKg;
      }
      if (t.year == now.year && t.month == now.month) monthCount++;
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        KbSliverHeader(
          title: 'Riwayat Tugas',
          subtitle: 'Rekap penjemputan selesai',
          userName: u.name,
          notifCount: app.unreadCount(u.id),
          onNotifTap: () => NotificationsScreen.open(context),
        ),
        SliverToBoxAdapter(
          child: KbResponsive(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Kartu ringkasan 3 metrik menyatu (ala blu)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: AppCardTheme.card(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      decoration: BoxDecoration(
                        color: AppColors.primarySurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: _HistoryStat(value: '$weekCount', label: 'Minggu ini'),
                            ),
                            const VerticalDivider(width: 1, thickness: 1, color: AppColors.primaryBorder),
                            Expanded(
                              child: _HistoryStat(value: '${Fmt.kg(weekKg)} kg', label: 'Kompos minggu'),
                            ),
                            const VerticalDivider(width: 1, thickness: 1, color: AppColors.primaryBorder),
                            Expanded(
                              child: _HistoryStat(value: '$monthCount', label: 'Bulan ${Fmt.monthShort(now.month)}'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  KbFilterChips(
                    labels: const ['Semua', 'Berhasil', 'Gagal'],
                    index: _filter,
                    onChanged: (i) => setState(() => _filter = i),
                  ),
                  const SizedBox(height: 14),
                  if (filtered.isEmpty)
                    const EmptyState(
                      icon: Icons.history_rounded,
                      title: 'Belum ada riwayat',
                      message: 'Tugas yang sudah selesai akan tercatat di sini.',
                    )
                  else
                    for (final o in filtered) ...[
                      OrderCard(order: o, showWarga: true, onTap: () => OrderDetailScreen.open(context, o.id)),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HistoryStat extends StatelessWidget {
  final String value;
  final String label;

  const _HistoryStat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTypography.titleLarge.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodySmall.copyWith(fontSize: 11.5),
        ),
      ],
    );
  }
}
