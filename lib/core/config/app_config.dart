import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../utils/validators.dart';

/// Konfigurasi runtime berbasis `--dart-define`.
///
/// Tidak ada secret key yang di-hardcode di source code.
/// Untuk produksi, teruskan nilai melalui:
/// `--dart-define=APP_ENV=prod --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`
abstract class AppConfig {
  static const String _rawAppEnv = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: '');
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');
  static const String sentryDsn = String.fromEnvironment('SENTRY_DSN', defaultValue: '');

  static const String brandName = 'GoBaha';
  static const String appId = 'id.desabaha.kompos_baha';
  static const String supportEmail = 'kadekcandra1630@gmail.com';
  static const String legalBaseUrl = 'https://candragnawn.github.io/KomposBahaPrototype/legal';
  static const String privacyPolicyUrl = '$legalBaseUrl/privacy.html';
  static const String accountDeletionUrl = '$legalBaseUrl/delete-account.html';

  /// Override khusus pengujian unit.
  @visibleForTesting
  static String? debugOverrideEnv;

  @visibleForTesting
  static bool? debugOverrideUseSupabase;

  static String get appEnv => (debugOverrideEnv ?? _rawAppEnv).toLowerCase();

  /// Bernilai `true` pada build produksi (`--dart-define=APP_ENV=prod`).
  static bool get isProd => appEnv == 'prod' || appEnv == 'production';

  /// Bernilai `true` jika kredensial publik Supabase disuntikkan saat build.
  static bool get useSupabase =>
      debugOverrideUseSupabase ?? (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty);

  /// Memetakan nomor HP menjadi email sintetis yang digunakan Supabase Auth.
  static String phoneToAuthEmail(String phoneRaw) {
    final normalized = Validators.normalizePhone(phoneRaw);
    return '$normalized@gobaha.id';
  }

  /// Mengubah error teknis/jaringan menjadi pesan ramah berbahasa Indonesia.
  static String friendlyError(Object error) {
    if (error is TimeoutException) {
      return 'Koneksi ke server terlalu lama. Silakan periksa sinyal internet lalu coba lagi.';
    }
    if (error is SocketException) {
      return 'Tidak ada koneksi internet. Periksa sinyal Wi-Fi atau data seluler Anda.';
    }
    final raw = error.toString();
    final lower = raw.toLowerCase();

    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid_credentials')) {
      return 'Nomor HP atau PIN salah. Silakan periksa kembali.';
    }
    if (lower.contains('email not confirmed')) {
      return 'Akun Anda belum aktif. Silakan hubungi Admin Desa.';
    }
    if (lower.contains('user already registered') ||
        lower.contains('already exists') ||
        lower.contains('duplicate key')) {
      return 'Nomor HP ini sudah terdaftar. Silakan masuk.';
    }
    if (lower.contains('jwt expired') ||
        lower.contains('refresh_token_not_found') ||
        lower.contains('session_not_found') ||
        lower.contains('invalid refresh token')) {
      return 'Sesi Anda telah berakhir. Silakan masuk kembali.';
    }
    if (lower.contains('rate limit') || lower.contains('too many requests')) {
      return 'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.';
    }
    if (lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('connection refused') ||
        lower.contains('network') ||
        lower.contains('clientexception')) {
      return 'Tidak dapat terhubung ke server. Periksa koneksi internet Anda lalu coba lagi.';
    }
    if (lower.contains('timeout')) {
      return 'Permintaan melebihi batas waktu. Silakan coba lagi.';
    }
    if (lower.contains('permission denied') || lower.contains('row-level security')) {
      return 'Anda tidak memiliki izin untuk melakukan tindakan ini.';
    }
    final cleaned = raw.replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    if (cleaned.isEmpty || cleaned.length > 160) {
      return 'Terjadi gangguan pada layanan. Silakan coba beberapa saat lagi.';
    }
    return cleaned;
  }
}
