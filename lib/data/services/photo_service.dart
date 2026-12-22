import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/utils/id_generator.dart';

class _SignedUrlEntry {
  final String url;
  final DateTime expiresAt;
  const _SignedUrlEntry(this.url, this.expiresAt);
}

/// Mengambil foto terkompresi (kamera / galeri), menyimpannya secara lokal,
/// mengunggahnya ke bucket privat Supabase `compost-photos`, dan mengelola
/// cache signed URL untuk pratinjau aman.
class PhotoService {
  PhotoService._();

  static const String bucket = 'compost-photos';
  static final ImagePicker _picker = ImagePicker();
  static final Map<String, _SignedUrlEntry> _signedCache = {};

  static bool isRemoteUrl(String? path) {
    if (path == null) return false;
    return path.startsWith('http://') || path.startsWith('https://');
  }

  static bool isStoragePath(String? path) {
    if (path == null || path.isEmpty) return false;
    return path.startsWith('warga/') ||
        path.startsWith('pickup/') ||
        path.startsWith('tps/');
  }

  static Future<String?> pick({required bool fromCamera}) async {
    final XFile? file = await _picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 70,
    );
    if (file == null) return null;

    try {
      final dir = await getApplicationDocumentsDirectory();
      final photoDir = Directory('${dir.path}/photos');
      if (!await photoDir.exists()) {
        await photoDir.create(recursive: true);
      }
      final target = '${photoDir.path}/${IdGen.id()}.jpg';
      await File(file.path).copy(target);
      return target;
    } catch (_) {
      return file.path;
    }
  }

  /// Unggah file lokal ke bucket privat `compost-photos` dan kembalikan path objek.
  static Future<String> uploadToSupabase({
    required SupabaseClient client,
    required String localPath,
    required String storagePath,
  }) async {
    if (isRemoteUrl(localPath) || isStoragePath(localPath)) {
      return localPath;
    }
    final file = File(localPath);
    if (!await file.exists()) {
      throw Exception('File foto tidak ditemukan di perangkat.');
    }
    final bytes = await file.readAsBytes();
    final lower = localPath.toLowerCase();
    final contentType = lower.endsWith('.png')
        ? 'image/png'
        : lower.endsWith('.webp')
            ? 'image/webp'
            : 'image/jpeg';

    await client.storage.from(bucket).uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: true),
        );
    _signedCache.remove(storagePath);
    return storagePath;
  }

  /// Menghasilkan signed URL 1 jam (di-cache 50 menit di memori).
  static Future<String?> resolveSignedUrl(String storagePath) async {
    if (isRemoteUrl(storagePath)) return storagePath;
    if (!isStoragePath(storagePath)) return null;

    final now = DateTime.now();
    final cached = _signedCache[storagePath];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      return cached.url;
    }

    try {
      final url = await Supabase.instance.client.storage
          .from(bucket)
          .createSignedUrl(storagePath, 3600);
      _signedCache[storagePath] =
          _SignedUrlEntry(url, now.add(const Duration(minutes: 50)));
      return url;
    } catch (_) {
      return null;
    }
  }

  static void clearSignedUrlCache() => _signedCache.clear();

  static bool exists(String? path) {
    if (path == null || path.isEmpty) return false;
    if (isRemoteUrl(path) || isStoragePath(path)) return true;
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }
}
