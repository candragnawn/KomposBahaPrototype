import 'dart:async';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Layanan Push Notification (Firebase Cloud Messaging) dengan guard aman.
///
/// Jika `android/app/google-services.json` belum dipasang di lingkungan dev
/// atau dijalankan pada unit test, service tetap tidak aktif tanpa crash.
///
/// Panduan setup Android:
/// 1. Buat project Firebase di https://console.firebase.google.com/
/// 2. Tambahkan aplikasi Android dengan package `id.desabaha.kompos_baha`.
/// 3. Unduh `google-services.json` dan letakkan di `android/app/google-services.json`.
class PushNotificationService {
  PushNotificationService._();

  static bool _initialized = false;
  static bool _available = false;
  static String? _currentToken;
  static StreamSubscription<String>? _refreshSub;

  static bool get isAvailable => _available;
  static String? get currentToken => _currentToken;

  static String get _platformName {
    if (kIsWeb) return 'web';
    if (Platform.isIOS) return 'ios';
    return 'android';
  }

  /// Inisialisasi Firebase secara aman (no-op jika konfigurasi belum tersedia).
  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await Firebase.initializeApp();
      _available = true;
    } catch (e) {
      _available = false;
      debugPrint('PushNotificationService inactive (Firebase belum dikonfigurasi): $e');
    }
  }

  /// Minta izin notifikasi, ambil token FCM, dan dengarkan pembaruan token.
  static Future<void> registerToken(
    Future<void> Function(String token, String platform) onSave,
  ) async {
    if (!_available) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;

      await _refreshSub?.cancel();
      _refreshSub = messaging.onRegistered.listen((newToken) async {
        _currentToken = newToken;
        try {
          await onSave(newToken, _platformName);
        } catch (e) {
          debugPrint('FCM token registration save error: $e');
        }
      });

      await messaging.register();
    } catch (e) {
      debugPrint('FCM registerToken error: $e');
    }
  }

  /// Hapus token FCM dari server saat pengguna keluar atau menghapus akun.
  static Future<void> unregisterToken(
    Future<void> Function(String token) onRemove,
  ) async {
    await _refreshSub?.cancel();
    _refreshSub = null;
    final token = _currentToken;
    _currentToken = null;
    if (token == null || token.isEmpty) return;
    try {
      await onRemove(token);
    } catch (e) {
      debugPrint('FCM unregisterToken error: $e');
    }
  }
}
