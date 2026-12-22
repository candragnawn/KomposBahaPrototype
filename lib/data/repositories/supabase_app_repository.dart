import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/app_config.dart';
import '../../core/utils/id_generator.dart';
import '../../core/utils/validators.dart';
import '../models/misc_models.dart';
import '../models/order_model.dart';
import '../models/reward_model.dart';
import '../models/settings_model.dart';
import '../models/user_model.dart';
import '../services/photo_service.dart';
import 'app_repository.dart';

/// Implementasi [AppRepository] produksi yang terhubung ke Supabase
/// (PostgreSQL + RLS + Atomic RPCs + Realtime + Storage + Edge Functions).
class SupabaseAppRepository implements AppRepository {
  SupabaseAppRepository(this._client);

  static final RegExp _uuidRe = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Mengecek apakah [value] adalah UUID valid untuk kolom primary key Postgres.
  static bool isValidUuid(String value) => _uuidRe.hasMatch(value);

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  final SupabaseClient _client;
  static const _kOnboarding = 'kompos_baha_onboarding_seen';
  static const _kTextScale = 'kompos_baha_text_scale';

  RealtimeChannel? _channel;
  StreamSubscription<AuthState>? _authSub;
  Timer? _debounce;
  VoidCallback? _onRemoteChange;
  VoidCallback? _onSessionExpired;
  bool _manualSignOut = false;

  @override
  bool get isRemote => true;

  @override
  Future<void> init() async {
    _authSub?.cancel();
    _authSub = _client.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedOut && !_manualSignOut) {
        _onSessionExpired?.call();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _authSub?.cancel();
    if (_channel != null) {
      _client.removeChannel(_channel!);
      _channel = null;
    }
  }

  @override
  void subscribeRealtime(VoidCallback onRemoteChange) {
    _onRemoteChange = onRemoteChange;
    if (_channel != null) {
      _client.removeChannel(_channel!);
      _channel = null;
    }
    if (_client.auth.currentUser == null) return;

    void schedule() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 300), () {
        _onRemoteChange?.call();
      });
    }

    _channel = _client
        .channel('gobaha-live')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pickup_orders',
          callback: (_) => schedule(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'notifications',
          callback: (_) => schedule(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'redemptions',
          callback: (_) => schedule(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'rewards',
          callback: (_) => schedule(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'announcements',
          callback: (_) => schedule(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'app_settings',
          callback: (_) => schedule(),
        )
        .subscribe();
  }

  @override
  void setSessionExpiredHandler(VoidCallback onSessionExpired) {
    _onSessionExpired = onSessionExpired;
  }

  // ─── Preferensi perangkat ──────────────────────────────────────────────
  @override
  Future<bool> getOnboardingSeen() async =>
      (await SharedPreferences.getInstance()).getBool(_kOnboarding) ?? false;

  @override
  Future<void> setOnboardingSeen(bool value) async {
    await (await SharedPreferences.getInstance()).setBool(_kOnboarding, value);
  }

  @override
  Future<double> getTextScale() async =>
      (await SharedPreferences.getInstance()).getDouble(_kTextScale) ?? 1.0;

  @override
  Future<void> setTextScale(double value) async {
    await (await SharedPreferences.getInstance()).setDouble(_kTextScale, value);
  }

  // ─── Mapping helper snake_case → Dart model ────────────────────────────
  AppUser _mapUser(Map<String, dynamic> j) => AppUser(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        pinHash: '',
        role: UserRoleX.parse(j['role'] as String?),
        banjar: j['banjar'] as String? ?? '',
        address: j['address'] as String? ?? '',
        points: (j['points'] as num?)?.toInt() ?? 0,
        isActive: j['is_active'] as bool? ?? true,
        isAvailable: j['is_available'] as bool? ?? true,
        vehicle: j['vehicle'] as String? ?? '',
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
      );

  PickupOrder _mapOrder(Map<String, dynamic> j) {
    final rawLogs = j['order_status_logs'] as List? ?? const [];
    final logs = rawLogs
        .whereType<Map>()
        .map((m) => StatusLog(
              status: OrderStatusX.parse(m['status'] as String?),
              at: DateTime.tryParse(m['at'] as String? ?? '') ?? DateTime.now(),
              actor: m['actor'] as String? ?? '',
              note: m['note'] as String? ?? '',
            ))
        .toList()
      ..sort((a, b) => a.at.compareTo(b.at));

    return PickupOrder(
      id: j['id'] as String,
      code: j['code'] as String? ?? '',
      wargaId: j['warga_id'] as String? ?? '',
      wargaName: j['warga_name'] as String? ?? '',
      wargaPhone: j['warga_phone'] as String? ?? '',
      banjar: j['banjar'] as String? ?? '',
      address: j['address'] as String? ?? '',
      estimatedKg: (j['estimated_kg'] as num?)?.toDouble() ?? 0,
      pickupDate: DateTime.tryParse(j['pickup_date'] as String? ?? '') ??
          DateTime.now(),
      timeSlot: j['time_slot'] as String? ?? '',
      notes: j['notes'] as String? ?? '',
      photoWarga: j['photo_warga'] as String?,
      driverId: j['driver_id'] as String?,
      driverName: j['driver_name'] as String?,
      status: OrderStatusX.parse(j['status'] as String?),
      collected: j['collected'] as bool? ?? false,
      photoPickup: j['photo_pickup'] as String?,
      officialKg: (j['official_kg'] as num?)?.toDouble(),
      quality: CompostQualityX.parse(j['quality'] as String?),
      checklist: (j['checklist'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
      photoTps: j['photo_tps'] as String?,
      pointsEarned: (j['points_earned'] as num?)?.toInt() ?? 0,
      bonusPoints: (j['bonus_points'] as num?)?.toInt() ?? 0,
      rejectionReason: j['rejection_reason'] as String?,
      failureReason: j['failure_reason'] as String?,
      cancelReason: j['cancel_reason'] as String?,
      logs: logs,
      createdAt:
          DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
      updatedAt:
          DateTime.tryParse(j['updated_at'] as String? ?? '') ?? DateTime.now(),
    );
  }

  Reward _mapReward(Map<String, dynamic> j) => Reward(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        description: j['description'] as String? ?? '',
        price: (j['price'] as num?)?.toInt() ?? 0,
        stock: (j['stock'] as num?)?.toInt() ?? 0,
        category: j['category'] as String? ?? 'sembako',
        isActive: j['is_active'] as bool? ?? true,
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
      );

  Redemption _mapRedemption(Map<String, dynamic> j) => Redemption(
        id: j['id'] as String,
        code: j['code'] as String? ?? '',
        wargaId: j['warga_id'] as String? ?? '',
        wargaName: j['warga_name'] as String? ?? '',
        rewardId: j['reward_id'] as String? ?? '',
        rewardName: j['reward_name'] as String? ?? '',
        price: (j['price'] as num?)?.toInt() ?? 0,
        status: RedemptionStatusX.parse(j['status'] as String?),
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
        expiresAt: DateTime.tryParse(j['expires_at'] as String? ?? '') ??
            DateTime.now(),
        completedAt: j['completed_at'] == null
            ? null
            : DateTime.tryParse(j['completed_at'] as String),
        handledBy: j['handled_by'] as String? ?? '',
      );

  LedgerEntry _mapLedger(Map<String, dynamic> j) => LedgerEntry(
        id: j['id'] as String,
        wargaId: j['warga_id'] as String? ?? '',
        description: j['description'] as String? ?? '',
        delta: (j['delta'] as num?)?.toInt() ?? 0,
        balanceAfter: (j['balance_after'] as num?)?.toInt() ?? 0,
        type: j['type'] as String? ?? 'koreksi',
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
      );

  Complaint _mapComplaint(Map<String, dynamic> j) => Complaint(
        id: j['id'] as String,
        code: j['code'] as String? ?? '',
        wargaId: j['warga_id'] as String? ?? '',
        wargaName: j['warga_name'] as String? ?? '',
        topic: j['topic'] as String? ?? '',
        description: j['description'] as String? ?? '',
        orderCode: j['order_code'] as String? ?? '',
        status: ComplaintStatusX.parse(j['status'] as String?),
        reply: j['reply'] as String? ?? '',
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
        repliedAt: j['replied_at'] == null
            ? null
            : DateTime.tryParse(j['replied_at'] as String),
      );

  AppNotification _mapNotification(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as String,
        userId: j['user_id'] as String? ?? '',
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        type: j['type'] as String? ?? 'info',
        isRead: j['is_read'] as bool? ?? false,
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
      );

  Announcement _mapAnnouncement(Map<String, dynamic> j) => Announcement(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        isActive: j['is_active'] as bool? ?? true,
        isPinned: j['is_pinned'] as bool? ?? false,
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
      );

  AppSettings _mapSettings(
    Map<String, dynamic>? j,
    List<RateVersion> rateHistory,
  ) {
    if (j == null) return AppSettings(rateHistory: rateHistory);
    return AppSettings(
      pointsPerKg: (j['points_per_kg'] as num?)?.toInt() ?? 10,
      bonusMinKg: (j['bonus_min_kg'] as num?)?.toDouble() ?? 15,
      bonusPoints: (j['bonus_points'] as num?)?.toInt() ?? 20,
      cukupPercent: (j['cukup_percent'] as num?)?.toInt() ?? 75,
      dailyQuotaKg: (j['daily_quota_kg'] as num?)?.toDouble() ?? 150,
      maxActiveOrders: (j['max_active_orders'] as num?)?.toInt() ?? 2,
      redemptionValidDays: (j['redemption_valid_days'] as num?)?.toInt() ?? 7,
      timeSlots: (j['time_slots'] as List?)?.map((e) => e.toString()).toList() ??
          const ['08.00 - 10.00', '10.00 - 12.00', '14.00 - 16.00'],
      banjarList:
          (j['banjar_list'] as List?)?.map((e) => e.toString()).toList() ??
              AppSettings.defaultBanjars,
      serviceDays: (j['service_days'] as List?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [1, 2, 3, 4, 5, 6],
      adminPhone: j['admin_phone'] as String? ?? '082276939986',
      officeAddress: j['office_address'] as String? ??
          'Kantor Desa Baha, Kec. Mengwi, Kab. Badung, Bali',
      officeHours: j['office_hours'] as String? ??
          'Senin – Jumat, 08.00 – 14.00 WITA',
      rateHistory: rateHistory,
    );
  }

  RateVersion _mapRateVersion(Map<String, dynamic> j) => RateVersion(
        pointsPerKg: (j['points_per_kg'] as num?)?.toInt() ?? 10,
        bonusMinKg: (j['bonus_min_kg'] as num?)?.toDouble() ?? 15,
        bonusPoints: (j['bonus_points'] as num?)?.toInt() ?? 20,
        cukupPercent: (j['cukup_percent'] as num?)?.toInt() ?? 75,
        effectiveAt: DateTime.tryParse(j['effective_at'] as String? ?? '') ??
            DateTime.now(),
        changedBy: j['changed_by'] as String? ?? '',
      );

  // ─── Snapshot fetch ────────────────────────────────────────────────────
  @override
  Future<AppDataSnapshot> fetchSnapshot() async {
    final settingsRes = await _client
        .from('app_settings')
        .select()
        .eq('id', 1)
        .maybeSingle();

    final authUser = _client.auth.currentUser;
    if (authUser == null) {
      return AppDataSnapshot(
        currentUserId: null,
        settings: _mapSettings(settingsRes, const []),
      );
    }

    final today = DateTime.now();
    final quotaFrom = _isoDate(today);
    final quotaTo = _isoDate(today.add(const Duration(days: 30)));

    final results = await Future.wait<dynamic>([
      _client.from('users').select().isFilter('deleted_at', null),
      _client
          .from('pickup_orders')
          .select('*, order_status_logs(*)')
          .order('created_at', ascending: false),
      _client.from('rewards').select().order('price', ascending: true),
      _client
          .from('redemptions')
          .select()
          .order('created_at', ascending: false),
      _client
          .from('ledger_entries')
          .select()
          .order('created_at', ascending: false),
      _client
          .from('complaints')
          .select()
          .order('created_at', ascending: false),
      _client
          .from('notifications')
          .select()
          .order('created_at', ascending: false)
          .limit(200),
      _client
          .from('announcements')
          .select()
          .order('created_at', ascending: false),
      _client
          .from('rate_versions')
          .select()
          .order('effective_at', ascending: false),
      _client.rpc(
        'get_daily_quota_usage',
        params: {'p_from': quotaFrom, 'p_to': quotaTo},
      ),
    ]);

    final users = (results[0] as List)
        .map((e) => _mapUser(Map<String, dynamic>.from(e as Map)))
        .toList();
    final orders = (results[1] as List)
        .map((e) => _mapOrder(Map<String, dynamic>.from(e as Map)))
        .toList();
    final rewards = (results[2] as List)
        .map((e) => _mapReward(Map<String, dynamic>.from(e as Map)))
        .toList();
    final redemptions = (results[3] as List)
        .map((e) => _mapRedemption(Map<String, dynamic>.from(e as Map)))
        .toList();
    final ledger = (results[4] as List)
        .map((e) => _mapLedger(Map<String, dynamic>.from(e as Map)))
        .toList();
    final complaints = (results[5] as List)
        .map((e) => _mapComplaint(Map<String, dynamic>.from(e as Map)))
        .toList();
    final notifications = (results[6] as List)
        .map((e) => _mapNotification(Map<String, dynamic>.from(e as Map)))
        .toList();
    final announcements = (results[7] as List)
        .map((e) => _mapAnnouncement(Map<String, dynamic>.from(e as Map)))
        .toList();
    final rateHistory = (results[8] as List)
        .map((e) => _mapRateVersion(Map<String, dynamic>.from(e as Map)))
        .toList();
    final dailyBookedKg = <String, double>{};
    final rawQuota = results[9];
    if (rawQuota is List) {
      for (final row in rawQuota) {
        if (row is Map) {
          final key = row['pickup_date']?.toString();
          final kg = (row['booked_kg'] as num?)?.toDouble() ?? 0.0;
          if (key != null && key.isNotEmpty) {
            dailyBookedKg[key] = kg;
          }
        }
      }
    }

    final hasMe = users.any((u) => u.id == authUser.id && u.isActive);
    return AppDataSnapshot(
      currentUserId: hasMe ? authUser.id : null,
      users: users,
      orders: orders,
      rewards: rewards,
      redemptions: redemptions,
      ledger: ledger,
      complaints: complaints,
      notifications: notifications,
      announcements: announcements,
      settings: _mapSettings(settingsRes, rateHistory),
      dailyBookedKg: dailyBookedKg,
    );
  }

  String? _rpcError(dynamic res) {
    if (res is Map) {
      if (res['ok'] == true) return null;
      return res['error'] as String? ?? 'Operasi gagal dijalankan.';
    }
    return null;
  }

  // ─── Autentikasi & profil ──────────────────────────────────────────────
  @override
  Future<String?> login(String phone, String pin) async {
    try {
      final email = AppConfig.phoneToAuthEmail(phone);
      final res = await _client.auth.signInWithPassword(
        email: email,
        password: pin,
      );
      final uid = res.user?.id;
      if (uid == null) return 'Gagal masuk. Silakan coba lagi.';

      final profile = await _client
          .from('users')
          .select('id, is_active, deleted_at')
          .eq('id', uid)
          .maybeSingle();

      if (profile == null ||
          profile['deleted_at'] != null ||
          profile['is_active'] != true) {
        await logout();
        return 'Akun Anda tidak aktif atau sudah dihapus. Hubungi Admin Desa.';
      }
      subscribeRealtime(_onRemoteChange ?? () {});
      return null;
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> register({
    required String name,
    required String phone,
    required String pin,
    required String banjar,
    required String address,
  }) async {
    try {
      final res = await _client.functions.invoke(
        'auth-register',
        body: {
          'name': name.trim(),
          'phone': Validators.normalizePhone(phone),
          'pin': pin,
          'banjar': banjar,
          'address': address.trim(),
        },
      );
      final data = res.data;
      if (res.status >= 400 || (data is Map && data['ok'] != true)) {
        final msg = (data is Map ? data['error']?.toString() : null) ??
            'Gagal mendaftarkan akun.';
        return msg;
      }
      return await login(phone, pin);
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map && d['error'] != null) return d['error'].toString();
      return AppConfig.friendlyError(e);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<void> logout() async {
    _manualSignOut = true;
    try {
      if (_channel != null) {
        await _client.removeChannel(_channel!);
        _channel = null;
      }
      PhotoService.clearSignedUrlCache();
      await _client.auth.signOut();
    } catch (_) {
    } finally {
      _manualSignOut = false;
    }
  }

  @override
  Future<String?> changePin(String oldPin, String newPin) async {
    final user = _client.auth.currentUser;
    if (user == null || user.email == null) {
      return 'Sesi berakhir, silakan masuk kembali.';
    }
    if (oldPin == newPin) return 'PIN baru harus berbeda dari PIN lama.';
    try {
      // Verifikasi PIN lama langsung ke server Auth.
      await _client.auth.signInWithPassword(
        email: user.email!,
        password: oldPin,
      );
      await _client.auth.updateUser(UserAttributes(password: newPin));
      return null;
    } catch (e) {
      final msg = AppConfig.friendlyError(e);
      if (msg.contains('Nomor HP atau PIN salah')) return 'PIN lama salah.';
      return msg;
    }
  }

  @override
  Future<String?> deleteOwnAccount(String pin) async {
    final user = _client.auth.currentUser;
    if (user == null || user.email == null) {
      return 'Sesi berakhir, silakan masuk kembali.';
    }
    try {
      // 1. Verifikasi PIN langsung ke server Auth.
      await _client.auth.signInWithPassword(email: user.email!, password: pin);
    } catch (_) {
      return 'PIN salah. Penghapusan akun dibatalkan.';
    }
    try {
      // 2. Jalankan RPC delete_own_account (anonimisasi & hapus PII).
      final res = await _client.rpc('delete_own_account');
      final err = _rpcError(res);
      if (err != null) return err;

      // 3. Kunci permanen akun Auth (best-effort via Edge Function).
      try {
        await _client.functions.invoke(
          'admin-user-ops',
          body: {'action': 'delete_self_auth'},
        );
      } catch (e) {
        debugPrint('delete_self_auth warning: $e');
      }

      await logout();
      return null;
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> updateProfile({
    required String name,
    required String address,
    String? banjar,
    String? vehicle,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return 'Sesi berakhir, silakan masuk kembali.';
    try {
      final payload = <String, dynamic>{
        'name': name.trim(),
        'address': address.trim(),
      };
      if (banjar != null) payload['banjar'] = banjar;
      if (vehicle != null) payload['vehicle'] = vehicle.trim();
      await _client.from('users').update(payload).eq('id', uid);
      return null;
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<void> setDriverAvailability(bool available) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await _client
        .from('users')
        .update({'is_available': available}).eq('id', uid);
  }

  // ─── Notifikasi & FCM ──────────────────────────────────────────────────
  @override
  Future<void> markNotificationRead(String id) async {
    await _client.from('notifications').update({'is_read': true}).eq('id', id);
  }

  @override
  Future<void> markAllNotificationsRead(String userId) async {
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('user_id', userId)
        .eq('is_read', false);
  }

  @override
  Future<void> saveFcmToken(String token, String platform) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await _client.from('user_fcm_tokens').upsert(
      {'user_id': uid, 'token': token, 'platform': platform},
      onConflict: 'token',
    );
  }

  @override
  Future<void> removeFcmToken(String token) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await _client
        .from('user_fcm_tokens')
        .delete()
        .eq('token', token)
        .eq('user_id', uid);
  }

  // ─── Setoran ───────────────────────────────────────────────────────────
  @override
  Future<OpResult<PickupOrder>> createOrder({
    required double estimatedKg,
    required DateTime pickupDate,
    required String timeSlot,
    required String address,
    required String notes,
    required String? photoPath,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) {
      return const OpResult.fail('Sesi berakhir, silakan masuk kembali.');
    }
    if (photoPath == null || photoPath.isEmpty) {
      return const OpResult.fail('Foto kompos wajib ditambahkan.');
    }
    try {
      final storagePath = await PhotoService.uploadToSupabase(
        client: _client,
        localPath: photoPath,
        storagePath: 'warga/$uid/${IdGen.id()}.jpg',
      );
      final res = await _client.rpc(
        'create_pickup_order',
        params: {
          'p_estimated_kg': estimatedKg,
          'p_pickup_date':
              '${pickupDate.year.toString().padLeft(4, '0')}-${pickupDate.month.toString().padLeft(2, '0')}-${pickupDate.day.toString().padLeft(2, '0')}',
          'p_time_slot': timeSlot,
          'p_address': address.trim(),
          'p_notes': notes.trim(),
          'p_photo_warga': storagePath,
        },
      );
      final err = _rpcError(res);
      if (err != null) return OpResult.fail(err);
      final data = Map<String, dynamic>.from(res['data'] as Map);
      return OpResult.ok(_mapOrder(data));
    } catch (e) {
      return OpResult.fail(AppConfig.friendlyError(e));
    }
  }

  @override
  Future<String?> cancelOrder(String orderId, String reason) async {
    try {
      final res = await _client.rpc(
        'cancel_pickup_order',
        params: {'p_order_id': orderId, 'p_reason': reason},
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> assignDriver(String orderId, String driverId) async {
    try {
      final res = await _client.rpc(
        'assign_order_driver',
        params: {'p_order_id': orderId, 'p_driver_id': driverId},
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> startPickup(String orderId) async {
    try {
      final res = await _client.rpc(
        'driver_update_order_status',
        params: {'p_order_id': orderId, 'p_action': 'start_pickup'},
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> confirmCollected(String orderId, String? photoPath) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return 'Sesi berakhir, silakan masuk kembali.';
    if (photoPath == null || photoPath.isEmpty) {
      return 'Foto bukti pengambilan wajib ditambahkan.';
    }
    try {
      final storagePath = await PhotoService.uploadToSupabase(
        client: _client,
        localPath: photoPath,
        storagePath: 'pickup/$uid/$orderId/${IdGen.id()}.jpg',
      );
      final res = await _client.rpc(
        'driver_update_order_status',
        params: {
          'p_order_id': orderId,
          'p_action': 'confirm_collected',
          'p_photo_pickup': storagePath,
        },
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> confirmDelivered(String orderId) async {
    try {
      final res = await _client.rpc(
        'driver_update_order_status',
        params: {'p_order_id': orderId, 'p_action': 'confirm_delivered'},
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> failPickup(String orderId, String reason) async {
    try {
      final res = await _client.rpc(
        'driver_update_order_status',
        params: {
          'p_order_id': orderId,
          'p_action': 'fail_pickup',
          'p_reason': reason,
        },
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> verifyOrder({
    required String orderId,
    required double officialKg,
    required CompostQuality quality,
    required List<String> checklist,
    String? photoPath,
  }) async {
    try {
      String? storagePath;
      if (photoPath != null && photoPath.isNotEmpty) {
        storagePath = await PhotoService.uploadToSupabase(
          client: _client,
          localPath: photoPath,
          storagePath: 'tps/$orderId/${IdGen.id()}.jpg',
        );
      }
      final res = await _client.rpc(
        'verify_order_and_award_points',
        params: {
          'p_order_id': orderId,
          'p_official_kg': officialKg,
          'p_quality': quality.name,
          'p_checklist': checklist,
          'p_photo_tps': storagePath,
        },
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> rejectOrder(String orderId, String reason) async {
    try {
      final res = await _client.rpc(
        'reject_order',
        params: {'p_order_id': orderId, 'p_reason': reason},
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  // ─── Poin & hadiah ─────────────────────────────────────────────────────
  @override
  Future<OpResult<Redemption>> redeem(String rewardId) async {
    try {
      final res = await _client.rpc(
        'redeem_reward',
        params: {'p_reward_id': rewardId},
      );
      final err = _rpcError(res);
      if (err != null) return OpResult.fail(err);
      return OpResult.ok(
        _mapRedemption(Map<String, dynamic>.from(res['data'] as Map)),
      );
    } catch (e) {
      return OpResult.fail(AppConfig.friendlyError(e));
    }
  }

  @override
  Future<String?> completeRedemption(String redemptionId) async {
    try {
      final res = await _client.rpc(
        'complete_redemption',
        params: {'p_redemption_id': redemptionId},
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> cancelRedemption(String redemptionId) async {
    try {
      final res = await _client.rpc(
        'cancel_redemption',
        params: {'p_redemption_id': redemptionId},
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> upsertReward(Reward reward) async {
    try {
      final payload = {
        'name': reward.name.trim(),
        'description': reward.description.trim(),
        'price': reward.price,
        'stock': reward.stock,
        'category': reward.category,
        'is_active': reward.isActive,
      };
      if (isValidUuid(reward.id)) {
        await _client.from('rewards').update(payload).eq('id', reward.id);
      } else {
        await _client.from('rewards').insert(payload);
      }
      return null;
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String> deleteReward(String rewardId) async {
    try {
      final used = await _client
          .from('redemptions')
          .select('id')
          .eq('reward_id', rewardId)
          .limit(1);
      if ((used as List).isNotEmpty) {
        await _client
            .from('rewards')
            .update({'is_active': false}).eq('id', rewardId);
        return 'Hadiah memiliki riwayat penukaran, jadi dinonaktifkan (tidak dihapus).';
      }
      await _client.from('rewards').delete().eq('id', rewardId);
      return 'Hadiah dihapus.';
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> adjustPoints(String wargaId, int delta, String reason) async {
    try {
      final res = await _client.rpc(
        'adjust_user_points',
        params: {'p_warga_id': wargaId, 'p_delta': delta, 'p_reason': reason},
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  // ─── Pengguna (Admin) ──────────────────────────────────────────────────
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
    try {
      final res = await _client.functions.invoke(
        'admin-user-ops',
        body: {
          'action': 'create_user',
          'name': name.trim(),
          'phone': Validators.normalizePhone(phone),
          'role': role.name,
          'pin': pin,
          'banjar': banjar,
          'address': address.trim(),
          'vehicle': vehicle.trim(),
        },
      );
      final data = res.data;
      if (res.status >= 400 || (data is Map && data['ok'] != true)) {
        return (data is Map ? data['error']?.toString() : null) ??
            'Gagal menambahkan pengguna.';
      }
      return null;
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map && d['error'] != null) return d['error'].toString();
      return AppConfig.friendlyError(e);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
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
    try {
      final normalizedPhone = Validators.normalizePhone(phone);
      final currentRow = await _client
          .from('users')
          .select('phone')
          .eq('id', id)
          .maybeSingle();
      final oldPhone = currentRow?['phone'] as String? ?? '';

      if (normalizedPhone != oldPhone) {
        final phoneRes = await _client.functions.invoke(
          'admin-user-ops',
          body: {
            'action': 'update_user_phone',
            'target_id': id,
            'phone': normalizedPhone,
          },
        );
        final phoneData = phoneRes.data;
        if (phoneRes.status >= 400 ||
            (phoneData is Map && phoneData['ok'] != true)) {
          return (phoneData is Map ? phoneData['error']?.toString() : null) ??
              'Gagal memperbarui nomor HP akun.';
        }
      }

      await _client.from('users').update({
        'name': name.trim(),
        'role': role.name,
        'banjar': banjar,
        'address': address.trim(),
        'vehicle': vehicle.trim(),
      }).eq('id', id);
      return null;
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map && d['error'] != null) return d['error'].toString();
      return AppConfig.friendlyError(e);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> setUserActive(String id, bool active) async {
    try {
      await _client.from('users').update({'is_active': active}).eq('id', id);
      return null;
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> resetPin(String id, String newPin) async {
    try {
      final res = await _client.functions.invoke(
        'admin-user-ops',
        body: {'action': 'reset_pin', 'target_id': id, 'new_pin': newPin},
      );
      final data = res.data;
      if (res.status >= 400 || (data is Map && data['ok'] != true)) {
        return (data is Map ? data['error']?.toString() : null) ??
            'Gagal mengatur ulang PIN.';
      }
      return null;
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map && d['error'] != null) return d['error'].toString();
      return AppConfig.friendlyError(e);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  // ─── Pengaduan & pengumuman ────────────────────────────────────────────
  @override
  Future<String?> submitComplaint({
    required String topic,
    required String description,
    String orderCode = '',
  }) async {
    try {
      final res = await _client.rpc(
        'submit_complaint',
        params: {
          'p_topic': topic,
          'p_description': description.trim(),
          'p_order_code': orderCode,
        },
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> replyComplaint(
    String id,
    String reply,
    ComplaintStatus status,
  ) async {
    try {
      final res = await _client.rpc(
        'reply_complaint',
        params: {
          'p_complaint_id': id,
          'p_reply': reply.trim(),
          'p_status': status.name,
        },
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<String?> upsertAnnouncement(
    Announcement a, {
    bool broadcast = false,
  }) async {
    try {
      final payload = {
        'title': a.title.trim(),
        'body': a.body.trim(),
        'is_active': a.isActive,
        'is_pinned': a.isPinned,
      };
      String id = a.id;
      if (isValidUuid(a.id)) {
        await _client.from('announcements').update(payload).eq('id', a.id);
      } else {
        final inserted = await _client
            .from('announcements')
            .insert(payload)
            .select('id')
            .single();
        id = inserted['id'] as String;
      }
      if (broadcast && a.isActive) {
        await _client.rpc(
          'broadcast_announcement',
          params: {'p_announcement_id': id},
        );
      }
      return null;
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<void> deleteAnnouncement(String id) async {
    await _client.from('announcements').delete().eq('id', id);
  }

  // ─── Pengaturan layanan ────────────────────────────────────────────────
  @override
  Future<String?> updateSettings(AppSettings next) async {
    try {
      final res = await _client.rpc(
        'update_app_settings',
        params: {
          'p_points_per_kg': next.pointsPerKg,
          'p_bonus_min_kg': next.bonusMinKg,
          'p_bonus_points': next.bonusPoints,
          'p_cukup_percent': next.cukupPercent,
          'p_daily_quota_kg': next.dailyQuotaKg,
          'p_max_active_orders': next.maxActiveOrders,
          'p_redemption_valid_days': next.redemptionValidDays,
          'p_time_slots': next.timeSlots,
          'p_banjar_list': next.banjarList,
          'p_service_days': next.serviceDays,
          'p_admin_phone': next.adminPhone,
          'p_office_address': next.officeAddress,
          'p_office_hours': next.officeHours,
        },
      );
      return _rpcError(res);
    } catch (e) {
      return AppConfig.friendlyError(e);
    }
  }

  @override
  Future<int> loadDemoData() async => 0;

  @override
  Future<void> resetAllData() async {}

  @override
  Future<void> flush() async {}
}
