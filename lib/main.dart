import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'data/services/push_notification_service.dart';
import 'presentation/providers/app_provider.dart';
import 'presentation/screens/app_root.dart';

Future<void> _bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  // Kunci portrait hanya untuk layar ponsel (< 600dp) agar ramah layar lebar/tablet (Android 16).
  final views = WidgetsBinding.instance.platformDispatcher.views;
  final shortestSide = views.isNotEmpty
      ? views.first.physicalSize.shortestSide / views.first.devicePixelRatio
      : 0.0;
  if (shortestSide > 0 && shortestSide < 600) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  } else {
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  // Inisialisasi Supabase jika URL & publishable key disuntikkan via --dart-define.
  if (AppConfig.useSupabase) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }

  // Inisialisasi FCM secara aman (no-op bila google-services.json belum dipasang).
  await PushNotificationService.init();

  runApp(
    ChangeNotifierProvider<AppProvider>(
      create: (_) => AppProvider()..init(),
      child: const KomposBahaApp(),
    ),
  );
}

Future<void> main() async {
  final enableSentry = kReleaseMode && AppConfig.sentryDsn.isNotEmpty;
  if (enableSentry) {
    await SentryFlutter.init(
      (options) {
        options.dsn = AppConfig.sentryDsn;
        options.environment = AppConfig.appEnv;
        options.tracesSampleRate = 0.1;
      },
      appRunner: () async {
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          Sentry.captureException(details.exception, stackTrace: details.stack);
          prevOnError?.call(details);
        };
        PlatformDispatcher.instance.onError = (error, stack) {
          Sentry.captureException(error, stackTrace: stack);
          return true;
        };
        await _bootstrap();
      },
    );
  } else {
    await _bootstrap();
  }
}

class KomposBahaApp extends StatelessWidget {
  const KomposBahaApp({super.key});

  @override
  Widget build(BuildContext context) {
    final appScale = context.select<AppProvider, double>((p) => p.textScale);

    return MaterialApp(
      title: 'GoBaha',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      locale: const Locale('id', 'ID'),
      supportedLocales: const [Locale('id', 'ID'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Ukuran huruf: gabungan pengaturan HP & pengaturan di aplikasi,
      // dibatasi agar tata letak tetap rapi.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final system = mq.textScaler.scale(16) / 16;
        final scale = (system * appScale).clamp(1.0, 1.45);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(scale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const AppRoot(),
    );
  }
}
