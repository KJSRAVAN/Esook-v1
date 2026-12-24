import 'dart:async';

import 'package:esouq/core/constants/storage_keys.dart';
import 'package:esouq/core/network/api_client.dart';
import 'package:esouq/core/network/http_method.dart';
import 'package:esouq/core/network/http_transport.dart';
import 'package:esouq/core/notifications/fcm_push_service.dart';
import 'package:esouq/core/notifications/notification_navigation_handler.dart';
import 'package:esouq/core/notifications/notification_order_detail_screen.dart';
import 'package:esouq/core/routing/app_routes.dart';
import 'package:esouq/core/storage/secure_storage.dart';
import 'package:esouq/features/auth/domain/models/user_model.dart';
import 'package:esouq/features/auth/domain/models/user_role.dart';
import 'package:esouq/features/customer/presentation/screens/customer_order_tracking_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/auth/mocks/mock_auth_repository.dart';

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

class _StubTransport implements HttpTransport {
  String responseBody = '{"id":"order_123","status":"READY","fulfillment":"DELIVERY","items":[]}';
  int statusCode = 200;

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    return HttpResponseData(
      statusCode: statusCode,
      body: responseBody,
      headers: const {},
    );
  }
}

class _FakeMessagingClient implements FcmMessagingClient {
  PushNotificationMessage? initialMessage;
  final StreamController<String> refreshController =
      StreamController<String>.broadcast();
  final StreamController<PushNotificationMessage> foregroundController =
      StreamController<PushNotificationMessage>.broadcast();
  final StreamController<PushNotificationMessage> openedAppController =
      StreamController<PushNotificationMessage>.broadcast();

  @override
  Future<bool> ensureInitialized() async => true;

  @override
  Future<NotificationPermissionState> getPermissionStatus() async =>
      NotificationPermissionState.granted;

  @override
  Future<NotificationPermissionState> requestPermission() async =>
      NotificationPermissionState.granted;

  @override
  Future<bool> openNotificationSettings() async => true;

  @override
  Future<String?> getToken() async => 'tok_nav_test';

  @override
  Stream<String> get onTokenRefresh => refreshController.stream;

  @override
  Stream<PushNotificationMessage> get onMessage => foregroundController.stream;

  @override
  Stream<PushNotificationMessage> get onMessageOpenedApp =>
      openedAppController.stream;

  @override
  Future<PushNotificationMessage?> getInitialMessage() async => initialMessage;
}

void main() {
  group('NotificationOrderTarget.parse', () {
    test('parses valid orderId and status and rejects missing or malformed IDs', () {
      expect(
        NotificationOrderTarget.parse(const PushNotificationMessage(data: {})),
        isNull,
      );
      expect(
        NotificationOrderTarget.parse(
          const PushNotificationMessage(data: {'orderId': '   '}),
        ),
        isNull,
      );
      expect(
        NotificationOrderTarget.parse(
          const PushNotificationMessage(data: {'orderId': '../orders/all'}),
        ),
        isNull,
      );
      expect(
        NotificationOrderTarget.parse(
          const PushNotificationMessage(data: {'orderId': 'id with spaces'}),
        ),
        isNull,
      );

      final parsed = NotificationOrderTarget.parse(
        const PushNotificationMessage(
          messageId: 'msg-1',
          data: {'orderId': 'clx_ord_987', 'status': 'READY'},
        ),
      );
      expect(parsed, isNotNull);
      expect(parsed!.orderId, equals('clx_ord_987'));
      expect(parsed.status, equals('READY'));
      expect(parsed.dedupeKey, equals('id:msg-1'));
    });
  });

  group('NotificationNavigationHandler', () {
    late _InMemoryStorage storage;
    late DefaultApiClient apiClient;
    late MockAuthRepository authRepository;
    late _FakeMessagingClient messagingClient;
    late FcmPushService pushService;
    late GlobalKey<NavigatorState> navKey;
    late NotificationNavigationHandler handler;
    late List<(UserRole, NotificationOrderTarget)> openedTargets;

    setUp(() {
      storage = _InMemoryStorage();
      apiClient = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com',
        transport: _StubTransport(),
      );
      authRepository = MockAuthRepository();
      messagingClient = _FakeMessagingClient();
      pushService = FcmPushService(
        apiClient: apiClient,
        secureStorage: storage,
        messagingClient: messagingClient,
      );
      navKey = GlobalKey<NavigatorState>();
      openedTargets = [];
    });

    tearDown(() async {
      await pushService.dispose();
    });

    Widget buildHarness({
      required String initialRoute,
      bool useRealRoleScreens = false,
    }) {
      handler = NotificationNavigationHandler(
        navigatorKey: navKey,
        secureStorage: storage,
        apiClient: apiClient,
        authRepository: authRepository,
        screenBuilder: useRealRoleScreens
            ? null
            : (_, role, target) {
                openedTargets.add((role, target));
                return Scaffold(
                  body: Text(
                    'Opened ${role.value}:${target.orderId}:${target.status ?? ''}',
                  ),
                );
              },
      );

      return MaterialApp(
        navigatorKey: navKey,
        navigatorObservers: [handler.navigatorObserver],
        initialRoute: initialRoute,
        onGenerateRoute: (settings) {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => Scaffold(
              body: Text('Route: ${settings.name}'),
            ),
          );
        },
      );
    }

    testWidgets(
      'background tap navigates authenticated customer and avoids duplicates',
      (tester) async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_cust');
        await storage.write(key: StorageKeys.userRole, value: 'customer');

        await tester.pumpWidget(
          buildHarness(
            initialRoute: AppRoutes.customerHome,
            useRealRoleScreens: true,
          ),
        );
        await tester.pumpAndSettle();

        final navigated = await handler.handleNotificationTap(
          const PushNotificationMessage(
            messageId: 'bg-msg-1',
            data: {'orderId': 'order_123', 'status': 'READY'},
          ),
        );
        expect(navigated, isTrue);
        await tester.pumpAndSettle();

        expect(find.byType(CustomerOrderTrackingScreen), findsOneWidget);

        // Duplicate tap with same messageId or while already on route is ignored
        final dupById = await handler.handleNotificationTap(
          const PushNotificationMessage(
            messageId: 'bg-msg-1',
            data: {'orderId': 'order_123', 'status': 'READY'},
          ),
        );
        final dupWhileActive = await handler.handleNotificationTap(
          const PushNotificationMessage(
            messageId: 'bg-msg-2',
            data: {'orderId': 'order_123', 'status': 'READY'},
          ),
        );
        expect(dupById, isFalse);
        expect(dupWhileActive, isFalse);
      },
    );

    testWidgets(
      'terminated initial message waits on bootstrap route then opens after role shell mount',
      (tester) async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_staff');
        await storage.write(key: StorageKeys.userRole, value: 'store_manager');
        messagingClient.initialMessage = const PushNotificationMessage(
          messageId: 'term-msg-1',
          data: {'orderId': 'order_store_7', 'status': 'PENDING'},
        );

        await tester.pumpWidget(buildHarness(initialRoute: AppRoutes.initial));
        await tester.pump();

        final sub = pushService.openedNotifications.listen(
          (msg) => unawaited(handler.handleNotificationTap(msg)),
        );
        addTearDown(sub.cancel);

        // Sync happens while SessionBootstrapScreen is still at '/'
        await pushService.syncAfterAuthentication();
        await tester.pump();

        expect(handler.hasPendingMessage, isTrue);
        expect(openedTargets, isEmpty);

        // Bootstrap resolves and moves onto storeHome with clearStack
        navKey.currentState!.pushNamedAndRemoveUntil(
          AppRoutes.storeHome,
          (_) => false,
        );
        await tester.pumpAndSettle();

        expect(handler.hasPendingMessage, isFalse);
        expect(openedTargets, hasLength(1));
        expect(openedTargets.single.$1, equals(UserRole.storeManager));
        expect(openedTargets.single.$2.orderId, equals('order_store_7'));
        expect(openedTargets.single.$2.status, equals('PENDING'));
      },
    );

    testWidgets(
      'unauthenticated user or unknown role cannot navigate to order details',
      (tester) async {
        await tester.pumpWidget(buildHarness(initialRoute: AppRoutes.login));
        await tester.pumpAndSettle();

        final blockedOnLogin = await handler.handleNotificationTap(
          const PushNotificationMessage(
            messageId: 'unauth-1',
            data: {'orderId': 'order_999'},
          ),
        );
        expect(blockedOnLogin, isFalse);
        expect(openedTargets, isEmpty);

        // Token present but role unknown -> refused
        navKey.currentState!.pushReplacementNamed(AppRoutes.customerHome);
        await tester.pumpAndSettle();
        await storage.write(key: StorageKeys.authToken, value: 'jwt_weird');
        await storage.write(key: StorageKeys.userRole, value: 'unknown');
        authRepository.currentUser = const UserModel(
          id: 'u-x',
          phoneNumber: '+966500000000',
          fullName: 'Unknown',
          role: UserRole.unknown,
        );

        final blockedUnknownRole = await handler.handleNotificationTap(
          const PushNotificationMessage(
            messageId: 'unknown-role-1',
            data: {'orderId': 'order_999'},
          ),
        );
        expect(blockedUnknownRole, isFalse);
        expect(openedTargets, isEmpty);
      },
    );

    testWidgets(
      'routes store staff and delivery rider to NotificationOrderDetailScreen (never customer tracking)',
      (tester) async {
        await storage.write(key: StorageKeys.authToken, value: 'jwt_rider');
        await storage.write(
          key: StorageKeys.userRole,
          value: 'delivery_rider',
        );

        await tester.pumpWidget(
          buildHarness(
            initialRoute: AppRoutes.riderHome,
            useRealRoleScreens: true,
          ),
        );
        await tester.pumpAndSettle();

        final pushed = await handler.handleNotificationTap(
          const PushNotificationMessage(
            messageId: 'rider-msg-1',
            data: {'orderId': 'order_123', 'status': 'READY'},
          ),
        );
        expect(pushed, isTrue);
        await tester.pumpAndSettle();

        expect(find.byType(NotificationOrderDetailScreen), findsOneWidget);
        expect(find.byType(CustomerOrderTrackingScreen), findsNothing);
      },
    );
  });
}
