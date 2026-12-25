import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../firebase_options.dart';
import '../constants/storage_keys.dart';
import '../network/api_client.dart';
import '../storage/secure_storage.dart';

/// Normalized notification permission outcome across Android, iOS, and Web.
enum NotificationPermissionState {
  granted,
  denied,
  permanentlyDenied,
  unavailable,
}

/// Platform-neutral push notification payload exposed to foreground/opened handlers.
class PushNotificationMessage {
  final String? messageId;
  final String? title;
  final String? body;
  final Map<String, dynamic> data;

  const PushNotificationMessage({
    this.messageId,
    this.title,
    this.body,
    this.data = const {},
  });

  factory PushNotificationMessage.fromRemoteMessage(RemoteMessage message) {
    return PushNotificationMessage(
      messageId: message.messageId,
      title: message.notification?.title ?? message.data['title']?.toString(),
      body: message.notification?.body ?? message.data['body']?.toString(),
      data: Map<String, dynamic>.from(message.data),
    );
  }
}

/// Top-level background/terminated FCM message entrypoint required by FlutterFire.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await FcmPushService.initializeFirebase();
    if (kDebugMode) {
      debugPrint(
        'FCM background message received: id=${message.messageId ?? "unknown"}',
      );
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('FCM background initialization skipped: $e');
    }
  }
}

/// Abstraction over Firebase Messaging SDK so permission, token lifecycle,
/// and foreground/background/terminated message handling can be tested deterministically.
abstract interface class FcmMessagingClient {
  Future<bool> ensureInitialized();
  Future<NotificationPermissionState> getPermissionStatus();
  Future<NotificationPermissionState> requestPermission();
  Future<bool> openNotificationSettings();
  Future<String?> getToken();
  Stream<String> get onTokenRefresh;
  Stream<PushNotificationMessage> get onMessage;
  Stream<PushNotificationMessage> get onMessageOpenedApp;
  Future<PushNotificationMessage?> getInitialMessage();
}

/// Default production [FcmMessagingClient] backed by `firebase_core`,
/// `firebase_messaging`, and native Android 13+ `POST_NOTIFICATIONS` permission checks.
class FirebaseFcmMessagingClient implements FcmMessagingClient {
  static const MethodChannel _permissionsChannel = MethodChannel(
    'com.esouq.esouq/permissions',
  );
  static const String _webVapidKey = String.fromEnvironment(
    'FIREBASE_WEB_VAPID_KEY',
  );

  bool get _isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  NotificationPermissionState _parseNativePermissionState(String? raw) {
    switch (raw) {
      case 'granted':
        return NotificationPermissionState.granted;
      case 'permanentlyDenied':
        return NotificationPermissionState.permanentlyDenied;
      case 'denied':
        return NotificationPermissionState.denied;
      default:
        return NotificationPermissionState.unavailable;
    }
  }

  @override
  Future<bool> ensureInitialized() async {
    try {
      final initialized = await FcmPushService.initializeFirebase();
      if (!initialized || Firebase.apps.isEmpty) {
        return false;
      }
      final supported = await FirebaseMessaging.instance.isSupported();
      if (!supported && kDebugMode) {
        debugPrint('FCM skipped: messaging is not supported on this platform');
      }
      return supported;
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          'FCM skipped: Firebase is not configured for this build ($e)',
        );
      }
      return false;
    }
  }

  NotificationPermissionState _mapAuthorizationStatus(
    AuthorizationStatus status,
  ) {
    switch (status) {
      case AuthorizationStatus.authorized:
      case AuthorizationStatus.provisional:
        return NotificationPermissionState.granted;
      case AuthorizationStatus.denied:
      case AuthorizationStatus.notDetermined:
        return NotificationPermissionState.denied;
      case AuthorizationStatus.deniedPermanently:
        return NotificationPermissionState.permanentlyDenied;
    }
  }

  @override
  Future<NotificationPermissionState> getPermissionStatus() async {
    if (_isAndroidNative) {
      try {
        final raw = await _permissionsChannel.invokeMethod<String>(
          'getNotificationPermissionStatus',
        );
        return _parseNativePermissionState(raw);
      } on MissingPluginException {
        // Fall back to FirebaseMessaging below when running outside Android host.
      } catch (e) {
        if (kDebugMode) {
          debugPrint('Android notification permission check failed: $e');
        }
      }
    }

    if (Firebase.apps.isEmpty) {
      return NotificationPermissionState.unavailable;
    }

    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      return _mapAuthorizationStatus(settings.authorizationStatus);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FCM getNotificationSettings failed: $e');
      }
      return NotificationPermissionState.unavailable;
    }
  }

  @override
  Future<NotificationPermissionState> requestPermission() async {
    if (_isAndroidNative) {
      try {
        final raw = await _permissionsChannel.invokeMethod<String>(
          'requestNotificationPermission',
        );
        return _parseNativePermissionState(raw);
      } on MissingPluginException {
        // Fall back to FirebaseMessaging below when running outside Android host.
      } catch (e) {
        if (kDebugMode) {
          debugPrint('Android notification permission request failed: $e');
        }
      }
    }

    if (Firebase.apps.isEmpty) {
      return NotificationPermissionState.unavailable;
    }

    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      final mapped = _mapAuthorizationStatus(settings.authorizationStatus);
      if (mapped != NotificationPermissionState.granted && kDebugMode) {
        debugPrint(
          'FCM permission not granted: ${settings.authorizationStatus.name}',
        );
      }
      return mapped;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FCM permission request failed: $e');
      }
      return NotificationPermissionState.unavailable;
    }
  }

  @override
  Future<String?> getToken() async {
    try {
      final effectiveVapidKey = _webVapidKey.isNotEmpty
          ? _webVapidKey
          : DefaultFirebaseOptions.webVapidKey;
      if (kIsWeb && effectiveVapidKey.isNotEmpty) {
        // FCM registration token is required by backend firebase-admin sendToToken().
        // ignore: deprecated_member_use
        return await FirebaseMessaging.instance.getToken(
          vapidKey: effectiveVapidKey,
        );
      }
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FCM getToken failed: $e');
      }
      return null;
    }
  }

  @override
  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => FirebaseMessaging.instance.onTokenRefresh;

  @override
  Stream<PushNotificationMessage> get onMessage => FirebaseMessaging.onMessage
      .map(PushNotificationMessage.fromRemoteMessage);

  @override
  Stream<PushNotificationMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp.map(
        PushNotificationMessage.fromRemoteMessage,
      );

  @override
  Future<bool> openNotificationSettings() async {
    if (_isAndroidNative) {
      try {
        final opened = await _permissionsChannel.invokeMethod<bool>(
          'openNotificationSettings',
        );
        return opened ?? false;
      } catch (e) {
        if (kDebugMode) {
          debugPrint('Android openNotificationSettings failed: $e');
        }
      }
    }
    return false;
  }

  @override
  Future<PushNotificationMessage?> getInitialMessage() async {
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial == null) return null;
      return PushNotificationMessage.fromRemoteMessage(initial);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FCM getInitialMessage failed: $e');
      }
      return null;
    }
  }
}

/// Coordinates FCM permission, foreground/background/terminated handling,
/// and device token registration with `POST /users/me/fcm-token`.
class FcmPushService {
  final ApiClient _apiClient;
  final SecureStorage _secureStorage;
  final FcmMessagingClient _messagingClient;

  final StreamController<PushNotificationMessage> _foregroundController =
      StreamController<PushNotificationMessage>.broadcast();
  final StreamController<PushNotificationMessage> _openedController =
      StreamController<PushNotificationMessage>.broadcast();

  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<PushNotificationMessage>? _foregroundSubscription;
  StreamSubscription<PushNotificationMessage>? _openedSubscription;

  Future<NotificationPermissionState>? _syncInFlight;
  String? _lastRegisteredToken;
  bool _initialMessageChecked = false;
  NotificationPermissionState _lastPermissionState =
      NotificationPermissionState.denied;
  final ValueNotifier<NotificationPermissionState> permissionStateNotifier =
      ValueNotifier<NotificationPermissionState>(
        NotificationPermissionState.denied,
      );

  void _setPermissionState(NotificationPermissionState state) {
    _lastPermissionState = state;
    if (permissionStateNotifier.value != state) {
      permissionStateNotifier.value = state;
    }
  }

  FcmPushService({
    required ApiClient apiClient,
    required SecureStorage secureStorage,
    FcmMessagingClient? messagingClient,
  }) : _apiClient = apiClient,
       _secureStorage = secureStorage,
       _messagingClient = messagingClient ?? FirebaseFcmMessagingClient();

  /// Optional build-time [FirebaseOptions] from `--dart-define` keys so Firebase
  /// never fails with null options when `firebase_options.dart` is not yet generated.
  static FirebaseOptions? resolveFirebaseOptionsFromEnvironment() {
    const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
    const appId = String.fromEnvironment('FIREBASE_APP_ID');
    const messagingSenderId = String.fromEnvironment(
      'FIREBASE_MESSAGING_SENDER_ID',
    );
    const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

    if (apiKey.isEmpty ||
        appId.isEmpty ||
        messagingSenderId.isEmpty ||
        projectId.isEmpty) {
      return null;
    }

    const authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
    const storageBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');
    const measurementId = String.fromEnvironment('FIREBASE_MEASUREMENT_ID');

    return FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: messagingSenderId,
      projectId: projectId,
      authDomain: authDomain.isNotEmpty ? authDomain : null,
      storageBucket: storageBucket.isNotEmpty ? storageBucket : null,
      measurementId: measurementId.isNotEmpty ? measurementId : null,
    );
  }

  /// Initializes Firebase safely once at app startup or on-demand.
  ///
  /// Returns `false` with an explicit debug warning if required platform config
  /// (`google-services.json`, `firebase_options.dart`, or `--dart-define` options)
  /// is absent.
  static Future<bool> initializeFirebase() async {
    if (Firebase.apps.isNotEmpty) {
      return true;
    }

    final options =
        resolveFirebaseOptionsFromEnvironment() ??
        _resolveDefaultFirebaseOptions();

    if (options != null) {
      try {
        await Firebase.initializeApp(options: options);
        return Firebase.apps.isNotEmpty;
      } catch (e) {
        if (kDebugMode) {
          debugPrint('Firebase initialization failed: $e');
        }
        return false;
      }
    }

    if (kIsWeb) {
      if (kDebugMode) {
        debugPrint(
          'Firebase Web initialization skipped: FirebaseOptions are missing.',
        );
      }
      return false;
    }

    try {
      await Firebase.initializeApp();
      return Firebase.apps.isNotEmpty;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Firebase native initialization skipped: $e');
      }
      return false;
    }
  }

  static FirebaseOptions? _resolveDefaultFirebaseOptions() {
    try {
      return DefaultFirebaseOptions.currentPlatform;
    } on UnsupportedError catch (e) {
      if (kDebugMode) {
        debugPrint('DefaultFirebaseOptions unsupported: $e');
      }
      return null;
    }
  }

  /// Registers the FlutterFire top-level background handler safely.
  static void registerBackgroundHandler() {
    if (Firebase.apps.isEmpty) {
      if (kDebugMode) {
        debugPrint(
          'FCM background handler skipped: Firebase is not initialized.',
        );
      }
      return;
    }
    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FCM background handler registration skipped: $e');
      }
    }
  }

  Stream<PushNotificationMessage> get foregroundMessages =>
      _foregroundController.stream;

  Stream<PushNotificationMessage> get openedNotifications =>
      _openedController.stream;

  NotificationPermissionState get lastPermissionState => _lastPermissionState;

  /// Synchronizes notification permission and FCM token after authentication.
  ///
  /// When [userInitiated] is false (automatic post-login/session sync), prompts
  /// at most once so denied/permanently-denied users are not nagged repeatedly.
  Future<NotificationPermissionState> syncAfterAuthentication({
    bool userInitiated = false,
  }) {
    if (_syncInFlight != null) {
      return _syncInFlight!;
    }
    final future = _performSync(userInitiated: userInitiated);
    _syncInFlight = future;
    return future.whenComplete(() {
      if (identical(_syncInFlight, future)) {
        _syncInFlight = null;
      }
    });
  }

  /// Explicit user action to enable notifications after a prior denial.
  Future<NotificationPermissionState> enableNotifications() =>
      syncAfterAuthentication(userInitiated: true);

  /// Reads the live OS/browser permission state without triggering a prompt.
  Future<NotificationPermissionState> refreshPermissionStatus() async {
    try {
      var status = await _messagingClient.getPermissionStatus();
      if (status == NotificationPermissionState.denied &&
          await _wasPermissionPrompted()) {
        // Native Android already accounts for rationale/re-prompt eligibility;
        // on non-Android/fake clients a previously prompted denied state cannot reprompt.
        final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
        if (!isAndroid || _messagingClient is! FirebaseFcmMessagingClient) {
          status = NotificationPermissionState.permanentlyDenied;
        }
      }
      _setPermissionState(status);
      return status;
    } catch (e) {
      _debugLog('FCM refreshPermissionStatus failed cleanly: $e');
      _setPermissionState(NotificationPermissionState.unavailable);
      return NotificationPermissionState.unavailable;
    }
  }

  /// Refreshes OS permission state (without prompting) and synchronizes FCM
  /// token if permission was enabled (e.g. upon returning from Device Settings).
  Future<NotificationPermissionState> refreshPermissionAndSyncToken() async {
    final status = await refreshPermissionStatus();
    if (status != NotificationPermissionState.granted) {
      return status;
    }
    if (!await _hasValidAccessToken()) {
      return status;
    }
    return _syncFirebaseAndToken();
  }

  /// Opens platform notification settings so users can unblock permanently denied alerts.
  Future<bool> openNotificationSettings() =>
      _messagingClient.openNotificationSettings();

  Future<NotificationPermissionState> _performSync({
    required bool userInitiated,
  }) async {
    try {
      if (!await _hasValidAccessToken()) {
        return NotificationPermissionState.denied;
      }

      final currentStatus = await _messagingClient.getPermissionStatus();
      var effectiveStatus = currentStatus;

      if (currentStatus != NotificationPermissionState.granted) {
        final alreadyPrompted = await _wasPermissionPrompted();
        if (alreadyPrompted && !userInitiated) {
          final mapped =
              currentStatus == NotificationPermissionState.denied
              ? NotificationPermissionState.permanentlyDenied
              : currentStatus;
          _setPermissionState(mapped);
          _debugLog(
            'FCM permission previously prompted (${_lastPermissionState.name}); skipping repeat prompt',
          );
          return _lastPermissionState;
        }

        if (currentStatus != NotificationPermissionState.unavailable) {
          effectiveStatus = await _messagingClient.requestPermission();
          await _markPermissionPrompted();

          if (effectiveStatus == NotificationPermissionState.denied &&
              alreadyPrompted) {
            effectiveStatus = NotificationPermissionState.permanentlyDenied;
          }
        }
      }

      _setPermissionState(effectiveStatus);
      if (effectiveStatus != NotificationPermissionState.granted) {
        return effectiveStatus;
      }

      return await _syncFirebaseAndToken();
    } catch (e) {
      _debugLog('FCM syncAfterAuthentication failed cleanly: $e');
      _setPermissionState(NotificationPermissionState.unavailable);
      return NotificationPermissionState.unavailable;
    }
  }

  Future<NotificationPermissionState> _syncFirebaseAndToken() async {
    try {
      final initialized = await _messagingClient.ensureInitialized();
      if (!initialized) {
        _setPermissionState(NotificationPermissionState.unavailable);
        return NotificationPermissionState.unavailable;
      }

      _attachListenersOnce();

      if (!_initialMessageChecked) {
        _initialMessageChecked = true;
        final initialMsg = await _messagingClient.getInitialMessage();
        if (initialMsg != null && !_openedController.isClosed) {
          _openedController.add(initialMsg);
        }
      }

      final currentToken = await _messagingClient.getToken();
      await _registerTokenIfAuthenticated(currentToken, source: 'login');
      _setPermissionState(NotificationPermissionState.granted);
      return NotificationPermissionState.granted;
    } catch (e) {
      _debugLog('FCM token sync failed cleanly: $e');
      _setPermissionState(NotificationPermissionState.unavailable);
      return NotificationPermissionState.unavailable;
    }
  }

  void _attachListenersOnce() {
    _tokenRefreshSubscription ??= _messagingClient.onTokenRefresh.listen(
      (refreshedToken) {
        unawaited(
          _registerTokenIfAuthenticated(refreshedToken, source: 'refresh'),
        );
      },
      onError: (Object error) {
        _debugLog('FCM onTokenRefresh error: $error');
      },
    );

    _foregroundSubscription ??= _messagingClient.onMessage.listen(
      (message) {
        if (!_foregroundController.isClosed) {
          _foregroundController.add(message);
        }
      },
      onError: (Object error) {
        _debugLog('FCM onMessage error: $error');
      },
    );

    _openedSubscription ??= _messagingClient.onMessageOpenedApp.listen(
      (message) {
        if (!_openedController.isClosed) {
          _openedController.add(message);
        }
      },
      onError: (Object error) {
        _debugLog('FCM onMessageOpenedApp error: $error');
      },
    );
  }

  Future<void> _registerTokenIfAuthenticated(
    String? fcmToken, {
    required String source,
  }) async {
    final trimmedToken = fcmToken?.trim();
    if (trimmedToken == null || trimmedToken.isEmpty) {
      return;
    }

    if (source == 'login' && _lastRegisteredToken == trimmedToken) {
      return;
    }

    try {
      if (!await _hasValidAccessToken()) {
        return;
      }

      await _apiClient.post<dynamic>(
        '/users/me/fcm-token',
        body: {'token': trimmedToken},
      );
      _lastRegisteredToken = trimmedToken;
      try {
        await _secureStorage.write(
          key: StorageKeys.fcmToken,
          value: trimmedToken,
        );
      } catch (_) {}
      _debugLog(
        'FCM token registered ($source, length=${trimmedToken.length})',
      );
    } catch (e) {
      _debugLog('FCM token registration ($source) failed without blocking: $e');
    }
  }

  /// Best-effort lookup of the current device's FCM token for inclusion in
  /// `POST /auth/logout` without throwing if unavailable.
  Future<String?> getCurrentTokenForLogout() async {
    var candidateToken = _lastRegisteredToken?.trim();
    if (candidateToken == null || candidateToken.isEmpty) {
      try {
        candidateToken = (await _secureStorage.read(
          key: StorageKeys.fcmToken,
        ))?.trim();
      } catch (_) {}
    }
    if (candidateToken == null || candidateToken.isEmpty) {
      try {
        candidateToken = (await _messagingClient.getToken())?.trim();
      } catch (_) {}
    }
    return (candidateToken != null && candidateToken.isNotEmpty)
        ? candidateToken
        : null;
  }

  /// Attempts to unregister the current device's FCM token while the
  /// authenticated access token is still present (prior to credential cleanup).
  ///
  /// Failures are logged cleanly and never throw so logout always completes.
  Future<void> unregisterTokenBeforeLogout() async {
    try {
      if (!await _hasValidAccessToken()) {
        return;
      }

      final candidateToken = await getCurrentTokenForLogout();
      if (candidateToken == null || candidateToken.isEmpty) {
        return;
      }

      await _apiClient.delete<dynamic>(
        '/users/me/fcm-token',
        body: {'token': candidateToken},
      );
      _debugLog(
        'FCM token unregistered on logout (length=${candidateToken.length})',
      );
    } catch (e) {
      _debugLog('FCM token unregister on logout skipped without blocking: $e');
    }
  }

  Future<bool> _wasPermissionPrompted() async {
    try {
      final raw = await _secureStorage.read(
        key: StorageKeys.notificationPermissionPrompted,
      );
      return raw == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> _markPermissionPrompted() async {
    try {
      await _secureStorage.write(
        key: StorageKeys.notificationPermissionPrompted,
        value: 'true',
      );
    } catch (_) {}
  }

  Future<bool> _hasValidAccessToken() async {
    try {
      final token = await _secureStorage.read(key: StorageKeys.authToken);
      return token != null &&
          token.trim().isNotEmpty &&
          token.trim() != 'null';
    } catch (_) {
      return false;
    }
  }

  /// Clears active subscriptions and per-session token state upon logout.
  Future<void> clearSession() async {
    final tokenSub = _tokenRefreshSubscription;
    final fgSub = _foregroundSubscription;
    final openedSub = _openedSubscription;
    _tokenRefreshSubscription = null;
    _foregroundSubscription = null;
    _openedSubscription = null;
    _lastRegisteredToken = null;
    _initialMessageChecked = false;
    try {
      await _secureStorage.delete(key: StorageKeys.fcmToken);
    } catch (_) {}
    await tokenSub?.cancel();
    await fgSub?.cancel();
    await openedSub?.cancel();
  }

  Future<void> dispose() async {
    await clearSession();
    permissionStateNotifier.dispose();
    await _foregroundController.close();
    await _openedController.close();
  }

  void _debugLog(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }
}
