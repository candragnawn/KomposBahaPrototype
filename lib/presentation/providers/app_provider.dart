import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/app_config.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/validators.dart';
import '../../data/models/misc_models.dart';
import '../../data/models/order_model.dart';
import '../../data/models/reward_model.dart';
import '../../data/models/settings_model.dart';
import '../../data/models/user_model.dart';
import '../../data/repositories/app_repository.dart';
import '../../data/repositories/local_app_repository.dart';
import '../../data/repositories/supabase_app_repository.dart';
import '../../data/services/database_service.dart';
import '../../data/services/push_notification_service.dart';

export '../../data/repositories/app_repository.dart' show OpResult;

/// Ringkasan statistik satu bulan.
class MonthStats {
  final double verifiedKg;
  final int verifiedCount;
  final int pointsIssued;
  final int pointsRedeemed;
  final int activeWarga;
  final int rejectedCount;
  final int failedCount;
  final int newWarga;

  const MonthStats({
    this.verifiedKg = 0,
    this.verifiedCount = 0,
    this.pointsIssued = 0,
    this.pointsRedeemed = 0,
    this.activeWarga = 0,
    this.rejectedCount = 0,
    this.failedCount = 0,
    this.newWarga = 0,
  });
}

/// Rekap per kelompok (banjar / warga).
class RecapRow {
  final String key;
  final String label;
  final String sublabel;
  final int count;
  final double kg;
  final int points;

  const RecapRow({
    required this.key,
    required this.label,
    this.sublabel = '',
    required this.count,
    required this.kg,
    required this.points,
  });
}

/// Pusat state & logika aplikasi GoBaha.
///
/// Seluruh operasi data didelegasikan ke [AppRepository]:
/// - Mode produksi (`--dart-define=SUPABASE_URL` & `SUPABASE_ANON_KEY`): [SupabaseAppRepository]
/// - Mode dev / pengujian: [LocalAppRepository] / [MemoryAppRepository]
class AppProvider extends ChangeNotifier {
  AppProvider({AppRepository? repository, DatabaseService? database})
      : _repo = repository ??
            (database != null
                ? LocalAppRepository(database)
                : (AppConfig.useSupabase
                    ? SupabaseAppRepository(Supabase.instance.client)
                    : LocalAppRepository(LocalDatabaseService())));

  final AppRepository _repo;

  // ─── State ─────────────────────────────────────────────────────────────
  bool _ready = false;
  bool _busy = false;
  bool _onboardingSeen = false;
  bool _sessionExpired = false;
  double _textScale = 1.0;
  String? _lastError;
  String? _sessionId;

  List<AppUser> _users = [];
  List<PickupOrder> _orders = [];
  List<Reward> _rewards = [];
  List<Redemption> _redemptions = [];
  List<LedgerEntry> _ledger = [];
  List<Complaint> _complaints = [];
  List<AppNotification> _notifications = [];
  List<Announcement> _announcements = [];
  AppSettings _settings = const AppSettings();
  Map<String, double>? _dailyBookedKg;

  // ─── Getters ───────────────────────────────────────────────────────────
  bool get isReady => _ready;
  bool get isBusy => _busy;
  bool get isRemote => _repo.isRemote;
  bool get onboardingSeen => _onboardingSeen;
  bool get sessionExpired => _sessionExpired;
  double get textScale => _textScale;
  String? get lastError => _lastError;
  AppSettings get settings => _settings;

  List<AppUser> get users => List.unmodifiable(_users);
  List<PickupOrder> get orders => List.unmodifiable(_orders);
  List<Reward> get rewards => List.unmodifiable(_rewards);
  List<Redemption> get redemptions => List.unmodifiable(_redemptions);
  List<Complaint> get complaints => List.unmodifiable(_complaints);
  List<Announcement> get announcements => List.unmodifiable(_announcements);

  AppUser? get currentUser =>
      _sessionId == null ? null : userById(_sessionId!);
  bool get isLoggedIn => currentUser != null;

  static T? _first<T>(Iterable<T> items, bool Function(T) test) {
    for (final e in items) {
      if (test(e)) return e;
    }
    return null;
  }

  AppUser? userById(String? id) =>
      id == null ? null : _first(_users, (u) => u.id == id);
  AppUser? userByPhone(String phoneRaw) {
    final phone = Validators.normalizePhone(phoneRaw);
    return _first(_users, (u) => u.phone == phone);
  }

  PickupOrder? orderById(String id) => _first(_orders, (o) => o.id == id);
  Reward? rewardById(String id) => _first(_rewards, (r) => r.id == id);

  void clearSessionExpired() {
    if (!_sessionExpired) return;
    _sessionExpired = false;
    notifyListeners();
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  // ─── Init & refresh ────────────────────────────────────────────────────
  Future<void> init() async {
    try {
      await _repo.init();
      _repo.setSessionExpiredHandler(_handleSessionExpired);
      _onboardingSeen = await _repo.getOnboardingSeen();
      _textScale = await _repo.getTextScale();
      await _reloadSnapshot();
      if (_sessionId != null) {
        _repo.subscribeRealtime(() {
          refresh();
        });
        _registerFcmBestEffort();
      }
    } catch (e) {
      _lastError = AppConfig.friendlyError(e);
      debugPrint('AppProvider init error: $e');
    }
    _ready = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _repo.dispose();
    super.dispose();
  }

  void _handleSessionExpired() {
    if (_sessionId == null) return;
    _sessionId = null;
    _sessionExpired = true;
    _lastError = 'Sesi Anda telah berakhir. Silakan masuk kembali.';
    _orders = [];
    _redemptions = [];
    _ledger = [];
    _complaints = [];
    _notifications = [];
    notifyListeners();
  }

  void _applySnapshot(AppDataSnapshot s) {
    _sessionId = s.currentUserId;
    _users = s.users;
    _orders = s.orders;
    _rewards = s.rewards;
    _redemptions = s.redemptions;
    _ledger = s.ledger;
    _complaints = s.complaints;
    _notifications = s.notifications;
    _announcements = s.announcements;
    _settings = s.settings;
    _dailyBookedKg = s.dailyBookedKg;
  }

  Future<void> _reloadSnapshot() async {
    final snap = await _repo.fetchSnapshot();
    _applySnapshot(snap);
  }

  Future<void> refresh() async {
    try {
      await _reloadSnapshot();
      _lastError = null;
    } catch (e) {
      _lastError = AppConfig.friendlyError(e);
    }
    notifyListeners();
  }

  Future<T> _runBusy<T>(Future<T> Function() action) async {
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      return await action();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<String?> _runMutation(Future<String?> Function() action) => _runBusy(() async {
        try {
          final err = await action();
          if (err != null) {
            _lastError = err;
            return err;
          }
          await _reloadSnapshot();
          return null;
        } catch (e) {
          final msg = AppConfig.friendlyError(e);
          _lastError = msg;
          return msg;
        }
      });

  void _registerFcmBestEffort() {
    if (!_repo.isRemote) return;
    PushNotificationService.registerToken(
      (token, platform) => _repo.saveFcmToken(token, platform),
    );
  }

  Future<void> _unregisterFcmBestEffort() async {
    if (!_repo.isRemote) return;
    await PushNotificationService.unregisterToken(
      (token) => _repo.removeFcmToken(token),
    );
  }

  /// Menunggu penyimpanan lokal selesai (dipakai di pengujian).
  Future<void> flush() => _repo.flush();

  // ─── Preferensi perangkat ──────────────────────────────────────────────
  Future<void> completeOnboarding() async {
    _onboardingSeen = true;
    notifyListeners();
    await _repo.setOnboardingSeen(true);
  }

  Future<void> setTextScale(double v) async {
    _textScale = v;
    notifyListeners();
    await _repo.setTextScale(v);
  }

  // ─── Autentikasi & profil ──────────────────────────────────────────────
  Future<String?> login(String phoneRaw, String pin) => _runBusy(() async {
        final err = await _repo.login(phoneRaw, pin);
        if (err != null) {
          _lastError = err;
          return err;
        }
        _sessionExpired = false;
        await _reloadSnapshot();
        _repo.subscribeRealtime(() {
          refresh();
        });
        _registerFcmBestEffort();
        return null;
      });

  Future<String?> register({
    required String name,
    required String phone,
    required String pin,
    required String banjar,
    required String address,
  }) =>
      _runBusy(() async {
        final err = await _repo.register(
          name: name,
          phone: phone,
          pin: pin,
          banjar: banjar,
          address: address,
        );
        if (err != null) {
          _lastError = err;
          return err;
        }
        _sessionExpired = false;
        await _reloadSnapshot();
        _repo.subscribeRealtime(() {
          refresh();
        });
        _registerFcmBestEffort();
        return null;
      });

  Future<void> logout() async {
    await _unregisterFcmBestEffort();
    await _repo.logout();
    _sessionId = null;
    _sessionExpired = false;
    await _reloadSnapshot();
    notifyListeners();
  }

  Future<String?> changePin(String oldPin, String newPin) =>
      _runMutation(() => _repo.changePin(oldPin, newPin));

  Future<String?> deleteOwnAccount(String pin) => _runBusy(() async {
        try {
          await _unregisterFcmBestEffort();
          final err = await _repo.deleteOwnAccount(pin);
          if (err != null) {
            _lastError = err;
            return err;
          }
          _sessionId = null;
          _sessionExpired = false;
          await _reloadSnapshot();
          return null;
        } catch (e) {
          final msg = AppConfig.friendlyError(e);
          _lastError = msg;
          return msg;
        }
      });

  Future<String?> updateProfile({
    required String name,
    required String address,
    String? banjar,
    String? vehicle,
  }) =>
      _runMutation(
        () => _repo.updateProfile(
          name: name,
          address: address,
          banjar: banjar,
          vehicle: vehicle,
        ),
      );

  // ─── Notifikasi ────────────────────────────────────────────────────────
  List<AppNotification> notificationsFor(String userId) {
    final list = _notifications.where((n) => n.userId == userId).toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  int unreadCount(String userId) =>
      _notifications.where((n) => n.userId == userId && !n.isRead).length;

  Future<void> markNotificationRead(String id) async {
    try {
      await _repo.markNotificationRead(id);
      await _reloadSnapshot();
      notifyListeners();
    } catch (e) {
      debugPrint('markNotificationRead error: $e');
    }
  }

  Future<void> markAllNotificationsRead(String userId) async {
    try {
      await _repo.markAllNotificationsRead(userId);
      await _reloadSnapshot();
      notifyListeners();
    } catch (e) {
      debugPrint('markAllNotificationsRead error: $e');
    }
  }

  // ─── Jadwal & kuota ────────────────────────────────────────────────────
  bool isServiceDay(DateTime d) => _settings.serviceDays.contains(d.weekday);

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  double bookedKg(DateTime date) {
    final serverQuota = _dailyBookedKg;
    if (serverQuota != null) {
      return serverQuota[_dateKey(date)] ?? 0.0;
    }
    double sum = 0;
    for (final o in _orders) {
      if (o.status.countsForQuota && Fmt.sameDay(o.pickupDate, date)) {
        sum += o.officialKg ?? o.estimatedKg;
      }
    }
    return sum;
  }

  double quotaRemaining(DateTime date) {
    final r = _settings.dailyQuotaKg - bookedKg(date);
    return r < 0 ? 0 : r;
  }

  /// 7 hari layanan ke depan (hari ini masih bisa jika sebelum jam 12.00).
  List<DateTime> availablePickupDates() {
    final now = DateTime.now();
    var d = Fmt.dateOnly(now);
    if (now.hour >= 12) d = d.add(const Duration(days: 1));
    final out = <DateTime>[];
    int guard = 0;
    while (out.length < 7 && guard < 30) {
      if (isServiceDay(d)) out.add(d);
      d = d.add(const Duration(days: 1));
      guard++;
    }
    return out;
  }

  // ─── Setoran (Warga) ───────────────────────────────────────────────────
  List<PickupOrder> ordersOfWarga(String wargaId) {
    final l = _orders.where((o) => o.wargaId == wargaId).toList();
    l.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return l;
  }

  List<PickupOrder> activeOrdersOfWarga(String wargaId) =>
      ordersOfWarga(wargaId).where((o) => o.status.isActive).toList();

  Future<OpResult<PickupOrder>> createOrder({
    required double estimatedKg,
    required DateTime pickupDate,
    required String timeSlot,
    required String address,
    required String notes,
    required String? photoPath,
  }) =>
      _runBusy(() async {
        try {
          final res = await _repo.createOrder(
            estimatedKg: estimatedKg,
            pickupDate: pickupDate,
            timeSlot: timeSlot,
            address: address,
            notes: notes,
            photoPath: photoPath,
          );
          if (!res.isOk) {
            _lastError = res.error;
            return res;
          }
          await _reloadSnapshot();
          return res;
        } catch (e) {
          final msg = AppConfig.friendlyError(e);
          _lastError = msg;
          return OpResult.fail(msg);
        }
      });

  Future<String?> cancelOrder(String orderId, String reason) =>
      _runMutation(() => _repo.cancelOrder(orderId, reason));

  // ─── Penugasan driver (TPS/Admin) ──────────────────────────────────────
  List<AppUser> get drivers =>
      _users.where((u) => u.role == UserRole.driver).toList();
  List<AppUser> get activeDrivers => drivers.where((d) => d.isActive).toList();

  int driverLoad(String driverId, DateTime date) => _orders
      .where(
        (o) =>
            o.driverId == driverId &&
            o.status.isActive &&
            Fmt.sameDay(o.pickupDate, date),
      )
      .length;

  Future<String?> assignDriver(String orderId, String driverId) =>
      _runMutation(() => _repo.assignDriver(orderId, driverId));

  // ─── Driver ────────────────────────────────────────────────────────────
  List<PickupOrder> ordersOfDriver(String driverId) {
    final l = _orders.where((o) => o.driverId == driverId).toList();
    l.sort((a, b) {
      final c = a.pickupDate.compareTo(b.pickupDate);
      return c != 0 ? c : a.timeSlot.compareTo(b.timeSlot);
    });
    return l;
  }

  Future<void> setDriverAvailability(bool available) async {
    try {
      await _repo.setDriverAvailability(available);
      await _reloadSnapshot();
      notifyListeners();
    } catch (e) {
      _lastError = AppConfig.friendlyError(e);
      notifyListeners();
    }
  }

  Future<String?> startPickup(String orderId) =>
      _runMutation(() => _repo.startPickup(orderId));

  Future<String?> confirmCollected(String orderId, String? photoPath) =>
      _runMutation(() => _repo.confirmCollected(orderId, photoPath));

  Future<String?> confirmDelivered(String orderId) =>
      _runMutation(() => _repo.confirmDelivered(orderId));

  Future<String?> failPickup(String orderId, String reason) =>
      _runMutation(() => _repo.failPickup(orderId, reason));

  // ─── TPS 3R: timbang & verifikasi ──────────────────────────────────────
  /// Hitung poin: (poin dasar, bonus).
  (int, int) calculatePoints(double kg, CompostQuality quality) {
    double base = kg * _settings.pointsPerKg;
    if (quality == CompostQuality.cukup) {
      base = base * _settings.cukupPercent / 100;
    }
    final bonus = (quality == CompostQuality.baik && kg >= _settings.bonusMinKg)
        ? _settings.bonusPoints
        : 0;
    return (base.round(), bonus);
  }

  Future<String?> verifyOrder({
    required String orderId,
    required double officialKg,
    required CompostQuality quality,
    required List<String> checklist,
    String? photoPath,
  }) =>
      _runMutation(
        () => _repo.verifyOrder(
          orderId: orderId,
          officialKg: officialKg,
          quality: quality,
          checklist: checklist,
          photoPath: photoPath,
        ),
      );

  Future<String?> rejectOrder(String orderId, String reason) =>
      _runMutation(() => _repo.rejectOrder(orderId, reason));

  // ─── Poin & hadiah ─────────────────────────────────────────────────────
  List<LedgerEntry> ledgerOf(String wargaId) {
    final l = _ledger.where((e) => e.wargaId == wargaId).toList();
    l.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return l;
  }

  List<Redemption> redemptionsOf(String wargaId) {
    final l = _redemptions.where((e) => e.wargaId == wargaId).toList();
    l.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return l;
  }

  List<Reward> get activeRewards =>
      _rewards.where((r) => r.isActive).toList()
        ..sort((a, b) => a.price.compareTo(b.price));

  Future<OpResult<Redemption>> redeem(String rewardId) => _runBusy(() async {
        try {
          final res = await _repo.redeem(rewardId);
          if (!res.isOk) {
            _lastError = res.error;
            return res;
          }
          await _reloadSnapshot();
          return res;
        } catch (e) {
          final msg = AppConfig.friendlyError(e);
          _lastError = msg;
          return OpResult.fail(msg);
        }
      });

  Redemption? findRedemptionByCode(String code) {
    final c = code.trim().toUpperCase().replaceAll(' ', '');
    final normalized = c.startsWith('TKR-') ? c : 'TKR-$c';
    return _first(_redemptions, (r) => r.code == normalized);
  }

  Future<String?> completeRedemption(String redemptionId) =>
      _runMutation(() => _repo.completeRedemption(redemptionId));

  Future<String?> cancelRedemption(String redemptionId) =>
      _runMutation(() => _repo.cancelRedemption(redemptionId));

  Future<String?> upsertReward(Reward reward) =>
      _runMutation(() => _repo.upsertReward(reward));

  Future<String> deleteReward(String rewardId) => _runBusy(() async {
        try {
          final msg = await _repo.deleteReward(rewardId);
          await _reloadSnapshot();
          return msg;
        } catch (e) {
          return AppConfig.friendlyError(e);
        }
      });

  Future<String?> adjustPoints(String wargaId, int delta, String reason) =>
      _runMutation(() => _repo.adjustPoints(wargaId, delta, reason));

  // ─── Pengguna (Admin) ──────────────────────────────────────────────────
  Future<String?> addUser({
    required String name,
    required String phone,
    required UserRole role,
    required String pin,
    String banjar = '',
    String address = '',
    String vehicle = '',
  }) =>
      _runMutation(
        () => _repo.addUser(
          name: name,
          phone: phone,
          role: role,
          pin: pin,
          banjar: banjar,
          address: address,
          vehicle: vehicle,
        ),
      );

  Future<String?> updateUser(
    String id, {
    required String name,
    required String phone,
    required UserRole role,
    String banjar = '',
    String address = '',
    String vehicle = '',
  }) =>
      _runMutation(
        () => _repo.updateUser(
          id,
          name: name,
          phone: phone,
          role: role,
          banjar: banjar,
          address: address,
          vehicle: vehicle,
        ),
      );

  Future<String?> setUserActive(String id, bool active) =>
      _runMutation(() => _repo.setUserActive(id, active));

  Future<String?> resetPin(String id, String newPin) =>
      _runMutation(() => _repo.resetPin(id, newPin));

  // ─── Pengaduan ─────────────────────────────────────────────────────────
  List<Complaint> complaintsOf(String wargaId) {
    final l = _complaints.where((c) => c.wargaId == wargaId).toList();
    l.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return l;
  }

  List<Complaint> get complaintsSorted {
    final l = [..._complaints];
    l.sort((a, b) {
      final s = a.status.index.compareTo(b.status.index);
      return s != 0 ? s : b.createdAt.compareTo(a.createdAt);
    });
    return l;
  }

  Future<String?> submitComplaint({
    required String topic,
    required String description,
    String orderCode = '',
  }) =>
      _runMutation(
        () => _repo.submitComplaint(
          topic: topic,
          description: description,
          orderCode: orderCode,
        ),
      );

  Future<String?> replyComplaint(
    String id,
    String reply,
    ComplaintStatus status,
  ) =>
      _runMutation(() => _repo.replyComplaint(id, reply, status));

  // ─── Pengumuman ────────────────────────────────────────────────────────
  List<Announcement> get activeAnnouncements {
    final l = _announcements.where((a) => a.isActive).toList();
    l.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });
    return l;
  }

  Future<String?> upsertAnnouncement(
    Announcement a, {
    bool broadcast = false,
  }) =>
      _runMutation(() => _repo.upsertAnnouncement(a, broadcast: broadcast));

  Future<void> deleteAnnouncement(String id) async {
    await _runBusy(() async {
      await _repo.deleteAnnouncement(id);
      await _reloadSnapshot();
    });
  }

  // ─── Pengaturan ────────────────────────────────────────────────────────
  Future<String?> updateSettings(AppSettings next) =>
      _runMutation(() => _repo.updateSettings(next));

  // ─── Statistik & laporan ───────────────────────────────────────────────
  bool _inMonth(DateTime d, DateTime month) =>
      d.year == month.year && d.month == month.month;

  DateTime _verifiedAt(PickupOrder o) =>
      o.timeOf(OrderStatus.selesai) ?? o.updatedAt;

  MonthStats monthStats(DateTime month) {
    double kg = 0;
    int count = 0, issued = 0, rejected = 0, failed = 0;
    final wargaSet = <String>{};
    for (final o in _orders) {
      if (o.status == OrderStatus.selesai && _inMonth(_verifiedAt(o), month)) {
        kg += o.officialKg ?? 0;
        count++;
        issued += o.totalPoints;
        wargaSet.add(o.wargaId);
      } else if (o.status == OrderStatus.ditolak &&
          _inMonth(o.updatedAt, month)) {
        rejected++;
      } else if (o.status == OrderStatus.gagal &&
          _inMonth(o.updatedAt, month)) {
        failed++;
      }
    }
    int redeemed = 0;
    for (final r in _redemptions) {
      if ((r.status == RedemptionStatus.menunggu ||
              r.status == RedemptionStatus.diambil) &&
          _inMonth(r.createdAt, month)) {
        redeemed += r.price;
      }
    }
    final newWarga = _users
        .where((u) => u.role == UserRole.warga && _inMonth(u.createdAt, month))
        .length;
    return MonthStats(
      verifiedKg: kg,
      verifiedCount: count,
      pointsIssued: issued,
      pointsRedeemed: redeemed,
      activeWarga: wargaSet.length,
      rejectedCount: rejected,
      failedCount: failed,
      newWarga: newWarga,
    );
  }

  /// Total kg terverifikasi per minggu (terlama → terbaru).
  List<(String, double)> weeklyKg({int weeks = 6}) {
    final today = Fmt.dateOnly(DateTime.now());
    final startOfThisWeek = today.subtract(Duration(days: today.weekday - 1));
    final out = <(String, double)>[];
    for (int i = weeks - 1; i >= 0; i--) {
      final start = startOfThisWeek.subtract(Duration(days: 7 * i));
      final end = start.add(const Duration(days: 7));
      double sum = 0;
      for (final o in _orders) {
        if (o.status != OrderStatus.selesai) continue;
        final t = _verifiedAt(o);
        if (!t.isBefore(start) && t.isBefore(end)) sum += o.officialKg ?? 0;
      }
      out.add((Fmt.dateShort(start), sum));
    }
    return out;
  }

  Map<OrderStatus, int> statusCounts() {
    final m = <OrderStatus, int>{for (final s in OrderStatus.values) s: 0};
    for (final o in _orders) {
      m[o.status] = (m[o.status] ?? 0) + 1;
    }
    return m;
  }

  List<RecapRow> banjarRecap(DateTime month) {
    final map = <String, RecapRow>{};
    for (final b in _settings.banjarList) {
      map[b] = RecapRow(key: b, label: b, count: 0, kg: 0, points: 0);
    }
    final wargaPerBanjar = <String, Set<String>>{};
    for (final o in _orders) {
      if (o.status != OrderStatus.selesai || !_inMonth(_verifiedAt(o), month)) {
        continue;
      }
      final prev = map[o.banjar] ??
          RecapRow(key: o.banjar, label: o.banjar, count: 0, kg: 0, points: 0);
      map[o.banjar] = RecapRow(
        key: o.banjar,
        label: o.banjar,
        count: prev.count + 1,
        kg: prev.kg + (o.officialKg ?? 0),
        points: prev.points + o.totalPoints,
      );
      (wargaPerBanjar[o.banjar] ??= <String>{}).add(o.wargaId);
    }
    final rows = map.values
        .map(
          (r) => RecapRow(
            key: r.key,
            label: r.label,
            sublabel: '${wargaPerBanjar[r.key]?.length ?? 0} warga',
            count: r.count,
            kg: r.kg,
            points: r.points,
          ),
        )
        .toList();
    rows.sort((a, b) => b.kg.compareTo(a.kg));
    return rows;
  }

  /// Rekap pemasok (warga) — semua waktu atau bulan tertentu.
  List<RecapRow> supplierRecap({DateTime? month}) {
    final map = <String, RecapRow>{};
    for (final o in _orders) {
      if (o.status != OrderStatus.selesai) continue;
      if (month != null && !_inMonth(_verifiedAt(o), month)) continue;
      final prev = map[o.wargaId];
      map[o.wargaId] = RecapRow(
        key: o.wargaId,
        label: o.wargaName,
        sublabel: o.banjar,
        count: (prev?.count ?? 0) + 1,
        kg: (prev?.kg ?? 0) + (o.officialKg ?? 0),
        points: (prev?.points ?? 0) + o.totalPoints,
      );
    }
    final rows = map.values.toList()..sort((a, b) => b.kg.compareTo(a.kg));
    return rows;
  }

  double totalKgOfWarga(String wargaId, {DateTime? month}) {
    double s = 0;
    for (final o in _orders) {
      if (o.wargaId != wargaId || o.status != OrderStatus.selesai) continue;
      if (month != null && !_inMonth(_verifiedAt(o), month)) continue;
      s += o.officialKg ?? 0;
    }
    return s;
  }

  int completedCountOfWarga(String wargaId) => _orders
      .where((o) => o.wargaId == wargaId && o.status == OrderStatus.selesai)
      .length;

  /// Laporan CSV bulanan (bisa disalin & ditempel ke Excel/Google Sheets).
  String monthlyCsv(DateTime month) {
    final b = StringBuffer();
    b.writeln('Laporan GoBaha;${Fmt.monthYear(month)}');
    b.writeln();
    b.writeln(
      'Kode;Tanggal;Warga;Banjar;Driver;Estimasi (kg);Berat resmi (kg);Kualitas;Poin;Bonus;Status',
    );
    final list = _orders.where((o) => _inMonth(o.pickupDate, month)).toList()
      ..sort((a, b) => a.pickupDate.compareTo(b.pickupDate));
    for (final o in list) {
      b.writeln(
        [
          o.code,
          Fmt.date(o.pickupDate),
          o.wargaName,
          o.banjar,
          o.driverName ?? '-',
          Fmt.kg(o.estimatedKg),
          o.officialKg == null ? '-' : Fmt.kg(o.officialKg!),
          o.quality?.label ?? '-',
          o.pointsEarned,
          o.bonusPoints,
          o.status.label,
        ].join(';'),
      );
    }
    b.writeln();
    b.writeln('Rekap per banjar');
    b.writeln('Banjar;Jumlah setoran;Total (kg);Poin');
    for (final r in banjarRecap(month)) {
      b.writeln('${r.label};${r.count};${Fmt.kg(r.kg)};${r.points}');
    }
    return b.toString();
  }

  // ─── Data contoh & reset (khusus dev/test) ─────────────────────────────
  Future<int> loadDemoData() => _runBusy(() async {
        if (AppConfig.isProd || _repo.isRemote) return 0;
        final added = await _repo.loadDemoData();
        await _reloadSnapshot();
        return added;
      });

  Future<void> resetAllData() async {
    if (AppConfig.isProd || _repo.isRemote) return;
    await _runBusy(() async {
      await _repo.resetAllData();
      _sessionId = null;
      await _reloadSnapshot();
    });
  }
}
