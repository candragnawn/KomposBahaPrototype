import 'package:flutter/foundation.dart';
import '../models/misc_models.dart';
import '../models/order_model.dart';
import '../models/reward_model.dart';
import '../models/settings_model.dart';
import '../models/user_model.dart';

/// Hasil operasi: [error] null berarti berhasil.
class OpResult<T> {
  final T? data;
  final String? error;
  const OpResult.ok(this.data) : error = null;
  const OpResult.fail(this.error) : data = null;
  bool get isOk => error == null;
}

/// Snapshot seluruh entitas aplikasi yang boleh dibaca oleh sesi aktif.
class AppDataSnapshot {
  final String? currentUserId;
  final List<AppUser> users;
  final List<PickupOrder> orders;
  final List<Reward> rewards;
  final List<Redemption> redemptions;
  final List<LedgerEntry> ledger;
  final List<Complaint> complaints;
  final List<AppNotification> notifications;
  final List<Announcement> announcements;
  final AppSettings settings;
  /// Total kg terpakai per tanggal (`YYYY-MM-DD`) dari server agar kuota
  /// harian akurat walau RLS membatasi daftar `orders` milik warga sendiri.
  final Map<String, double>? dailyBookedKg;

  const AppDataSnapshot({
    this.currentUserId,
    this.users = const [],
    this.orders = const [],
    this.rewards = const [],
    this.redemptions = const [],
    this.ledger = const [],
    this.complaints = const [],
    this.notifications = const [],
    this.announcements = const [],
    this.settings = const AppSettings(),
    this.dailyBookedKg,
  });
}

/// Abstraksi repository per entitas untuk GoBaha.
///
/// Menggantikan pola penyimpanan 1 blob JSON sehingga aplikasi dapat memakai
/// [SupabaseAppRepository] di produksi dan [LocalAppRepository] /
/// [MemoryAppRepository] pada mode dev/pengujian tanpa internet.
abstract class AppRepository {
  bool get isRemote;

  Future<void> init();
  void dispose();

  // ─── Preferensi perangkat ──────────────────────────────────────────────
  Future<bool> getOnboardingSeen();
  Future<void> setOnboardingSeen(bool value);
  Future<double> getTextScale();
  Future<void> setTextScale(double value);

  // ─── Realtime & sesi ───────────────────────────────────────────────────
  void subscribeRealtime(VoidCallback onRemoteChange);
  void setSessionExpiredHandler(VoidCallback onSessionExpired);
  Future<AppDataSnapshot> fetchSnapshot();

  // ─── Autentikasi & profil ──────────────────────────────────────────────
  Future<String?> login(String phone, String pin);
  Future<String?> register({
    required String name,
    required String phone,
    required String pin,
    required String banjar,
    required String address,
  });
  Future<void> logout();
  Future<String?> changePin(String oldPin, String newPin);
  Future<String?> deleteOwnAccount(String pin);
  Future<String?> updateProfile({
    required String name,
    required String address,
    String? banjar,
    String? vehicle,
  });
  Future<void> setDriverAvailability(bool available);

  // ─── Notifikasi & FCM ──────────────────────────────────────────────────
  Future<void> markNotificationRead(String id);
  Future<void> markAllNotificationsRead(String userId);
  Future<void> saveFcmToken(String token, String platform);
  Future<void> removeFcmToken(String token);

  // ─── Setoran (Warga / TPS / Driver / Admin) ────────────────────────────
  Future<OpResult<PickupOrder>> createOrder({
    required double estimatedKg,
    required DateTime pickupDate,
    required String timeSlot,
    required String address,
    required String notes,
    required String? photoPath,
  });
  Future<String?> cancelOrder(String orderId, String reason);
  Future<String?> assignDriver(String orderId, String driverId);
  Future<String?> startPickup(String orderId);
  Future<String?> confirmCollected(String orderId, String? photoPath);
  Future<String?> confirmDelivered(String orderId);
  Future<String?> failPickup(String orderId, String reason);
  Future<String?> verifyOrder({
    required String orderId,
    required double officialKg,
    required CompostQuality quality,
    required List<String> checklist,
    String? photoPath,
  });
  Future<String?> rejectOrder(String orderId, String reason);

  // ─── Poin & hadiah ─────────────────────────────────────────────────────
  Future<OpResult<Redemption>> redeem(String rewardId);
  Future<String?> completeRedemption(String redemptionId);
  Future<String?> cancelRedemption(String redemptionId);
  Future<String?> upsertReward(Reward reward);
  Future<String> deleteReward(String rewardId);
  Future<String?> adjustPoints(String wargaId, int delta, String reason);

  // ─── Pengguna (Admin) ──────────────────────────────────────────────────
  Future<String?> addUser({
    required String name,
    required String phone,
    required UserRole role,
    required String pin,
    String banjar = '',
    String address = '',
    String vehicle = '',
  });
  Future<String?> updateUser(
    String id, {
    required String name,
    required String phone,
    required UserRole role,
    String banjar = '',
    String address = '',
    String vehicle = '',
  });
  Future<String?> setUserActive(String id, bool active);
  Future<String?> resetPin(String id, String newPin);

  // ─── Pengaduan & pengumuman ────────────────────────────────────────────
  Future<String?> submitComplaint({
    required String topic,
    required String description,
    String orderCode = '',
  });
  Future<String?> replyComplaint(String id, String reply, ComplaintStatus status);
  Future<String?> upsertAnnouncement(Announcement announcement, {bool broadcast = false});
  Future<void> deleteAnnouncement(String id);

  // ─── Pengaturan layanan ────────────────────────────────────────────────
  Future<String?> updateSettings(AppSettings next);

  // ─── Khusus dev / test ─────────────────────────────────────────────────
  Future<int> loadDemoData();
  Future<void> resetAllData();
  Future<void> flush();
}
