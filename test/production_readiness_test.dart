import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:kompos_baha/core/config/app_config.dart';
import 'package:kompos_baha/data/models/order_model.dart';
import 'package:kompos_baha/data/models/reward_model.dart';
import 'package:kompos_baha/data/models/settings_model.dart';
import 'package:kompos_baha/data/repositories/app_repository.dart';
import 'package:kompos_baha/data/repositories/local_app_repository.dart';
import 'package:kompos_baha/data/repositories/supabase_app_repository.dart';
import 'package:kompos_baha/data/seed/seed_data.dart';
import 'package:kompos_baha/presentation/providers/app_provider.dart';

class _QuotaFakeRepo extends MemoryAppRepository {
  _QuotaFakeRepo(this.serverQuota);
  final Map<String, double> serverQuota;

  @override
  Future<AppDataSnapshot> fetchSnapshot() async {
    final base = await super.fetchSnapshot();
    return AppDataSnapshot(
      currentUserId: base.currentUserId,
      users: base.users,
      orders: base.orders,
      rewards: base.rewards,
      redemptions: base.redemptions,
      ledger: base.ledger,
      complaints: base.complaints,
      notifications: base.notifications,
      announcements: base.announcements,
      settings: base.settings,
      dailyBookedKg: serverQuota,
    );
  }
}

void main() {
  tearDown(() {
    AppConfig.debugOverrideEnv = null;
    AppConfig.debugOverrideUseSupabase = null;
  });

  group('AppConfig', () {
    test('URL legal, phoneToAuthEmail, dan flag environment', () {
      expect(
        AppConfig.privacyPolicyUrl,
        'https://candragnawn.github.io/KomposBahaPrototype/legal/privacy.html',
      );
      expect(
        AppConfig.accountDeletionUrl,
        'https://candragnawn.github.io/KomposBahaPrototype/legal/delete-account.html',
      );
      expect(
        AppConfig.phoneToAuthEmail('0812 3456 7890'),
        '081234567890@gobaha.id',
      );
      expect(
        AppConfig.phoneToAuthEmail('+62 822-7693-9986'),
        '082276939986@gobaha.id',
      );

      AppConfig.debugOverrideEnv = 'prod';
      expect(AppConfig.isProd, isTrue);
      AppConfig.debugOverrideEnv = 'dev';
      expect(AppConfig.isProd, isFalse);
    });

    test('friendlyError menerjemahkan error jaringan & auth ke Bahasa Indonesia', () {
      expect(
        AppConfig.friendlyError(const SocketException('Failed host lookup')),
        contains('koneksi internet'),
      );
      expect(
        AppConfig.friendlyError(TimeoutException('timed out')),
        contains('terlalu lama'),
      );
      expect(
        AppConfig.friendlyError(Exception('Invalid login credentials')),
        contains('Nomor HP atau PIN salah'),
      );
      expect(
        AppConfig.friendlyError(Exception('JWT expired')),
        contains('Sesi Anda telah berakhir'),
      );
    });

    test('SeedData.baseUsers kosong saat APP_ENV=prod (tanpa PIN default)', () {
      AppConfig.debugOverrideEnv = 'prod';
      expect(SeedData.baseUsers(DateTime.now()), isEmpty);
      AppConfig.debugOverrideEnv = 'dev';
      expect(SeedData.baseUsers(DateTime.now()), isNotEmpty);
    });

    test('AppSettings default memakai nomor resmi Desa Baha', () {
      const s = AppSettings();
      expect(s.adminPhone, '082276939986');
      expect(s.officeAddress, contains('Kantor Desa Baha'));
      expect(s.officeHours, contains('Senin'));
    });
  });

  group('Hapus Akun Mandiri (Google Play compliance)', () {
    test('Admin terakhir tidak dapat menghapus akun sendiri', () async {
      final app = AppProvider(repository: MemoryAppRepository());
      await app.init();
      expect(await app.login(DefaultAccounts.adminPhone, DefaultAccounts.pin), isNull);
      expect(await app.deleteOwnAccount('000000'), isNotNull); // PIN salah
      expect(await app.deleteOwnAccount(DefaultAccounts.pin), contains('terakhir'));
      expect(app.isLoggedIn, isTrue);
    });

    test('Warga hapus akun: batalkan redemption/order menunggu, anonimkan histori, blokir login ulang', () async {
      final app = AppProvider(repository: MemoryAppRepository());
      await app.init();

      // Warga daftar
      expect(
        await app.register(
          name: 'Warga Hapus Tes',
          phone: '081255556666',
          pin: '246810',
          banjar: 'Pengabetan',
          address: 'Jl. Rahasia No. 99',
        ),
        isNull,
      );
      final wargaId = app.currentUser!.id;

      // Buat setoran menunggu & pengaduan
      final orderDate = app.availablePickupDates().first;
      final orderRes = await app.createOrder(
        estimatedKg: 5,
        pickupDate: orderDate,
        timeSlot: app.settings.timeSlots.first,
        address: 'Jl. Rahasia No. 99',
        notes: 'Catatan',
        photoPath: '/tmp/foto_rahasia.jpg',
      );
      expect(orderRes.isOk, isTrue);
      final orderId = orderRes.data!.id;
      expect(
        await app.submitComplaint(
          topic: 'Saran & masukan',
          description: 'Ini adalah pesan pengaduan percobaan panjang.',
        ),
        isNull,
      );

      // Admin beri poin agar warga bisa tukar hadiah menunggu
      await app.logout();
      expect(await app.login(DefaultAccounts.adminPhone, DefaultAccounts.pin), isNull);
      expect(await app.adjustPoints(wargaId, 300, 'Tes poin'), isNull);

      await app.logout();
      expect(await app.login('081255556666', '246810'), isNull);
      final reward = app.activeRewards.firstWhere((r) => r.price <= 300 && r.stock > 0);
      final stockBefore = reward.stock;
      final redRes = await app.redeem(reward.id);
      expect(redRes.isOk, isTrue);
      expect(app.rewardById(reward.id)!.stock, stockBefore - 1);

      // PIN salah ditolak
      expect(await app.deleteOwnAccount('999999'), contains('PIN salah'));
      expect(app.isLoggedIn, isTrue);

      // PIN benar → sukses hapus
      expect(await app.deleteOwnAccount('246810'), isNull);
      expect(app.isLoggedIn, isFalse);

      // Tidak bisa login kembali dengan nomor lama
      expect(await app.login('081255556666', '246810'), isNotNull);

      // Admin periksa: stok hadiah kembali, order dibatalkan & dianonimkan, pengaduan dianonimkan
      expect(await app.login(DefaultAccounts.adminPhone, DefaultAccounts.pin), isNull);
      expect(app.rewardById(reward.id)!.stock, stockBefore);
      final deletedOrder = app.orderById(orderId)!;
      expect(deletedOrder.status, OrderStatus.dibatalkan);
      expect(deletedOrder.wargaName, 'Warga Dihapus');
      expect(deletedOrder.wargaPhone, isEmpty);
      expect(deletedOrder.address, isEmpty);
      expect(deletedOrder.photoWarga, isNull);
      expect(
        app.redemptions.firstWhere((r) => r.id == redRes.data!.id).status,
        RedemptionStatus.dibatalkan,
      );
      expect(app.complaints.first.wargaName, 'Warga Dihapus');
    });
  });

  test('SupabaseAppRepository.isValidUuid membedakan ID lokal vs UUID Postgres', () {
    expect(
      SupabaseAppRepository.isValidUuid('e72ebfc4-e74c-4b52-a351-e5d7348a6b8a'),
      isTrue,
    );
    expect(SupabaseAppRepository.isValidUuid('m9x2k1a7F3A2'), isFalse);
    expect(SupabaseAppRepository.isValidUuid(''), isFalse);
  });

  test('AppProvider memakai dailyBookedKg dari server saat tersedia', () async {
    final d = DateTime(2026, 12, 25);
    final repo = _QuotaFakeRepo({'2026-12-25': 120.5});
    final app = AppProvider(repository: repo);
    await app.init();
    expect(app.bookedKg(d), 120.5);
    expect(app.quotaRemaining(d), 29.5);
    expect(app.bookedKg(DateTime(2026, 12, 26)), 0.0);
  });

  test('Dokumen legal, Play Store, ProGuard, dan script rilis tersedia', () {
    const requiredFiles = [
      'docs/legal/privacy.html',
      'docs/legal/delete-account.html',
      'docs/playstore/store_listing.md',
      'docs/playstore/data_safety_answers.md',
      'docs/playstore/government_authorization_letter_template.md',
      'docs/playstore/qa_release_checklist.md',
      'android/app/proguard-rules.pro',
      'android/key.properties.example',
      'scripts/build_playstore_release.ps1',
    ];
    for (final p in requiredFiles) {
      final f = File(p);
      expect(f.existsSync(), isTrue, reason: 'File tidak ditemukan: $p');
      expect(f.lengthSync(), greaterThan(200), reason: 'File terlalu pendek: $p');
    }
  });
}
