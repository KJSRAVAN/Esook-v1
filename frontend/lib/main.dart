import 'dart:async';

import 'package:flutter/material.dart';

import 'core/config/app_config.dart';
import 'core/constants/app_constants.dart';
import 'core/constants/storage_keys.dart';
import 'core/network/api_client.dart';
import 'core/notifications/fcm_push_service.dart';
import 'core/notifications/notification_navigation_handler.dart';
import 'core/routing/app_router.dart';
import 'core/routing/app_routes.dart';
import 'core/storage/flutter_secure_storage_impl.dart';
import 'core/storage/secure_storage.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'features/auth/data/repositories/auth_repository_impl.dart';
import 'features/auth/domain/repositories/auth_repository.dart';
import 'features/auth/presentation/widgets/auth_scope.dart';
import 'features/banners/data/repositories/banner_repository_impl.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FcmPushService.initializeFirebase();
  FcmPushService.registerBackgroundHandler();

  // Initialize configuration from build environment
  final config = AppConfig.fromEnvironment();

  // Initialize core infrastructure
  final secureStorage = const FlutterSecureStorageImpl();
  final themeController = ThemeController(secureStorage: secureStorage);
  await themeController.load();

  final apiClient = DefaultApiClient(
    baseUrl: config.apiBaseUrl,
    tokenProvider: () => secureStorage.read(key: StorageKeys.authToken),
    secureStorage: secureStorage,
    timeout: config.connectTimeout,
  );

  final pushService = FcmPushService(
    apiClient: apiClient,
    secureStorage: secureStorage,
  );

  final authRepository = AuthRepositoryImpl(
    apiClient: apiClient,
    secureStorage: secureStorage,
    pushService: pushService,
  );

  runApp(
    EsouqApp(
      config: config,
      secureStorage: secureStorage,
      apiClient: apiClient,
      authRepository: authRepository,
      pushService: pushService,
      themeController: themeController,
    ),
  );
}

/// Root widget for eSOuQ application.
class EsouqApp extends StatefulWidget {
  final AppConfig config;
  final SecureStorage secureStorage;
  final ApiClient apiClient;
  final AuthRepository? authRepository;
  final FcmPushService? pushService;
  final ThemeController? themeController;

  const EsouqApp({
    super.key,
    required this.config,
    required this.secureStorage,
    required this.apiClient,
    this.authRepository,
    this.pushService,
    this.themeController,
  });

  @override
  State<EsouqApp> createState() => _EsouqAppState();
}

class _EsouqAppState extends State<EsouqApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<PushNotificationMessage>? _foregroundMessageSub;
  StreamSubscription<PushNotificationMessage>? _openedNotificationSub;
  NotificationNavigationHandler? _notificationNavigationHandler;
  AuthRepository? _ownedAuthRepository;
  ThemeController? _ownedThemeController;

  AuthRepository get _effectiveAuthRepository =>
      widget.authRepository ??
      (_ownedAuthRepository ??= AuthRepositoryImpl(
        apiClient: widget.apiClient,
        secureStorage: widget.secureStorage,
        pushService: widget.pushService,
      ));

  ThemeController get _effectiveThemeController =>
      widget.themeController ??
      (_ownedThemeController ??= ThemeController(
        secureStorage: widget.secureStorage,
      )..load());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _effectiveThemeController;
    _notificationNavigationHandler = NotificationNavigationHandler(
      navigatorKey: _navigatorKey,
      secureStorage: widget.secureStorage,
      apiClient: widget.apiClient,
      authRepository: _effectiveAuthRepository,
    );
    _foregroundMessageSub = widget.pushService?.foregroundMessages.listen((
      message,
    ) {
      final title = message.title?.trim() ?? '';
      final body = message.body?.trim() ?? '';
      final text = [title, body].where((part) => part.isNotEmpty).join(' — ');
      if (text.isEmpty) return;

      _scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(text),
          backgroundColor: AppColors.primaryDark,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    });
    _openedNotificationSub = widget.pushService?.openedNotifications.listen((
      message,
    ) {
      unawaited(_notificationNavigationHandler?.handleNotificationTap(message));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.pushService?.refreshPermissionAndSyncToken());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foregroundMessageSub?.cancel();
    _openedNotificationSub?.cancel();
    _ownedThemeController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveAuthRepository = _effectiveAuthRepository;
    final themeController = _effectiveThemeController;

    return ThemeScope(
      controller: themeController,
      child: AuthScope(
        repository: effectiveAuthRepository,
        pushService: widget.pushService,
        bannerRepository: BannerRepositoryImpl(apiClient: widget.apiClient),
        child: ListenableBuilder(
          listenable: themeController,
          builder: (context, _) => MaterialApp(
            title: AppConstants.appName,
            navigatorKey: _navigatorKey,
            navigatorObservers: [
              if (_notificationNavigationHandler != null)
                _notificationNavigationHandler!.navigatorObserver,
            ],
            scaffoldMessengerKey: _scaffoldMessengerKey,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeController.themeMode,
            initialRoute: AppRoutes.initial,
            onGenerateRoute: AppRouter.onGenerateRoute,
          ),
        ),
      ),
    );
  }
}
