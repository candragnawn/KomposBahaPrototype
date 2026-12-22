import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/services/photo_service.dart';

/// Gambar aset yang aman: jika file belum dimasukkan ke folder assets,
/// otomatis menampilkan [fallback] (tidak error/crash).
class KbImage extends StatelessWidget {
  final String path;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget? fallback;

  const KbImage(
    this.path, {
    super.key,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      path,
      fit: fit,
      width: width,
      height: height,
      errorBuilder: (_, _, _) =>
          fallback ?? SizedBox(width: width, height: height),
    );
  }
}

/// Ilustrasi SVG bawaan GoBaha.
class KbSvg extends StatelessWidget {
  final String path;
  final double? width;
  final double? height;

  const KbSvg(this.path, {super.key, this.width, this.height});

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(path, width: width, height: height, fit: BoxFit.contain);
  }
}

/// Foto dari penyimpanan HP (hasil kamera), URL jaringan (`https://`),
/// atau objek privat Supabase Storage (`warga/...`, `pickup/...`, `tps/...`).
class KbFileImage extends StatefulWidget {
  final String? path;
  final double height;
  final BorderRadius borderRadius;

  const KbFileImage({
    super.key,
    required this.path,
    this.height = 180,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  @override
  State<KbFileImage> createState() => _KbFileImageState();
}

class _KbFileImageState extends State<KbFileImage> {
  Future<String?>? _signedFuture;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant KbFileImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _prepare();
    }
  }

  void _prepare() {
    final p = widget.path;
    if (PhotoService.isStoragePath(p)) {
      _signedFuture = PhotoService.resolveSignedUrl(p!);
    } else {
      _signedFuture = null;
    }
  }

  void _retry() {
    final p = widget.path;
    if (PhotoService.isStoragePath(p)) {
      PhotoService.clearSignedUrlCache();
      setState(() => _signedFuture = PhotoService.resolveSignedUrl(p!));
    } else {
      setState(() {});
    }
  }

  Widget _placeholder({bool retryable = false}) => Container(
        height: widget.height,
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.sageLight,
          borderRadius: widget.borderRadius,
        ),
        child: Center(
          child: retryable
              ? TextButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh_rounded, color: AppColors.primaryDark),
                  label: const Text('Muat ulang foto'),
                )
              : const Icon(
                  Icons.image_not_supported_rounded,
                  color: AppColors.mutedLight,
                  size: 40,
                ),
        ),
      );

  Widget _loading() => Container(
        height: widget.height,
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.sageLight,
          borderRadius: widget.borderRadius,
        ),
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );

  Widget _network(String url) => ClipRRect(
        borderRadius: widget.borderRadius,
        child: CachedNetworkImage(
          imageUrl: url,
          height: widget.height,
          width: double.infinity,
          fit: BoxFit.cover,
          placeholder: (_, _) => _loading(),
          errorWidget: (_, _, _) => _placeholder(retryable: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.path;
    if (p == null || p.isEmpty) return _placeholder();
    if (PhotoService.isRemoteUrl(p)) return _network(p);
    if (PhotoService.isStoragePath(p)) {
      return FutureBuilder<String?>(
        future: _signedFuture,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return _loading();
          final url = snap.data;
          if (url == null || url.isEmpty) return _placeholder(retryable: true);
          return _network(url);
        },
      );
    }
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Image.file(
        File(p),
        height: widget.height,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _placeholder(),
      ),
    );
  }
}

/// Avatar bulat bersih tanpa shadow blur (ala blu).
class KbAvatar extends StatelessWidget {
  final String name;
  final double size;
  final Color color;
  final String? assetPath;

  const KbAvatar({
    super.key,
    required this.name,
    this.size = 42,
    this.color = AppColors.primary,
    this.assetPath,
  });

  @override
  Widget build(BuildContext context) {
    final initials = Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        Fmt.initials(name),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: size * 0.36,
        ),
      ),
    );
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: assetPath == null ? initials : KbImage(assetPath!, fallback: initials),
      ),
    );
  }
}
