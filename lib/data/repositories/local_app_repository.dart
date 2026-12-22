import 'package:flutter/foundation.dart';
import '../../core/config/app_config.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/id_generator.dart';
import '../../core/utils/security.dart';
import '../../core/utils/validators.dart';
import '../models/misc_models.dart';
import '../models/order_model.dart';
import '../models/reward_model.dart';
import '../models/settings_model.dart';
import '../models/user_model.dart';
import '../seed/seed_data.dart';
import '../services/database_service.dart';
import 'app_repository.dart';

/// Implementasi [AppRepository] berbasis [DatabaseService] lokal
/// (SharedPreferences untuk mode dev offline, atau memori untuk unit test).
class LocalAppRepository implements AppRepository {
  LocalAppRepository([DatabaseService? database])
      : _db = database ?? LocalDatabaseService();

  final DatabaseService _db;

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
  Future<void> _saveChain = Future<void>.value();

  @override
  bool get isRemote => false;

  @override
  Future<void> init() async {
    try {
      final data = await _db.load();
      if (data == null) {
        _seedBase();
        await _db.save(_toJson());
      } else {
        _fromJson(data);
        if (!AppConfig.isProd &&
            _users.where((u) => u.role == UserRole.admin).isEmpty) {
          _users.addAll(
            SeedData.baseUsers(DateTime.now())
                .where((u) => u.role == UserRole.admin),
          );
        }
        final version = (data['version'] as num?)?.toInt() ?? 1;
        if (version < 2) {
          _migrateToV2();
          await _db.save(_toJson());
        }
      }
      final s = await _db.getSession();
      final u = _userById(s);
      if (u != null && u.isActive) {
        _sessionId = u.id;
      } else if (s != null) {
        await _db.setSession(null);
      }
      _housekeeping();
    } catch (e) {
      debugPrint('LocalAppRepository init error: $e');
      _seedBase();
    }
  }

  @override
  void dispose() {}

  @override
  void subscribeRealtime(VoidCallback onRemoteChange) {}

  @override
  void setSessionExpiredHandler(VoidCallback onSessionExpired) {}

  void _seedBase() {
    final now = DateTime.now();
    _users = SeedData.baseUsers(now);
    _rewards = SeedData.baseRewards(now);
    _announcements = SeedData.baseAnnouncements(now);
    _settings = SeedData.baseSettings(now);
    _orders = [];
    _redemptions = [];
    _ledger = [];
    _complaints = [];
    _notifications = [];
  }

  Map<String, dynamic> _toJson() => {
        'version': 2,
        'users': _users.map((e) => e.toJson()).toList(),
        'orders': _orders.map((e) => e.toJson()).toList(),
        'rewards': _rewards.map((e) => e.toJson()).toList(),
        'redemptions': _redemptions.map((e) => e.toJson()).toList(),
        'ledger': _ledger.map((e) => e.toJson()).toList(),
        'complaints': _complaints.map((e) => e.toJson()).toList(),
        'notifications': _notifications.map((e) => e.toJson()).toList(),
        'announcements': _announcements.map((e) => e.toJson()).toList(),
        'settings': _settings.toJson(),
      };

  List<T> _list<T>(dynamic raw, T Function(Map<String, dynamic>) f) {
    if (raw is! List) return <T>[];
    final out = <T>[];
    for (final e in raw) {
      if (e is Map) {
        try {
          out.add(f(Map<String, dynamic>.from(e)));
        } catch (_) {}
      }
    }
    return out;
  }

  void _fromJson(Map<String, dynamic> j) {
    _users = _list(j['users'], AppUser.fromJson);
    _orders = _list(j['orders'], PickupOrder.fromJson);
    _rewards = _list(j['rewards'], Reward.fromJson);
    _redemptions = _list(j['redemptions'], Redemption.fromJson);
    _ledger = _list(j['ledger'], LedgerEntry.fromJson);
    _complaints = _list(j['complaints'], Complaint.fromJson);
    _notifications = _list(j['notifications'], AppNotification.fromJson);
    _announcements = _list(j['announcements'], Announcement.fromJson);
    final s = j['settings'];
    _settings = s is Map
        ? AppSettings.fromJson(Map<String, dynamic>.from(s))
        : SeedData.baseSettings(DateTime.now());
  }

  void _migrateToV2() {
    const legacyMap = {
      'Baha Kaja': 'Busana Kaja',
      'Baha Tengah': 'Kedua',
      'Baha Kelod': 'Busana Kelod',
      'Munggu Baha': 'Pengabetan',
    };
    if (_settings.banjarList.isEmpty ||
        _settings.banjarList.every((b) => legacyMap.containsKey(b))) {
      _settings = _settings.copyWith(banjarList: AppSettings.defaultBanjars);
    }
    for (int i = 0; i < _users.length; i++) {
      final mapped = legacyMap[_users[i].banjar];
      if (mapped != null) _users[i] = _users[i].copyWith(banjar: mapped);
    }
    for (int i = 0; i < _orders.length; i++) {
      final mapped = legacyMap[_orders[i].banjar];
      if (mapped != null) _orders[i] = _orders[i].copyWith(banjar: mapped);
    }
    final redeemedIds = _redemptions.map((r) => r.rewardId).toSet();
    const legacyCategories = {'bibit', 'pertanian', 'alat'};
    final migratedRewards = <Reward>[];
    for (final r in _rewards) {
      if (legacyCategories.contains(r.category)) {
        if (redeemedIds.contains(r.id)) {
          migratedRewards.add(r.copyWith(isActive: false));
        }
      } else {
        migratedRewards.add(r);
      }
    }
    final existingNames =
        migratedRewards.map((r) => r.name.toLowerCase()).toSet();
    for (final r in SeedData.baseRewards(DateTime.now())) {
      if (!existingNames.contains(r.name.toLowerCase())) {
        migratedRewards.add(r);
      }
    }
    _rewards = migratedRewards;
  }

  void _persist() {
    final snapshot = _toJson();
    _saveChain = _saveChain
        .then((_) => _db.save(snapshot))
        .catchError((Object e) => debugPrint('Save error: $e'));
  }

  void _housekeeping() {
    final now = DateTime.now();
    bool changed = false;
    for (int i = 0; i < _redemptions.length; i++) {
      final r = _redemptions[i];
      if (r.status == RedemptionStatus.menunggu && now.isAfter(r.expiresAt)) {
        _redemptions[i] =
            r.copyWith(status: RedemptionStatus.kedaluwarsa, completedAt: now);
        _refundRedemption(r, 'Kode ${r.code} kedaluwarsa');
        changed = true;
      }
    }
    if (_notifications.length > 400) {
      _notifications.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _notifications = _notifications.take(300).toList();
      changed = true;
    }
    if (changed) _persist();
  }

  static T? _first<T>(Iterable<T> items, bool Function(T) test) {
    for (final e in items) {
      if (test(e)) return e;
    }
    return null;
  }

  AppUser? _userById(String? id) =>
      id == null ? null : _first(_users, (u) => u.id == id);
  AppUser? _userByPhone(String phoneRaw) {
    final p = Validators.normalizePhone(phoneRaw);
    return _first(_users, (u) => u.phone == p);
  }

  PickupOrder? _orderById(String id) => _first(_orders, (o) => o.id == id);
  Reward? _rewardById(String id) => _first(_rewards, (r) => r.id == id);
  AppUser? get _currentUser => _userById(_sessionId);

  void _replaceUser(AppUser u) {
    final i = _users.indexWhere((e) => e.id == u.id);
    if (i >= 0) _users[i] = u;
  }

  void _replaceOrder(PickupOrder o) {
    final i = _orders.indexWhere((e) => e.id == o.id);
    if (i >= 0) _orders[i] = o;
  }

  void _notify(String userId, String title, String body, String type) {
    _notifications.insert(
      0,
      AppNotification(
        id: IdGen.id(),
        userId: userId,
        title: title,
        body: body,
        type: type,
        createdAt: DateTime.now(),
      ),
    );
  }

  void _notifyRole(UserRole role, String title, String body, String type) {
    for (final u in _users.where((u) => u.role == role && u.isActive)) {
      _notify(u.id, title, body, type);
    }
  }

  bool _isServiceDay(DateTime d) => _settings.serviceDays.contains(d.weekday);

  double _bookedKg(DateTime date) {
    double sum = 0;
    for (final o in _orders) {
      if (o.status.countsForQuota && Fmt.sameDay(o.pickupDate, date)) {
        sum += o.officialKg ?? o.estimatedKg;
      }
    }
    return sum;
  }

  double _quotaRemaining(DateTime date) {
    final r = _settings.dailyQuotaKg - _bookedKg(date);
    return r < 0 ? 0 : r;
  }

  String _nextOrderCode() {
    int maxNo = 400;
    for (final o in _orders) {
      final n = int.tryParse(o.code.replaceAll(RegExp(r'[^0-9]'), ''));
      if (n != null && n > maxNo) maxNo = n;
    }
    return 'KB-${(maxNo + 1).toString().padLeft(4, '0')}';
  }

  String _uniqueRedemptionCode() {
    String code;
    do {
      code = 'TKR-${IdGen.code(4)}';
    } while (_redemptions.any((r) => r.code == code));
    return code;
  }

  (int, int) _calculatePoints(double kg, CompostQuality quality) {
    double base = kg * _settings.pointsPerKg;
    if (quality == CompostQuality.cukup) {
      base = base * _settings.cukupPercent / 100;
    }
    final bonus = (quality == CompostQuality.baik && kg >= _settings.bonusMinKg)
        ? _settings.bonusPoints
        : 0;
    return (base.round(), bonus);
  }

  @override
  Future<AppDataSnapshot> fetchSnapshot() async {
    _housekeeping();
    return AppDataSnapshot(
      currentUserId: _sessionId,
      users: List.unmodifiable(_users),
      orders: List.unmodifiable(_orders),
      rewards: List.unmodifiable(_rewards),
      redemptions: List.unmodifiable(_redemptions),
      ledger: List.unmodifiable(_ledger),
      complaints: List.unmodifiable(_complaints),
      notifications: List.unmodifiable(_notifications),
      announcements: List.unmodifiable(_announcements),
      settings: _settings,
    );
  }

  @override
  Future<bool> getOnboardingSeen() => _db.getOnboardingSeen();
  @override
  Future<void> setOnboardingSeen(bool value) => _db.setOnboardingSeen(value);
  @override
  Future<double> getTextScale() => _db.getTextScale();
  @override
  Future<void> setTextScale(double value) => _db.setTextScale(value);

  @override
  Future<String?> login(String phone, String pin) async {
    final u = _userByPhone(phone);
    if (u == null) return 'Nomor HP belum terdaftar. Silakan daftar terlebih dahulu.';
    if (!u.isActive) return 'Akun Anda sedang dinonaktifkan. Silakan hubungi Admin Desa.';
    if (u.pinHash != Security.hashPin(u.id, pin)) {
      return 'PIN salah. Silakan periksa kembali.';
    }
    _sessionId = u.id;
    _housekeeping();
    await _db.setSession(u.id);
    return null;
  }

  @override
  Future<String?> register({
    required String name,
    required String phone,
    required String pin,
    required String banjar,
    required String address,
  }) async {
    final p = Validators.normalizePhone(phone);
    if (_userByPhone(p) != null) {
      return 'Nomor HP ini sudah terdaftar. Silakan masuk.';
    }
    final id = IdGen.id();
    final user = AppUser(
      id: id,
      name: name.trim(),
      phone: p,
      pinHash: Security.hashPin(id, pin),
      role: UserRole.warga,
      banjar: banjar,
      address: address.trim(),
      createdAt: DateTime.now(),
    );
    _users.add(user);
    _sessionId = id;
    _notify(
      id,
      'Selamat datang, ${user.name}!',
      'Akun GoBaha Anda sudah aktif. Yuk setor kompos pertama Anda dan kumpulkan poin.',
      'info',
    );
    _notifyRole(
      UserRole.admin,
      'Warga baru terdaftar',
      '${user.name} (${Fmt.banjarLabel(banjar)}) baru saja mendaftar.',
      'info',
    );
    _persist();
    await _db.setSession(id);
    return null;
  }

  @override
  Future<void> logout() async {
    _sessionId = null;
    await _db.setSession(null);
  }

  @override
  Future<String?> changePin(String oldPin, String newPin) async {
    final u = _currentUser;
    if (u == null) return 'Sesi berakhir, silakan masuk kembali.';
    if (u.pinHash != Security.hashPin(u.id, oldPin)) return 'PIN lama salah.';
    if (oldPin == newPin) return 'PIN baru harus berbeda dari PIN lama.';
    _replaceUser(u.copyWith(pinHash: Security.hashPin(u.id, newPin)));
    _persist();
    return null;
  }

  @override
  Future<String?> deleteOwnAccount(String pin) async {
    final u = _currentUser;
    if (u == null) return 'Sesi berakhir, silakan masuk kembali.';
    if (u.pinHash != Security.hashPin(u.id, pin)) {
      return 'PIN salah. Penghapusan akun dibatalkan.';
    }
    if (u.role == UserRole.admin) {
      final activeAdmins =
          _users.where((x) => x.role == UserRole.admin && x.isActive).length;
      if (activeAdmins <= 1) {
        return 'Admin Desa terakhir tidak dapat menghapus akun sendiri.';
      }
    }

    final now = DateTime.now();
    // Batalkan penukaran menunggu & kembalikan stok desa.
    for (int i = 0; i < _redemptions.length; i++) {
      final r = _redemptions[i];
      if (r.wargaId == u.id && r.status == RedemptionStatus.menunggu) {
        _redemptions[i] = r.copyWith(
          status: RedemptionStatus.dibatalkan,
          completedAt: now,
          handledBy: 'Akun dihapus',
        );
        final ri = _rewards.indexWhere((e) => e.id == r.rewardId);
        if (ri >= 0) {
          _rewards[ri] = _rewards[ri].copyWith(stock: _rewards[ri].stock + 1);
        }
      }
    }

    // Batalkan setoran menunggu/ditugaskan & anonimkan histori.
    for (int i = 0; i < _orders.length; i++) {
      final o = _orders[i];
      if (o.wargaId == u.id) {
        final cancelPending = o.status == OrderStatus.menunggu ||
            o.status == OrderStatus.ditugaskan;
        if (cancelPending && o.driverId != null) {
          _notify(
            o.driverId!,
            'Tugas ${o.code} dibatalkan',
            'Setoran dibatalkan karena akun warga dihapus.',
            'order',
          );
        }
        _orders[i] = PickupOrder(
          id: o.id,
          code: o.code,
          wargaId: o.wargaId,
          wargaName: 'Warga Dihapus',
          wargaPhone: '',
          banjar: o.banjar,
          address: '',
          estimatedKg: o.estimatedKg,
          pickupDate: o.pickupDate,
          timeSlot: o.timeSlot,
          notes: o.notes,
          photoWarga: null,
          driverId: o.driverId,
          driverName: o.driverName,
          status: cancelPending ? OrderStatus.dibatalkan : o.status,
          collected: o.collected,
          photoPickup: o.photoPickup,
          officialKg: o.officialKg,
          quality: o.quality,
          checklist: o.checklist,
          photoTps: o.photoTps,
          pointsEarned: o.pointsEarned,
          bonusPoints: o.bonusPoints,
          rejectionReason: o.rejectionReason,
          failureReason: o.failureReason,
          cancelReason: cancelPending ? 'Akun warga dihapus' : o.cancelReason,
          logs: cancelPending
              ? [
                  ...o.logs,
                  StatusLog(
                    status: OrderStatus.dibatalkan,
                    at: now,
                    actor: 'Warga Dihapus',
                    note: 'Akun warga dihapus',
                  ),
                ]
              : o.logs,
          createdAt: o.createdAt,
          updatedAt: now,
        );
      } else if (o.driverId == u.id) {
        _orders[i] = o.copyWith(driverName: 'Driver Dihapus');
      }
    }

    // Anonimkan nama pada penukaran & pengaduan.
    for (int i = 0; i < _redemptions.length; i++) {
      final r = _redemptions[i];
      if (r.wargaId == u.id) {
        _redemptions[i] = Redemption(
          id: r.id,
          code: r.code,
          wargaId: r.wargaId,
          wargaName: 'Warga Dihapus',
          rewardId: r.rewardId,
          rewardName: r.rewardName,
          price: r.price,
          status: r.status,
          createdAt: r.createdAt,
          expiresAt: r.expiresAt,
          completedAt: r.completedAt,
          handledBy: r.handledBy,
        );
      }
    }
    for (int i = 0; i < _complaints.length; i++) {
      final c = _complaints[i];
      if (c.wargaId == u.id) {
        _complaints[i] = Complaint(
          id: c.id,
          code: c.code,
          wargaId: c.wargaId,
          wargaName: 'Warga Dihapus',
          topic: c.topic,
          description: c.description,
          orderCode: c.orderCode,
          status: c.status,
          reply: c.reply,
          createdAt: c.createdAt,
          repliedAt: c.repliedAt,
        );
      }
    }

    _notifications.removeWhere((n) => n.userId == u.id);
    _replaceUser(
      AppUser(
        id: u.id,
        name: 'Warga Dihapus',
        phone: 'deleted-${u.id}',
        pinHash: '',
        role: u.role,
        banjar: '',
        address: '',
        points: 0,
        isActive: false,
        isAvailable: false,
        vehicle: '',
        createdAt: u.createdAt,
      ),
    );
    _sessionId = null;
    await _db.setSession(null);
    _persist();
    return null;
  }

  @override
  Future<String?> updateProfile({
    required String name,
    required String address,
    String? banjar,
    String? vehicle,
  }) async {
    final u = _currentUser;
    if (u == null) return 'Sesi berakhir, silakan masuk kembali.';
    _replaceUser(
      u.copyWith(
        name: name.trim(),
        address: address.trim(),
        banjar: banjar,
        vehicle: vehicle,
      ),
    );
    _persist();
    return null;
  }

  @override
  Future<void> setDriverAvailability(bool available) async {
    final u = _currentUser;
    if (u == null || u.role != UserRole.driver) return;
    _replaceUser(u.copyWith(isAvailable: available));
    _persist();
  }

  @override
  Future<void> markNotificationRead(String id) async {
    final i = _notifications.indexWhere((n) => n.id == id);
    if (i >= 0 && !_notifications[i].isRead) {
      _notifications[i] = _notifications[i].markRead();
      _persist();
    }
  }

  @override
  Future<void> markAllNotificationsRead(String userId) async {
    bool changed = false;
    for (int i = 0; i < _notifications.length; i++) {
      if (_notifications[i].userId == userId && !_notifications[i].isRead) {
        _notifications[i] = _notifications[i].markRead();
        changed = true;
      }
    }
    if (changed) _persist();
  }

  @override
  Future<void> saveFcmToken(String token, String platform) async {}

  @override
  Future<void> removeFcmToken(String token) async {}

  @override
  Future<OpResult<PickupOrder>> createOrder({
    required double estimatedKg,
    required DateTime pickupDate,
    required String timeSlot,
    required String address,
    required String notes,
    required String? photoPath,
  }) async {
    final u = _currentUser;
    if (u == null || u.role != UserRole.warga) {
      return const OpResult.fail('Hanya warga yang dapat menyetor kompos.');
    }
    if (estimatedKg < 1) return const OpResult.fail('Berat minimal 1 kg.');
    if (estimatedKg > 100) {
      return const OpResult.fail('Berat maksimal 100 kg per setoran.');
    }
    if (photoPath == null || photoPath.isEmpty) {
      return const OpResult.fail('Foto kompos wajib ditambahkan.');
    }
    if (address.trim().isEmpty) {
      return const OpResult.fail('Alamat penjemputan wajib diisi.');
    }
    if (timeSlot.isEmpty) return const OpResult.fail('Pilih jam penjemputan.');
    if (!_isServiceDay(pickupDate)) {
      return const OpResult.fail('Tanggal tersebut bukan hari layanan.');
    }
    final active = _orders
        .where((o) => o.wargaId == u.id && o.status.isActive)
        .length;
    if (active >= _settings.maxActiveOrders) {
      return OpResult.fail(
        'Anda masih punya $active setoran yang berjalan. Tunggu hingga selesai sebelum membuat setoran baru.',
      );
    }
    final remaining = _quotaRemaining(pickupDate);
    if (estimatedKg > remaining) {
      return OpResult.fail(
        remaining <= 0
            ? 'Kuota TPS 3R pada tanggal ini sudah penuh. Silakan pilih tanggal lain.'
            : 'Kuota tanggal ini tinggal ${Fmt.kg(remaining)} kg. Kurangi berat atau pilih tanggal lain.',
      );
    }
    final now = DateTime.now();
    final order = PickupOrder(
      id: IdGen.id(),
      code: _nextOrderCode(),
      wargaId: u.id,
      wargaName: u.name,
      wargaPhone: u.phone,
      banjar: u.banjar,
      address: address.trim(),
      estimatedKg: estimatedKg,
      pickupDate: Fmt.dateOnly(pickupDate),
      timeSlot: timeSlot,
      notes: notes.trim(),
      photoWarga: photoPath,
      logs: [StatusLog(status: OrderStatus.menunggu, at: now, actor: u.name)],
      createdAt: now,
      updatedAt: now,
    );
    _orders.insert(0, order);
    final msg =
        '${u.name} (${Fmt.banjarLabel(u.banjar)}) menyetor ±${Fmt.kg(estimatedKg)} kg untuk ${Fmt.date(pickupDate)}, $timeSlot.';
    _notifyRole(UserRole.tps, 'Setoran baru ${order.code}', msg, 'order');
    _notifyRole(UserRole.admin, 'Setoran baru ${order.code}', msg, 'order');
    _persist();
    return OpResult.ok(order);
  }

  @override
  Future<String?> cancelOrder(String orderId, String reason) async {
    final o = _orderById(orderId);
    final u = _currentUser;
    if (o == null || u == null) return 'Data setoran tidak ditemukan.';
    if (o.status != OrderStatus.menunggu &&
        o.status != OrderStatus.ditugaskan) {
      return 'Setoran yang sudah dijemput tidak bisa dibatalkan.';
    }
    final isOwner = o.wargaId == u.id;
    if (!isOwner && u.role != UserRole.admin && u.role != UserRole.tps) {
      return 'Anda tidak berhak membatalkan setoran ini.';
    }
    final now = DateTime.now();
    _replaceOrder(
      o.copyWith(
        status: OrderStatus.dibatalkan,
        cancelReason: reason,
        logs: [
          ...o.logs,
          StatusLog(
            status: OrderStatus.dibatalkan,
            at: now,
            actor: u.name,
            note: reason,
          ),
        ],
        updatedAt: now,
      ),
    );
    if (o.driverId != null) {
      _notify(
        o.driverId!,
        'Tugas ${o.code} dibatalkan',
        'Setoran ${o.wargaName} dibatalkan: $reason',
        'order',
      );
    }
    if (!isOwner) {
      _notify(
        o.wargaId,
        'Setoran ${o.code} dibatalkan',
        'Dibatalkan oleh ${u.role.label}: $reason',
        'order',
      );
    } else {
      _notifyRole(
        UserRole.tps,
        'Setoran ${o.code} dibatalkan warga',
        '${o.wargaName}: $reason',
        'order',
      );
    }
    _persist();
    return null;
  }

  @override
  Future<String?> assignDriver(String orderId, String driverId) async {
    final o = _orderById(orderId);
    final d = _userById(driverId);
    final u = _currentUser;
    if (o == null || d == null || u == null) return 'Data tidak ditemukan.';
    if (u.role != UserRole.admin && u.role != UserRole.tps) {
      return 'Anda tidak berhak menugaskan driver.';
    }
    if (!d.isActive) return 'Driver ini sedang nonaktif.';
    if (o.status != OrderStatus.menunggu &&
        o.status != OrderStatus.ditugaskan) {
      return 'Setoran ini sudah tidak bisa ditugaskan ulang.';
    }
    final previous = o.driverId;
    final now = DateTime.now();
    _replaceOrder(
      o.copyWith(
        driverId: d.id,
        driverName: d.name,
        status: OrderStatus.ditugaskan,
        logs: [
          ...o.logs,
          StatusLog(
            status: OrderStatus.ditugaskan,
            at: now,
            actor: u.name,
            note: 'Driver: ${d.name}',
          ),
        ],
        updatedAt: now,
      ),
    );
    if (previous != null && previous != d.id) {
      _notify(
        previous,
        'Tugas ${o.code} dialihkan',
        'Tugas penjemputan ${o.wargaName} dialihkan ke driver lain.',
        'order',
      );
    }
    _notify(
      d.id,
      'Tugas baru ${o.code}',
      'Jemput kompos ${o.wargaName} (±${Fmt.kg(o.estimatedKg)} kg) — ${Fmt.relativeDay(o.pickupDate)}, ${o.timeSlot}. ${o.address}',
      'order',
    );
    _notify(
      o.wargaId,
      'Driver sudah ditugaskan',
      '${d.name} akan menjemput kompos Anda ${Fmt.relativeDay(o.pickupDate).toLowerCase()} pukul ${o.timeSlot}.',
      'order',
    );
    _persist();
    return null;
  }

  String? _driverGuard(PickupOrder? o) {
    final u = _currentUser;
    if (o == null || u == null) return 'Data tidak ditemukan.';
    if (u.role == UserRole.driver && o.driverId != u.id) {
      return 'Tugas ini bukan milik Anda.';
    }
    return null;
  }

  @override
  Future<String?> startPickup(String orderId) async {
    final o = _orderById(orderId);
    final err = _driverGuard(o);
    if (err != null) return err;
    if (o!.status != OrderStatus.ditugaskan) {
      return 'Tugas ini tidak dalam status siap dijemput.';
    }
    final now = DateTime.now();
    _replaceOrder(
      o.copyWith(
        status: OrderStatus.dijemput,
        logs: [
          ...o.logs,
          StatusLog(
            status: OrderStatus.dijemput,
            at: now,
            actor: _currentUser!.name,
          ),
        ],
        updatedAt: now,
      ),
    );
    _notify(
      o.wargaId,
      'Driver sedang menuju rumah Anda',
      '${o.driverName ?? 'Driver'} sedang dalam perjalanan untuk menjemput kompos ${o.code}.',
      'order',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> confirmCollected(String orderId, String? photoPath) async {
    final o = _orderById(orderId);
    final err = _driverGuard(o);
    if (err != null) return err;
    if (o!.status != OrderStatus.dijemput) {
      return 'Mulai penjemputan terlebih dahulu.';
    }
    if (photoPath == null || photoPath.isEmpty) {
      return 'Foto bukti pengambilan wajib ditambahkan.';
    }
    _replaceOrder(o.copyWith(collected: true, photoPickup: photoPath));
    _notify(
      o.wargaId,
      'Kompos sudah diambil',
      'Kompos ${o.code} sudah diambil driver dan sedang dibawa ke TPS 3R.',
      'order',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> confirmDelivered(String orderId) async {
    final o = _orderById(orderId);
    final err = _driverGuard(o);
    if (err != null) return err;
    if (o!.status != OrderStatus.dijemput || !o.collected) {
      return 'Konfirmasi pengambilan terlebih dahulu.';
    }
    final now = DateTime.now();
    _replaceOrder(
      o.copyWith(
        status: OrderStatus.diantar,
        logs: [
          ...o.logs,
          StatusLog(
            status: OrderStatus.diantar,
            at: now,
            actor: _currentUser!.name,
          ),
        ],
        updatedAt: now,
      ),
    );
    _notifyRole(
      UserRole.tps,
      'Kompos ${o.code} tiba',
      'Kompos ${o.wargaName} (±${Fmt.kg(o.estimatedKg)} kg) siap ditimbang.',
      'order',
    );
    _notify(
      o.wargaId,
      'Kompos tiba di TPS 3R',
      'Kompos ${o.code} sudah sampai di TPS 3R dan akan segera ditimbang.',
      'order',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> failPickup(String orderId, String reason) async {
    final o = _orderById(orderId);
    final err = _driverGuard(o);
    if (err != null) return err;
    if (o!.status != OrderStatus.ditugaskan &&
        o.status != OrderStatus.dijemput) {
      return 'Status tugas ini tidak bisa dilaporkan gagal.';
    }
    final now = DateTime.now();
    _replaceOrder(
      o.copyWith(
        status: OrderStatus.gagal,
        failureReason: reason,
        logs: [
          ...o.logs,
          StatusLog(
            status: OrderStatus.gagal,
            at: now,
            actor: _currentUser!.name,
            note: reason,
          ),
        ],
        updatedAt: now,
      ),
    );
    _notify(
      o.wargaId,
      'Penjemputan ${o.code} gagal',
      'Alasan: $reason. Silakan buat setoran baru atau hubungi Admin Desa.',
      'order',
    );
    _notifyRole(
      UserRole.admin,
      'Gagal jemput ${o.code}',
      '${o.driverName ?? 'Driver'}: $reason',
      'order',
    );
    _notifyRole(
      UserRole.tps,
      'Gagal jemput ${o.code}',
      '${o.driverName ?? 'Driver'}: $reason',
      'order',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> verifyOrder({
    required String orderId,
    required double officialKg,
    required CompostQuality quality,
    required List<String> checklist,
    String? photoPath,
  }) async {
    final o = _orderById(orderId);
    final u = _currentUser;
    if (o == null || u == null) return 'Data tidak ditemukan.';
    if (u.role != UserRole.tps && u.role != UserRole.admin) {
      return 'Hanya petugas TPS 3R yang dapat memverifikasi.';
    }
    if (o.status != OrderStatus.diantar) {
      return 'Kompos ini belum tiba di TPS 3R.';
    }
    if (officialKg <= 0 || officialKg > 200) {
      return 'Berat timbangan tidak valid.';
    }
    final warga = _userById(o.wargaId);
    if (warga == null) return 'Akun warga tidak ditemukan.';

    final (pts, bonus) = _calculatePoints(officialKg, quality);
    final total = pts + bonus;
    final now = DateTime.now();
    _replaceOrder(
      o.copyWith(
        status: OrderStatus.selesai,
        officialKg: officialKg,
        quality: quality,
        checklist: checklist,
        photoTps: photoPath,
        pointsEarned: pts,
        bonusPoints: bonus,
        logs: [
          ...o.logs,
          StatusLog(
            status: OrderStatus.selesai,
            at: now,
            actor: u.name,
            note: '${Fmt.kg(officialKg)} kg, kualitas ${quality.label}, +$total poin',
          ),
        ],
        updatedAt: now,
      ),
    );
    final newBalance = warga.points + total;
    _replaceUser(warga.copyWith(points: newBalance));
    _ledger.insert(
      0,
      LedgerEntry(
        id: IdGen.id(),
        wargaId: warga.id,
        description: 'Setoran ${o.code} (${Fmt.kg(officialKg)} kg)',
        delta: total,
        balanceAfter: newBalance,
        type: 'setor',
        createdAt: now,
      ),
    );
    _notify(
      warga.id,
      'Poin masuk +${Fmt.number(total)}',
      'Kompos ${o.code} ditimbang ${Fmt.kg(officialKg)} kg (kualitas ${quality.label}). Saldo Anda kini ${Fmt.number(newBalance)} poin.',
      'points',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> rejectOrder(String orderId, String reason) async {
    final o = _orderById(orderId);
    final u = _currentUser;
    if (o == null || u == null) return 'Data tidak ditemukan.';
    if (u.role != UserRole.tps && u.role != UserRole.admin) {
      return 'Hanya petugas TPS 3R yang dapat menolak.';
    }
    if (o.status != OrderStatus.diantar) {
      return 'Kompos ini belum tiba di TPS 3R.';
    }
    final now = DateTime.now();
    _replaceOrder(
      o.copyWith(
        status: OrderStatus.ditolak,
        rejectionReason: reason,
        logs: [
          ...o.logs,
          StatusLog(
            status: OrderStatus.ditolak,
            at: now,
            actor: u.name,
            note: reason,
          ),
        ],
        updatedAt: now,
      ),
    );
    _notify(
      o.wargaId,
      'Kompos ${o.code} ditolak',
      'Alasan: $reason. Lihat Panduan Kompos agar setoran berikutnya diterima.',
      'order',
    );
    _persist();
    return null;
  }

  @override
  Future<OpResult<Redemption>> redeem(String rewardId) async {
    final u = _currentUser;
    final r = _rewardById(rewardId);
    if (u == null || u.role != UserRole.warga) {
      return const OpResult.fail('Hanya warga yang dapat menukar poin.');
    }
    if (r == null || !r.isActive) {
      return const OpResult.fail('Hadiah tidak tersedia.');
    }
    if (r.stock <= 0) return const OpResult.fail('Stok hadiah sudah habis.');
    if (u.points < r.price) {
      return OpResult.fail(
        'Poin belum cukup. Anda butuh ${Fmt.number(r.price - u.points)} poin lagi.',
      );
    }
    final now = DateTime.now();
    final balance = u.points - r.price;
    _replaceUser(u.copyWith(points: balance));
    final ri = _rewards.indexWhere((e) => e.id == r.id);
    _rewards[ri] = r.copyWith(stock: r.stock - 1);
    final red = Redemption(
      id: IdGen.id(),
      code: _uniqueRedemptionCode(),
      wargaId: u.id,
      wargaName: u.name,
      rewardId: r.id,
      rewardName: r.name,
      price: r.price,
      createdAt: now,
      expiresAt: now.add(Duration(days: _settings.redemptionValidDays)),
    );
    _redemptions.insert(0, red);
    _ledger.insert(
      0,
      LedgerEntry(
        id: IdGen.id(),
        wargaId: u.id,
        description: 'Tukar ${r.name}',
        delta: -r.price,
        balanceAfter: balance,
        type: 'tukar',
        createdAt: now,
      ),
    );
    _notify(
      u.id,
      'Penukaran berhasil',
      'Kode ${red.code} untuk ${r.name}. Ambil di Kantor Desa sebelum ${Fmt.date(red.expiresAt)}.',
      'reward',
    );
    _notifyRole(
      UserRole.admin,
      'Penukaran baru ${red.code}',
      '${u.name} menukar ${r.name}.',
      'reward',
    );
    _persist();
    return OpResult.ok(red);
  }

  @override
  Future<String?> completeRedemption(String redemptionId) async {
    final u = _currentUser;
    final i = _redemptions.indexWhere((r) => r.id == redemptionId);
    if (u == null || i < 0) return 'Kode penukaran tidak ditemukan.';
    final r = _redemptions[i];
    if (r.status != RedemptionStatus.menunggu) {
      return 'Kode ini berstatus "${r.status.label}".';
    }
    if (DateTime.now().isAfter(r.expiresAt)) {
      _housekeeping();
      return 'Kode ini sudah kedaluwarsa. Poin otomatis dikembalikan ke warga.';
    }
    _redemptions[i] = r.copyWith(
      status: RedemptionStatus.diambil,
      completedAt: DateTime.now(),
      handledBy: u.name,
    );
    _notify(
      r.wargaId,
      'Hadiah sudah diambil',
      '${r.rewardName} (kode ${r.code}) sudah Anda terima. Terima kasih!',
      'reward',
    );
    _persist();
    return null;
  }

  void _refundRedemption(Redemption r, String description) {
    final w = _userById(r.wargaId);
    if (w != null && w.isActive) {
      final bal = w.points + r.price;
      _replaceUser(w.copyWith(points: bal));
      _ledger.insert(
        0,
        LedgerEntry(
          id: IdGen.id(),
          wargaId: w.id,
          description: description,
          delta: r.price,
          balanceAfter: bal,
          type: 'refund',
          createdAt: DateTime.now(),
        ),
      );
      _notify(
        w.id,
        'Poin dikembalikan',
        '$description. ${Fmt.number(r.price)} poin dikembalikan ke saldo Anda.',
        'points',
      );
    }
    final ri = _rewards.indexWhere((e) => e.id == r.rewardId);
    if (ri >= 0) {
      _rewards[ri] = _rewards[ri].copyWith(stock: _rewards[ri].stock + 1);
    }
  }

  @override
  Future<String?> cancelRedemption(String redemptionId) async {
    final u = _currentUser;
    final i = _redemptions.indexWhere((r) => r.id == redemptionId);
    if (u == null || i < 0) return 'Data tidak ditemukan.';
    final r = _redemptions[i];
    if (r.status != RedemptionStatus.menunggu) {
      return 'Penukaran ini sudah tidak bisa dibatalkan.';
    }
    if (u.role == UserRole.warga && r.wargaId != u.id) {
      return 'Anda tidak berhak membatalkan penukaran ini.';
    }
    _redemptions[i] = r.copyWith(
      status: RedemptionStatus.dibatalkan,
      completedAt: DateTime.now(),
      handledBy: u.name,
    );
    _refundRedemption(r, 'Batal tukar ${r.rewardName}');
    _persist();
    return null;
  }

  @override
  Future<String?> upsertReward(Reward reward) async {
    if (reward.name.trim().isEmpty) return 'Nama hadiah wajib diisi.';
    if (reward.price <= 0) return 'Harga poin harus lebih dari 0.';
    if (reward.stock < 0) return 'Stok tidak boleh negatif.';
    final i = _rewards.indexWhere((r) => r.id == reward.id);
    if (i >= 0) {
      _rewards[i] = reward;
    } else {
      _rewards.add(reward);
    }
    _persist();
    return null;
  }

  @override
  Future<String> deleteReward(String rewardId) async {
    final pending = _redemptions.any(
      (r) => r.rewardId == rewardId && r.status == RedemptionStatus.menunggu,
    );
    final used = _redemptions.any((r) => r.rewardId == rewardId);
    final i = _rewards.indexWhere((r) => r.id == rewardId);
    if (i < 0) return 'Hadiah tidak ditemukan.';
    if (pending || used) {
      _rewards[i] = _rewards[i].copyWith(isActive: false);
      _persist();
      return 'Hadiah memiliki riwayat penukaran, jadi dinonaktifkan (tidak dihapus).';
    }
    _rewards.removeAt(i);
    _persist();
    return 'Hadiah dihapus.';
  }

  @override
  Future<String?> adjustPoints(String wargaId, int delta, String reason) async {
    final w = _userById(wargaId);
    final u = _currentUser;
    if (w == null || u == null) return 'Data tidak ditemukan.';
    if (u.role != UserRole.admin) {
      return 'Hanya Admin Desa yang dapat mengoreksi poin.';
    }
    if (delta == 0) return 'Jumlah koreksi tidak boleh 0.';
    final bal = w.points + delta;
    if (bal < 0) return 'Saldo warga tidak boleh minus.';
    _replaceUser(w.copyWith(points: bal));
    _ledger.insert(
      0,
      LedgerEntry(
        id: IdGen.id(),
        wargaId: w.id,
        description: 'Koreksi admin: $reason',
        delta: delta,
        balanceAfter: bal,
        type: 'koreksi',
        createdAt: DateTime.now(),
      ),
    );
    _notify(
      w.id,
      'Koreksi poin ${Fmt.signedPoints(delta)}',
      'Alasan: $reason. Saldo kini ${Fmt.number(bal)} poin.',
      'points',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> addUser({
    required String name,
    required String phone,
    required UserRole role,
    required String pin,
    String banjar = '',
    String address = '',
    String vehicle = '',
  }) async {
    final p = Validators.normalizePhone(phone);
    if (_userByPhone(p) != null) return 'Nomor HP sudah dipakai akun lain.';
    final id = IdGen.id();
    _users.add(
      AppUser(
        id: id,
        name: name.trim(),
        phone: p,
        pinHash: Security.hashPin(id, pin),
        role: role,
        banjar: banjar,
        address: address.trim(),
        vehicle: vehicle.trim(),
        createdAt: DateTime.now(),
      ),
    );
    _notify(
      id,
      'Selamat datang di GoBaha',
      'Akun ${role.label} Anda sudah dibuat oleh Admin Desa.',
      'info',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> updateUser(
    String id, {
    required String name,
    required String phone,
    required UserRole role,
    String banjar = '',
    String address = '',
    String vehicle = '',
  }) async {
    final u = _userById(id);
    if (u == null) return 'Pengguna tidak ditemukan.';
    final p = Validators.normalizePhone(phone);
    final other = _userByPhone(p);
    if (other != null && other.id != id) {
      return 'Nomor HP sudah dipakai akun lain.';
    }
    if (u.id == _sessionId && role != u.role) {
      return 'Anda tidak bisa mengubah peran akun sendiri.';
    }
    _replaceUser(
      u.copyWith(
        name: name.trim(),
        phone: p,
        role: role,
        banjar: banjar,
        address: address.trim(),
        vehicle: vehicle.trim(),
      ),
    );
    _persist();
    return null;
  }

  @override
  Future<String?> setUserActive(String id, bool active) async {
    final u = _userById(id);
    if (u == null) return 'Pengguna tidak ditemukan.';
    if (u.id == _sessionId) return 'Anda tidak bisa menonaktifkan akun sendiri.';
    if (!active && u.role == UserRole.admin) {
      final admins =
          _users.where((x) => x.role == UserRole.admin && x.isActive).length;
      if (admins <= 1) return 'Harus ada minimal satu Admin Desa yang aktif.';
    }
    _replaceUser(u.copyWith(isActive: active));
    _persist();
    return null;
  }

  @override
  Future<String?> resetPin(String id, String newPin) async {
    final u = _userById(id);
    if (u == null) return 'Pengguna tidak ditemukan.';
    _replaceUser(u.copyWith(pinHash: Security.hashPin(u.id, newPin)));
    _notify(
      u.id,
      'PIN diatur ulang',
      'PIN akun Anda telah diatur ulang oleh Admin Desa. Segera ganti PIN di menu Profil.',
      'info',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> submitComplaint({
    required String topic,
    required String description,
    String orderCode = '',
  }) async {
    final u = _currentUser;
    if (u == null) return 'Sesi berakhir, silakan masuk kembali.';
    if (description.trim().length < 10) {
      return 'Mohon jelaskan masalah minimal 10 huruf.';
    }
    int maxNo = 0;
    for (final c in _complaints) {
      final n = int.tryParse(c.code.replaceAll(RegExp(r'[^0-9]'), ''));
      if (n != null && n > maxNo) maxNo = n;
    }
    final code = 'PGD-${(maxNo + 1).toString().padLeft(3, '0')}';
    _complaints.insert(
      0,
      Complaint(
        id: IdGen.id(),
        code: code,
        wargaId: u.id,
        wargaName: u.name,
        topic: topic,
        description: description.trim(),
        orderCode: orderCode,
        createdAt: DateTime.now(),
      ),
    );
    _notifyRole(
      UserRole.admin,
      'Pengaduan baru $code',
      '${u.name}: $topic',
      'complaint',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> replyComplaint(
    String id,
    String reply,
    ComplaintStatus status,
  ) async {
    final i = _complaints.indexWhere((c) => c.id == id);
    if (i < 0) return 'Pengaduan tidak ditemukan.';
    if (reply.trim().isEmpty && status == ComplaintStatus.selesai) {
      return 'Tulis balasan sebelum menandai selesai.';
    }
    final c = _complaints[i];
    _complaints[i] = c.copyWith(
      status: status,
      reply: reply.trim().isEmpty ? c.reply : reply.trim(),
      repliedAt: reply.trim().isEmpty ? c.repliedAt : DateTime.now(),
    );
    _notify(
      c.wargaId,
      'Tanggapan pengaduan ${c.code}',
      reply.trim().isEmpty
          ? 'Status pengaduan Anda: ${status.label}.'
          : reply.trim(),
      'complaint',
    );
    _persist();
    return null;
  }

  @override
  Future<String?> upsertAnnouncement(
    Announcement a, {
    bool broadcast = false,
  }) async {
    if (a.title.trim().isEmpty) return 'Judul wajib diisi.';
    if (a.body.trim().isEmpty) return 'Isi pengumuman wajib diisi.';
    final i = _announcements.indexWhere((e) => e.id == a.id);
    if (i >= 0) {
      _announcements[i] = a;
    } else {
      _announcements.insert(0, a);
    }
    if (broadcast && a.isActive) {
      _notifyRole(UserRole.warga, a.title, a.body, 'info');
      _notifyRole(UserRole.driver, a.title, a.body, 'info');
    }
    _persist();
    return null;
  }

  @override
  Future<void> deleteAnnouncement(String id) async {
    _announcements.removeWhere((a) => a.id == id);
    _persist();
  }

  @override
  Future<String?> updateSettings(AppSettings next) async {
    if (next.pointsPerKg <= 0) return 'Poin per kg harus lebih dari 0.';
    if (next.cukupPercent < 0 || next.cukupPercent > 100) {
      return 'Persentase kualitas Cukup harus 0–100.';
    }
    if (next.dailyQuotaKg <= 0) return 'Kuota harian harus lebih dari 0.';
    if (next.timeSlots.isEmpty) {
      return 'Minimal harus ada satu jam penjemputan.';
    }
    if (next.banjarList.isEmpty) return 'Minimal harus ada satu banjar.';
    if (next.serviceDays.isEmpty) return 'Pilih minimal satu hari layanan.';
    final rateChanged = next.pointsPerKg != _settings.pointsPerKg ||
        next.bonusMinKg != _settings.bonusMinKg ||
        next.bonusPoints != _settings.bonusPoints ||
        next.cukupPercent != _settings.cukupPercent;
    var s = next;
    if (rateChanged) {
      s = next.copyWith(
        rateHistory: [
          RateVersion(
            pointsPerKg: next.pointsPerKg,
            bonusMinKg: next.bonusMinKg,
            bonusPoints: next.bonusPoints,
            cukupPercent: next.cukupPercent,
            effectiveAt: DateTime.now(),
            changedBy: _currentUser?.name ?? '',
          ),
          ..._settings.rateHistory,
        ],
      );
      _notifyRole(
        UserRole.warga,
        'Tarif poin diperbarui',
        'Mulai hari ini: ${next.pointsPerKg} poin/kg (kualitas Baik). Bonus ${next.bonusPoints} poin untuk setoran ≥ ${Fmt.kg(next.bonusMinKg)} kg.',
        'points',
      );
    } else {
      s = next.copyWith(rateHistory: _settings.rateHistory);
    }
    _settings = s;
    _persist();
    return null;
  }

  @override
  Future<int> loadDemoData() async {
    if (AppConfig.isProd) return 0;
    final bundle = DemoBundle.build(
      now: DateTime.now(),
      settings: _settings,
      drivers: _users.where((u) => u.role == UserRole.driver && u.isActive).toList(),
      rewards: _rewards.where((r) => r.isActive).toList(),
    );
    final allowedUsers =
        bundle.users.where((u) => _userByPhone(u.phone) == null).toList();
    final ids = allowedUsers.map((u) => u.id).toSet();
    if (ids.isEmpty) return 0;
    _users.addAll(allowedUsers);
    final existingCodes = _orders.map((o) => o.code).toSet();
    for (final o in bundle.orders.where((o) => ids.contains(o.wargaId))) {
      if (existingCodes.contains(o.code)) {
        final fresh = _nextOrderCode();
        existingCodes.add(fresh);
        _orders.add(PickupOrder.fromJson({...o.toJson(), 'code': fresh}));
      } else {
        existingCodes.add(o.code);
        _orders.add(o);
      }
    }
    _ledger.addAll(bundle.ledger.where((e) => ids.contains(e.wargaId)));
    _redemptions.addAll(bundle.redemptions.where((e) => ids.contains(e.wargaId)));
    final existingComplaint = _complaints.map((c) => c.code).toSet();
    for (final c in bundle.complaints.where((e) => ids.contains(e.wargaId))) {
      if (!existingComplaint.contains(c.code)) _complaints.add(c);
    }
    _persist();
    return allowedUsers.length;
  }

  @override
  Future<void> resetAllData() async {
    if (AppConfig.isProd) return;
    await _saveChain;
    await _db.clear();
    _seedBase();
    _sessionId = null;
    await _db.save(_toJson());
  }

  @override
  Future<void> flush() => _saveChain;
}

/// Repository memori khusus unit test.
class MemoryAppRepository extends LocalAppRepository {
  MemoryAppRepository([MemoryDatabaseService? database])
      : super(database ?? MemoryDatabaseService());
}
