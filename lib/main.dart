import 'package:material_ui/material_ui.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/environment/app_environment.dart';
import 'package:kharch_mate/helper/coach_mark_helper.dart';
import 'package:kharch_mate/router/app_router.dart';
import 'package:kharch_mate/services/ad_service.dart';
import 'package:kharch_mate/services/app_update_service.dart';
import 'package:kharch_mate/services/theme_service.dart';
import 'package:kharch_mate/theme/themes.dart';

/// Application bootstrap entry point with customizable environment.
Future<void> main({
  AppEnvironment environment = AppEnvironment.production,
}) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize environment configuration
  final config = AppConfig(environment: environment);
  AppConfig.initialize(config);

  // Initialize dependencies with active AppConfig
  await setupServiceLocator(config: config);

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    // Cap decoded image cache to 50 MB (down from 100 MB default) to stay well
    // within Google Play's P90 bitmap/RSS memory thresholds.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 50 << 20;
    PaintingBinding.instance.imageCache.maximumSize = 200;
    WidgetsBinding.instance.addObserver(this);
    _lifecycleListener = AppLifecycleListener(
      onResume: _handleAppResume,
      onHide: _handleAppHidden,
      onPause: _handleAppPaused,
    );
  }

  void _handleAppHidden() {
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  void _handleAppPaused() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  void _handleAppResume() {
    if (serviceLocator.isRegistered<AppUpdateService>()) {
      serviceLocator<AppUpdateService>().resumeUpdateIfInProgress();
    }

    if (!serviceLocator.isRegistered<AdService>()) return;

    final adService = serviceLocator<AdService>();
    adService.showAppOpenAdOnResume(
      canShowCheck: () {
        final isSafeRoute = AppRouteObserver.isCurrentRouteSafeForAds;
        final isCoachMarkShowing = CoachMarkHelper.isShowing;
        final isUpdateActive =
            serviceLocator.isRegistered<AppUpdateService>() &&
                serviceLocator<AppUpdateService>().isUpdateInProgress;
        return isSafeRoute && !isCoachMarkShowing && !isUpdateActive;
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeService = serviceLocator<ThemeService>();

    return ListenableBuilder(
      listenable: themeService,
      builder: (context, _) {
        return MaterialApp.router(
          title: AppConfig.current.appTitle,
          theme: AppThemes.lightTheme,
          darkTheme: AppThemes.darkTheme,
          themeMode: themeService.themeMode,
          routerConfig: AppRouter.router,
          debugShowCheckedModeBanner: AppConfig.current.isDevelopment,
          supportedLocales: const [Locale('en', '')],
        );
      },
    );
  }
}
