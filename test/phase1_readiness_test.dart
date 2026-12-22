import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kompos_baha/core/constants/app_assets.dart';
import 'package:kompos_baha/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Logo asset menggunakan nama lowercase gobaha.png secara tepat', () {
    expect(AppAssets.logo, 'assets/images/gobaha.png');
    final dir = Directory('assets/images');
    final exactNames = dir
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .toSet();
    expect(exactNames.contains('gobaha.png'), isTrue);
    expect(exactNames.contains('GoBAHA.png'), isFalse);
  });

  test('Seluruh aset yang dipakai di UI tersedia di disk', () {
    const usedAssets = [
      AppAssets.logo,
      AppAssets.ai,
      AppAssets.hero,
      AppAssets.menuPanduan,
      AppAssets.menuPengaduan,
      AppAssets.menuPengumuman,
      AppAssets.menuBantuan,
      AppAssets.catSetor,
      AppAssets.catHadiah,
      AppAssets.catRiwayat,
      AppAssets.bg1,
      AppAssets.bg2,
      AppAssets.bg3,
      AppAssets.bg4,
      AppAssets.bg5,
      AppAssets.badge,
      AppAssets.streak,
      AppAssets.level,
      AppAssets.task,
      AppAssets.compostBin,
      AppAssets.pickupTruck,
      AppAssets.giftBox,
      AppAssets.ledgerCoin,
      AppAssets.bannerBonusPoin,
      AppAssets.bannerPanduanKompos,
      AppAssets.bannerTukarHadiah,
      AppAssets.illPickupEmpty,
      AppAssets.illCoinPoints,
      AppAssets.rewardBeras,
      AppAssets.rewardKopi,
      AppAssets.rewardMinyak,
      AppAssets.rewardGula,
      AppAssets.rewardTelur,
      AppAssets.rewardSabunCuci,
      AppAssets.rewardSabunMandi,
      AppAssets.rewardBibit,
      AppAssets.rewardPupuk,
    ];

    for (final path in usedAssets) {
      expect(File(path).existsSync(), isTrue, reason: 'Aset hilang: $path');
    }
  });

  test('Font Plus Jakarta Sans tersedia offline dan AppTheme valid', () {
    const fonts = [
      'assets/fonts/PlusJakartaSans-Regular.ttf',
      'assets/fonts/PlusJakartaSans-Medium.ttf',
      'assets/fonts/PlusJakartaSans-SemiBold.ttf',
      'assets/fonts/PlusJakartaSans-Bold.ttf',
      'assets/fonts/PlusJakartaSans-ExtraBold.ttf',
      'assets/fonts/OFL.txt',
    ];
    for (final path in fonts) {
      final f = File(path);
      expect(f.existsSync(), isTrue, reason: 'Font hilang: $path');
      expect(f.lengthSync(), greaterThan(1000), reason: 'File font terlalu kecil: $path');
    }

    GoogleFonts.config.allowRuntimeFetching = false;
    final theme = AppTheme.lightTheme;
    expect(theme.useMaterial3, isTrue);
    expect(theme.textTheme.bodyMedium, isNotNull);
  });
}
