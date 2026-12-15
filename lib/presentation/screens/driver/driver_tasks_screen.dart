import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_assets.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/theme/card_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/order_model.dart';
import '../../../data/services/contact_service.dart';
import '../../providers/app_provider.dart';
import '../../widgets/common/kb_app_bar.dart';
import '../../widgets/common/kb_icons.dart';
import '../../widgets/common/kb_image.dart';
import '../../widgets/common/kb_widgets.dart';
import '../../widgets/order/order_widgets.dart';
import '../common/notifications_screen.dart';
import '../common/order_detail_screen.dart';

class DriverTasksScreen extends StatefulWidget {
  const DriverTasksScreen({super.key});

  @override
  State<DriverTasksScreen> createState() => _DriverTasksScreenState();
}

class _DriverTasksScreenState extends State<DriverTasksScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final u = app.currentUser;
    if (u == null) return const SizedBox.shrink();

    final today = Fmt.dateOnly(DateTime.now());
    final active = app
        .ordersOfDriver(u.id)
        .where((o) => o.status == OrderStatus.ditugaskan || o.status == OrderStatus.dijemput)
        .toList();
    final ongoing = active.where((o) => o.status == OrderStatus.dijemput).toList();
    final todayList = active
        .where((o) => o.status == OrderStatus.ditugaskan && !o.pickupDate.isAfter(today))
        .toList();
    final upcoming = active
        .where((o) => o.status == OrderStatus.ditugaskan && o.pickupDate.isAfter(today))
        .toList();

    double todayKg = 0;
    for (final o in [...ongoing, ...todayList]) {
      todayKg += o.estimatedKg;
    }

    final list = _tab == 0 ? todayList : upcoming;
    final slots = <String, List<PickupOrder>>{};
    for (final o in list) {
      final key = _tab == 0 ? o.timeSlot : '${Fmt.relativeDay(o.pickupDate)} · ${o.timeSlot}';
      (slots[key] ??= []).add(o);
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        KbSliverHeader(
          title: u.name,
          subtitle: u.vehicle.isEmpty ? 'Driver Desa Baha' : 'Driver · ${u.vehicle}',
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
                  // ── Kartu Utama Driver: Status Siap + Ringkasan Operasional (ala blu + Duitin) ──
                  _DriverSummaryCard(
                    dateLabel: Fmt.dateLong(today),
                    isAvailable: u.isAvailable,
                    todayTasks: ongoing.length + todayList.length,
                    todayKg: todayKg,
                    ongoingCount: ongoing.length,
                    onToggleAvailability: (v) => app.setDriverAvailability(v),
                  ),

                  // ── Sedang Dijemput (prioritas utama) ──
                  if (ongoing.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    const SectionHeader(
                      title: 'Sedang dijemput',
                      subtitle: 'Selesaikan penjemputan ini sebelum lanjut ke alamat berikutnya',
                    ),
                    for (final o in ongoing) ...[
                      _DriverTaskCard(order: o, highlight: true),
                      const SizedBox(height: 10),
                    ],
                  ],

                  const SizedBox(height: 20),
                  KbSegmented(
                    labels: ['Hari ini (${todayList.length})', 'Akan datang (${upcoming.length})'],
                    index: _tab,
                    onChanged: (i) => setState(() => _tab = i),
                  ),
                  const SizedBox(height: 14),

                  if (list.isEmpty)
                    _EmptyDriverTasks(isToday: _tab == 0)
                  else
                    for (final entry in slots.entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8, top: 6),
                        child: Row(
                          children: [
                            const Icon(Icons.schedule_outlined, color: AppColors.primary, size: 17),
                            const SizedBox(width: 6),
                            Expanded(child: Text(entry.key, style: AppTypography.titleSmall)),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.primarySurface,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${entry.value.length} rumah',
                                style: AppTypography.labelSmall.copyWith(color: AppColors.primaryDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                      for (final o in entry.value) ...[
                        _DriverTaskCard(order: o),
                        const SizedBox(height: 10),
                      ],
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

/// Kartu ringkasan operasional Driver yang menyatu dengan toggle status Siap/Libur.
class _DriverSummaryCard extends StatelessWidget {
  final String dateLabel;
  final bool isAvailable;
  final int todayTasks;
  final double todayKg;
  final int ongoingCount;
  final ValueChanged<bool> onToggleAvailability;

  const _DriverSummaryCard({
    required this.dateLabel,
    required this.isAvailable,
    required this.todayTasks,
    required this.todayKg,
    required this.ongoingCount,
    required this.onToggleAvailability,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppCardTheme.card(),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Baris atas: Status Operasional + Switch rapi
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 44,
                  height: 44,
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
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isAvailable ? AppColors.success : AppColors.warning,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isAvailable ? 'Siap bertugas' : 'Sedang libur',
                          style: AppTypography.titleSmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(dateLabel, style: AppTypography.bodySmall),
                  ],
                ),
              ),
              Switch(
                value: isAvailable,
                activeThumbColor: Colors.white,
                activeTrackColor: AppColors.primary,
                onChanged: onToggleAvailability,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Inner panel 3 metrik operasional (ala blu)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _DriverMetric(
                      label: 'Tugas hari ini',
                      value: '$todayTasks',
                    ),
                  ),
                  const VerticalDivider(width: 1, thickness: 1, color: AppColors.primaryBorder),
                  Expanded(
                    child: _DriverMetric(
                      label: 'Estimasi berat',
                      value: '${Fmt.kg(todayKg)} kg',
                    ),
                  ),
                  const VerticalDivider(width: 1, thickness: 1, color: AppColors.primaryBorder),
                  Expanded(
                    child: _DriverMetric(
                      label: 'Dijemput',
                      value: '$ongoingCount',
                      highlight: ongoingCount > 0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverMetric extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _DriverMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTypography.titleLarge.copyWith(
            color: highlight ? AppColors.primary : AppColors.dark,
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

/// Kartu tugas khusus Driver (clean ala Duitin Picker & Lalamove Driver).
class _DriverTaskCard extends StatelessWidget {
  final PickupOrder order;
  final bool highlight;

  const _DriverTaskCard({required this.order, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppCardTheme.radiusMedium),
        border: Border.all(
          color: highlight ? AppColors.primary : AppColors.border,
          width: highlight ? 1.5 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => OrderDetailScreen.open(context, o.id),
          borderRadius: BorderRadius.circular(AppCardTheme.radiusMedium),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Baris atas: Kode + Status + Estimasi berat
                    Row(
                      children: [
                        Text(
                          o.code,
                          style: AppTypography.labelMedium.copyWith(
                            color: AppColors.muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 8),
                        OrderStatusBadge(status: o.status),
                        const Spacer(),
                        Text(
                          '±${Fmt.kg(o.estimatedKg)} kg',
                          style: AppTypography.titleSmall.copyWith(
                            color: AppColors.primaryDark,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Blok alamat penjemputan (ala Duitin pickup card)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.primary,
                              border: Border.all(color: AppColors.categorySetor, width: 2),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${o.wargaName} · ${Fmt.banjarLabel(o.banjar)}',
                                style: AppTypography.titleSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                o.address,
                                style: AppTypography.bodySmall.copyWith(color: AppColors.dark),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    if (o.notes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.notes_rounded, size: 15, color: AppColors.muted),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                o.notes,
                                style: AppTypography.bodySmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const Divider(height: 1),

              // Strip aksi cepat di bawah kartu (ala blu)
              IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _CardAction(
                        icon: Icons.call_outlined,
                        label: 'Telepon',
                        onTap: () => ContactService.call(o.wargaPhone),
                      ),
                    ),
                    const VerticalDivider(width: 1, thickness: 1, indent: 8, endIndent: 8, color: AppColors.border),
                    Expanded(
                      child: _CardAction(
                        icon: Icons.map_outlined,
                        label: 'Peta',
                        onTap: () => ContactService.openMap('${o.address}, Desa Baha, Mengwi, Badung, Bali'),
                      ),
                    ),
                    const VerticalDivider(width: 1, thickness: 1, indent: 8, endIndent: 8, color: AppColors.border),
                    Expanded(
                      child: _CardAction(
                        icon: Icons.arrow_forward_rounded,
                        label: highlight ? 'Lanjut' : 'Detail',
                        isPrimary: true,
                        onTap: () => OrderDetailScreen.open(context, o.id),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isPrimary;
  final VoidCallback onTap;

  const _CardAction({
    required this.icon,
    required this.label,
    this.isPrimary = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isPrimary ? AppColors.primary : AppColors.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTypography.labelMedium.copyWith(
                  color: color,
                  fontWeight: isPrimary ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyDriverTasks extends StatelessWidget {
  final bool isToday;

  const _EmptyDriverTasks({required this.isToday});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppCardTheme.card(),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 56,
              height: 56,
              color: AppColors.categorySetor,
              child: const KbImage(
                AppAssets.illPickupEmpty,
                fit: BoxFit.cover,
                fallback: Center(
                  child: KbIcon(KbIconType.truck, color: AppColors.primary, size: 24),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isToday ? 'Tidak ada tugas hari ini' : 'Belum ada tugas mendatang',
                  style: AppTypography.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  'Tugas penjemputan dari petugas TPS 3R akan muncul di sini.',
                  style: AppTypography.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
