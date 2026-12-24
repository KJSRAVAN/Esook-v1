import 'dart:async';
import 'dart:convert';

import 'package:esouq/core/constants/storage_keys.dart';
import 'package:esouq/core/error/exceptions.dart';
import 'package:esouq/core/network/api_client.dart';
import 'package:esouq/core/network/http_method.dart';
import 'package:esouq/core/network/http_transport.dart';
import 'package:esouq/core/notifications/fcm_push_service.dart';
import 'package:esouq/core/storage/secure_storage.dart';
import 'package:esouq/firebase_options.dart';
import 'package:esouq/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryStorage implements SecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<void> write({required String key, required String value}) async =>
      _store[key] = value;

  @override
  Future<String?> read({required String key}) async => _store[key];

  @override
  Future<void> delete({required String key}) async => _store.remove(key);

  @override
  Future<void> deleteAll() async => _store.clear();

  @override
  Future<bool> containsKey({required String key}) async =>
      _store.containsKey(key);
}

class _RecordedRequest {
  final Uri uri;
  final HttpMethod method;
  final Map<String, String> headers;
  final String? body;

  const _RecordedRequest({
    required this.uri,
    required this.method,
    required this.headers,
    required this.body,
  });
}

class _MockTransport implements HttpTransport {
  final List<_RecordedRequest> requests = [];
  int statusCode = 200;
  String responseBody = '{}';
  AppException? exceptionToThrow;

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    requests.add(
      _RecordedRequest(
        uri: uri,
        method: method,
        headers: Map<String, String>.from(headers),
        body: body,
      ),
    );
    if (exceptionToThrow != null) {
      throw exceptionToThrow!;
    }
    return HttpResponseData(
      statusCode: statusCode,
      body: responseBody,
      headers: const {},
    );
  }
}

class _FakeFcmMessagingClient implements FcmMessagingClient {
  bool initializedResult = true;
  NotificationPermissionState currentPermissionStatus =
      NotificationPermissionState.denied;
  NotificationPermissionState requestedPermissionResult =
      NotificationPermissionState.granted;
  int requestPermissionCallCount = 0;
  int openSettingsCallCount = 0;
  bool openSettingsResult = true;
  String? tokenToReturn = 'fcm_device_token_123';
  PushNotificationMessage? initialMessageToReturn;

  final StreamController<String> refreshController =
      StreamController<String>.broadcast();
  final StreamController<PushNotificationMessage> foregroundController =
      StreamController<PushNotificationMessage>.broadcast();
  final StreamController<PushNotificationMessage> openedAppController =
      StreamController<PushNotificationMessage>.broadcast();

  int tokenRefreshListenCount = 0;
  int foregroundListenCount = 0;
  int openedAppListenCount = 0;

  @override
  Future<bool> ensureInitialized() async => initializedResult;

  @override
  Future<NotificationPermissionState> getPermissionStatus() async =>
      currentPermissionStatus;

  @override
  Future<NotificationPermissionState> requestPermission() async {
    requestPermissionCallCount++;
    currentPermissionStatus = requestedPermissionResult;
    return requestedPermissionResult;
  }

  @override
  Future<bool> openNotificationSettings() async {
    openSettingsCallCount++;
    return openSettingsResult;
  }

  @override
  Future<String?> getToken() async => tokenToReturn;

  @override
  Stream<String> get onTokenRefresh {
    tokenRefreshListenCount++;
    return refreshController.stream;
  }

  @override
  Stream<PushNotificationMessage> get onMessage {
    foregroundListenCount++;
    return foregroundController.stream;
  }

  @override
  Stream<PushNotificationMessage> get onMessageOpenedApp {
    openedAppListenCount++;
    return openedAppController.stream;
  }

  @override
  Future<PushNotificationMessage?> getInitialMessage() async =>
      initialMessageToReturn;

  Future<void> dispose() async {
    await refreshController.close();
    await foregroundController.close();
    await openedAppController.close();
  }
}

void main() {
  group('FcmPushService', () {
    late _InMemoryStorage storage;
    late _MockTransport transport;
    late DefaultApiClient apiClient;
    late _FakeFcmMessagingClient messagingClient;
    late FcmPushService pushService;

    setUp(() {
      storage = _InMemoryStorage();
      transport = _MockTransport();
      apiClient = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com/',
        transport: transport,
        tokenProvider: () => storage.read(key: StorageKeys.authToken),
        secureStorage: storage,
      );
      messagingClient = _FakeFcmMessagingClient();
      pushService = FcmPushService(
        apiClient: apiClient,
        secureStorage: storage,
        messagingClient: messagingClient,
      );
    });

    tearDown(() async {
      await pushService.dispose();
      await messagingClient.dispose();
    });

    test(
      'does not register token before authentication (no access token)',
      () async {
        final state = await pushService.syncAfterAuthentication();
        expect(state, equals(NotificationPermissionState.denied));
        expect(messagingClient.requestPermissionCallCount, equals(0));
        expect(transport.requests, isEmpty);
      },
    );

    test(
      'requests permission when undecided, skips repeat prompt once granted, and registers FCM token',
      () async {
        await storage.write(
          key: StorageKeys.authToken,
          value: 'jwt_access_abc',
        );

        final status1 = await pushService.syncAfterAuthentication();
        expect(status1, equals(NotificationPermissionState.granted));
        expect(messagingClient.requestPermissionCallCount, equals(1));
        expect(transport.requests, hasLength(1));

        final req = transport.requests.single;
        expect(req.method, equals(HttpMethod.post));
        expect(
          req.uri.toString(),
          equals('https://api.esouqstore.com/users/me/fcm-token'),
        );
        expect(req.headers['Authorization'], equals('Bearer jwt_access_abc'));
        expect(req.headers['Content-Type'], equals('application/json'));
        expect(
          jsonDecode(req.body!),
          equals({'token': 'fcm_device_token_123'}),
        );

        // Subsequent sync sees permission already granted -> does NOT prompt again
        final status2 = await pushService.syncAfterAuthentication();
        expect(status2, equals(NotificationPermissionState.granted));
        expect(messagingClient.requestPermissionCallCount, equals(1));
      },
    );

    test(
      'handles denied and permanentlyDenied permission without repeatedly prompting or registering',
      () async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_123');
        messagingClient.currentPermissionStatus =
            NotificationPermissionState.denied;
        messagingClient.requestedPermissionResult =
            NotificationPermissionState.denied;

        // First prompt -> user denies
        final firstStatus = await pushService.syncAfterAuthentication();
        expect(firstStatus, equals(NotificationPermissionState.denied));
        expect(messagingClient.requestPermissionCallCount, equals(1));
        expect(transport.requests, isEmpty);

        // Next automatic sync -> skips prompting, maps to permanentlyDenied
        final secondStatus = await pushService.syncAfterAuthentication();
        expect(
          secondStatus,
          equals(NotificationPermissionState.permanentlyDenied),
        );
        expect(messagingClient.requestPermissionCallCount, equals(1));
        expect(transport.requests, isEmpty);

        // Explicit user-initiated opt-in re-checks permission and registers if granted
        messagingClient.requestedPermissionResult =
            NotificationPermissionState.granted;
        final optInStatus = await pushService.enableNotifications();
        expect(optInStatus, equals(NotificationPermissionState.granted));
        expect(messagingClient.requestPermissionCallCount, equals(2));
        expect(transport.requests, hasLength(1));
      },
    );

    test('onTokenRefresh triggers re-registration with current token', () async {
      await storage.write(
        key: StorageKeys.authToken,
        value: 'jwt_access_initial',
      );

      await pushService.syncAfterAuthentication();
      expect(transport.requests, hasLength(1));

      await storage.write(
        key: StorageKeys.authToken,
        value: 'jwt_access_refreshed',
      );
      messagingClient.refreshController.add('fcm_rotated_token_456');
      await Future<void>.delayed(Duration.zero);

      expect(transport.requests, hasLength(2));
      final refreshReq = transport.requests.last;
      expect(
        refreshReq.uri.toString(),
        equals('https://api.esouqstore.com/users/me/fcm-token'),
      );
      expect(
        refreshReq.headers['Authorization'],
        equals('Bearer jwt_access_refreshed'),
      );
      expect(
        jsonDecode(refreshReq.body!),
        equals({'token': 'fcm_rotated_token_456'}),
      );
    });

    test(
      'does not attach duplicate listeners across repeated sync calls',
      () async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_123');

        await pushService.syncAfterAuthentication();
        await pushService.syncAfterAuthentication();
        await pushService.syncAfterAuthentication();

        expect(messagingClient.tokenRefreshListenCount, equals(1));
        expect(messagingClient.foregroundListenCount, equals(1));
        expect(messagingClient.openedAppListenCount, equals(1));
        expect(transport.requests, hasLength(1));
      },
    );

    test(
      'delivers foreground, background-opened, and terminated-initial notifications to streams',
      () async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_123');
        messagingClient.initialMessageToReturn = const PushNotificationMessage(
          messageId: 'msg_init',
          title: 'Order Delivered',
          body: 'Order #123 has arrived',
          data: {'orderId': 'ord_123'},
        );

        final foregroundEvents = <PushNotificationMessage>[];
        final openedEvents = <PushNotificationMessage>[];
        final fgSub = pushService.foregroundMessages.listen(
          foregroundEvents.add,
        );
        final openedSub = pushService.openedNotifications.listen(
          openedEvents.add,
        );

        await pushService.syncAfterAuthentication();

        // Terminated initial message captured
        expect(openedEvents, hasLength(1));
        expect(openedEvents.single.messageId, equals('msg_init'));

        // Foreground notification arrives
        messagingClient.foregroundController.add(
          const PushNotificationMessage(
            messageId: 'msg_fg',
            title: 'Order Accepted',
            body: 'Store is preparing your order',
          ),
        );

        // Background notification tapped
        messagingClient.openedAppController.add(
          const PushNotificationMessage(
            messageId: 'msg_bg',
            title: 'Out for Delivery',
            body: 'Driver is on the way',
          ),
        );

        await Future<void>.delayed(Duration.zero);

        expect(foregroundEvents, hasLength(1));
        expect(foregroundEvents.single.title, equals('Order Accepted'));
        expect(openedEvents, hasLength(2));
        expect(openedEvents.last.messageId, equals('msg_bg'));

        await fgSub.cancel();
        await openedSub.cancel();
      },
    );

    test('failed FCM registration does not block login', () async {
      var callIndex = 0;
      final sequentialTransport = _SequentialMockTransport((req) {
        callIndex++;
        if (callIndex == 1) {
          return HttpResponseData(
            statusCode: 200,
            body: jsonEncode({
              'accessToken': 'jwt_login_ok',
              'refreshToken': 'refresh_ok',
              'isNew': false,
              'user': {
                'id': 'user_1',
                'phone': '+966500000001',
                'name': 'Customer',
                'role': 'CUSTOMER',
              },
            }),
            headers: const {},
          );
        }
        throw const NetworkException(message: 'FCM endpoint unreachable');
      });

      final failingPushClient = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com/',
        transport: sequentialTransport,
        tokenProvider: () => storage.read(key: StorageKeys.authToken),
        secureStorage: storage,
      );
      final localPushService = FcmPushService(
        apiClient: failingPushClient,
        secureStorage: storage,
        messagingClient: messagingClient,
      );
      final localAuthRepo = AuthRepositoryImpl(
        apiClient: failingPushClient,
        secureStorage: storage,
        pushService: localPushService,
      );

      final result = await localAuthRepo.verifyOtp(
        phone: '+966500000001',
        code: '123456',
      );
      await Future<void>.delayed(Duration.zero);

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.token, equals('jwt_login_ok'));
      expect(sequentialTransport.requests, hasLength(2));
      expect(
        sequentialTransport.requests[1].uri.toString(),
        equals('https://api.esouqstore.com/users/me/fcm-token'),
      );

      await localPushService.dispose();
    });

    test(
      'requests Android notification permission even when Firebase config is missing, without false token registration',
      () async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_android_1');
        messagingClient.initializedResult = false;
        messagingClient.currentPermissionStatus =
            NotificationPermissionState.denied;
        messagingClient.requestedPermissionResult =
            NotificationPermissionState.granted;

        final status = await pushService.syncAfterAuthentication();

        expect(messagingClient.requestPermissionCallCount, equals(1));
        expect(status, equals(NotificationPermissionState.unavailable));
        expect(transport.requests, isEmpty);
      },
    );

    test(
      'native Android permission bridge handles granted, denied, and permanentlyDenied states',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        const channel = MethodChannel('com.esouq.esouq/permissions');
        var nextStatus = 'denied';
        var nextRequestResult = 'granted';
        final invokedMethods = <String>[];

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              invokedMethods.add(call.method);
              if (call.method == 'getNotificationPermissionStatus') {
                return nextStatus;
              }
              if (call.method == 'requestNotificationPermission') {
                return nextRequestResult;
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final client = FirebaseFcmMessagingClient();
        expect(
          await client.getPermissionStatus(),
          equals(NotificationPermissionState.denied),
        );

        nextRequestResult = 'granted';
        expect(
          await client.requestPermission(),
          equals(NotificationPermissionState.granted),
        );

        nextRequestResult = 'denied';
        expect(
          await client.requestPermission(),
          equals(NotificationPermissionState.denied),
        );

        nextRequestResult = 'permanentlyDenied';
        expect(
          await client.requestPermission(),
          equals(NotificationPermissionState.permanentlyDenied),
        );

        expect(
          invokedMethods,
          equals([
            'getNotificationPermissionStatus',
            'requestNotificationPermission',
            'requestNotificationPermission',
            'requestNotificationPermission',
          ]),
        );
      },
    );

    test(
      'DefaultFirebaseOptions provides supplied Android and Web config plus VAPID key',
      () {
        expect(DefaultFirebaseOptions.android.projectId, equals('esook-255b0'));
        expect(
          DefaultFirebaseOptions.android.appId,
          equals('1:547309992065:android:2e385d3cc835ea4b3bf580'),
        );
        expect(DefaultFirebaseOptions.web.projectId, equals('esook-255b0'));
        expect(
          DefaultFirebaseOptions.web.appId,
          equals('1:547309992065:web:5fdbb1cf822dc0a33bf580'),
        );
        expect(DefaultFirebaseOptions.webVapidKey, isNotEmpty);
      },
    );

    test(
      'resolveFirebaseOptionsFromEnvironment returns null without defines and initializeFirebase handles headless VM cleanly',
      () async {
        expect(
          FcmPushService.resolveFirebaseOptionsFromEnvironment(),
          isNull,
        );
        expect(await FcmPushService.initializeFirebase(), isFalse);
      },
    );

    test(
      'refreshPermissionAndSyncToken checks status without prompting and syncs FCM token after permission enabled in settings',
      () async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_settings_1');
        messagingClient.currentPermissionStatus =
            NotificationPermissionState.denied;

        final initial = await pushService.refreshPermissionAndSyncToken();
        expect(initial, equals(NotificationPermissionState.denied));
        expect(messagingClient.requestPermissionCallCount, equals(0));
        expect(transport.requests, isEmpty);

        // User enables notifications in Android Settings and returns to app
        messagingClient.currentPermissionStatus =
            NotificationPermissionState.granted;
        final resumed = await pushService.refreshPermissionAndSyncToken();
        expect(resumed, equals(NotificationPermissionState.granted));
        expect(messagingClient.requestPermissionCallCount, equals(0));
        expect(transport.requests, hasLength(1));
        expect(
          transport.requests.single.uri.toString(),
          equals('https://api.esouqstore.com/users/me/fcm-token'),
        );

        // Second resume with unchanged token does not duplicate registration
        await pushService.refreshPermissionAndSyncToken();
        expect(transport.requests, hasLength(1));
      },
    );

    test(
      'openNotificationSettings delegates to Android permissions channel',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        const channel = MethodChannel('com.esouq.esouq/permissions');
        final calls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call.method);
              if (call.method == 'openNotificationSettings') return true;
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final client = FirebaseFcmMessagingClient();
        expect(await client.openNotificationSettings(), isTrue);
        expect(calls, equals(['openNotificationSettings']));
      },
    );

    test(
      'AuthRepositoryImpl.logout unregisters current FCM token before clearing credentials',
      () async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_logout_1');
        await storage.write(
          key: StorageKeys.refreshToken,
          value: 'refresh_logout_1',
        );
        await storage.write(key: StorageKeys.userId, value: 'usr_1');
        await storage.write(key: StorageKeys.userRole, value: 'customer');

        await pushService.syncAfterAuthentication();
        expect(
          await storage.read(key: StorageKeys.fcmToken),
          equals('fcm_device_token_123'),
        );
        expect(transport.requests, hasLength(1));

        final authRepo = AuthRepositoryImpl(
          apiClient: apiClient,
          secureStorage: storage,
          pushService: pushService,
        );

        await authRepo.logout();

        // Expected sequence: POST register -> DELETE unregister (with JWT) -> POST /auth/logout
        expect(transport.requests, hasLength(3));
        final unregisterReq = transport.requests[1];
        expect(unregisterReq.method, equals(HttpMethod.delete));
        expect(
          unregisterReq.uri.toString(),
          equals('https://api.esouqstore.com/users/me/fcm-token'),
        );
        expect(
          unregisterReq.headers['Authorization'],
          equals('Bearer jwt_logout_1'),
        );
        expect(
          jsonDecode(unregisterReq.body!),
          equals({'token': 'fcm_device_token_123'}),
        );

        final logoutReq = transport.requests[2];
        expect(logoutReq.method, equals(HttpMethod.post));
        expect(
          logoutReq.uri.toString(),
          equals('https://api.esouqstore.com/auth/logout'),
        );

        // Local credentials and stored device token must be cleared afterward
        expect(await storage.read(key: StorageKeys.authToken), isNull);
        expect(await storage.read(key: StorageKeys.refreshToken), isNull);
        expect(await storage.read(key: StorageKeys.userId), isNull);
        expect(await storage.read(key: StorageKeys.userRole), isNull);
        expect(await storage.read(key: StorageKeys.fcmToken), isNull);
      },
    );

    test(
      'AuthRepositoryImpl.logout completes cleanly even if FCM unregister fails',
      () async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_fail_1');
        await storage.write(
          key: StorageKeys.refreshToken,
          value: 'refresh_fail_1',
        );
        await storage.write(
          key: StorageKeys.fcmToken,
          value: 'persisted_fcm_tok',
        );

        final failingTransport = _SequentialMockTransport((req) {
          if (req.method == HttpMethod.delete &&
              req.uri.path == '/users/me/fcm-token') {
            throw NetworkException(message: 'Network down during logout');
          }
          return const HttpResponseData(
            statusCode: 204,
            body: '',
            headers: {},
          );
        });
        final failingApiClient = DefaultApiClient(
          baseUrl: 'https://api.esouqstore.com',
          transport: failingTransport,
          secureStorage: storage,
        );
        final localPush = FcmPushService(
          apiClient: failingApiClient,
          secureStorage: storage,
          messagingClient: messagingClient,
        );
        final authRepo = AuthRepositoryImpl(
          apiClient: failingApiClient,
          secureStorage: storage,
          pushService: localPush,
        );

        await authRepo.logout();

        expect(failingTransport.requests, hasLength(2));
        expect(failingTransport.requests[0].method, equals(HttpMethod.delete));
        expect(
          jsonDecode(failingTransport.requests[0].body!),
          equals({'token': 'persisted_fcm_tok'}),
        );
        expect(
          failingTransport.requests[1].uri.toString(),
          equals('https://api.esouqstore.com/auth/logout'),
        );
        expect(await storage.read(key: StorageKeys.authToken), isNull);
        expect(await storage.read(key: StorageKeys.fcmToken), isNull);

        await localPush.dispose();
      },
    );
  });
}

class _SequentialMockTransport implements HttpTransport {
  final HttpResponseData Function(_RecordedRequest req) handler;
  final List<_RecordedRequest> requests = [];

  _SequentialMockTransport(this.handler);

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    final req = _RecordedRequest(
      uri: uri,
      method: method,
      headers: Map<String, String>.from(headers),
      body: body,
    );
    requests.add(req);
    return handler(req);
  }
}
