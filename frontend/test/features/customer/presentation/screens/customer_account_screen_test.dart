import 'dart:async';

import 'package:esouq/core/constants/storage_keys.dart';
import 'package:esouq/core/network/api_client.dart';
import 'package:esouq/core/network/http_method.dart';
import 'package:esouq/core/network/http_transport.dart';
import 'package:esouq/core/notifications/fcm_push_service.dart';
import 'package:esouq/core/routing/app_routes.dart';
import 'package:esouq/core/storage/secure_storage.dart';
import 'package:esouq/features/auth/domain/models/user_model.dart';
import 'package:esouq/features/auth/domain/models/user_role.dart';
import 'package:esouq/features/auth/presentation/widgets/auth_scope.dart';
import 'package:esouq/features/customer/application/points_notifier.dart';
import 'package:esouq/features/customer/domain/repositories/order_repository.dart';
import 'package:esouq/features/customer/presentation/screens/customer_account_screen.dart';
import 'package:esouq/features/customer/presentation/screens/customer_edit_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../auth/mocks/mock_auth_repository.dart';
import '../../mocks/mock_order_repository.dart';

void main() {
  group('CustomerAccountScreen', () {
    late MockAuthRepository mockAuthRepository;

    final testUser = const UserModel(
      id: 'usr_customer_1',
      phoneNumber: '+966501234567',
      email: 'customer@esouq.com',
      fullName: 'Fatima Al-Zahra',
      role: UserRole.customer,
      isEmailVerified: true,
      isActive: true,
    );

    setUp(() {
      mockAuthRepository = MockAuthRepository();
      mockAuthRepository.currentUser = testUser;
    });

    Widget buildTestWidget({
      UserModel? initialUser,
      PointsNotifier? pointsNotifier,
    }) {
      return MaterialApp(
        onGenerateRoute: (settings) {
          if (settings.name == AppRoutes.login) {
            return MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('Login Screen')),
            );
          }
          return null;
        },
        home: CustomerAccountScreen(
          authRepository: mockAuthRepository,
          initialUser: initialUser,
          pointsNotifier: pointsNotifier,
        ),
      );
    }

    testWidgets('renders real user name, phone, verified email, and role badge', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(initialUser: testUser));
      await tester.pumpAndSettle();

      expect(find.text('Customer Account'), findsOneWidget);
      expect(find.byKey(const Key('account_user_name')), findsOneWidget);
      expect(find.text('Fatima Al-Zahra'), findsOneWidget);
      expect(find.byKey(const Key('account_user_phone')), findsOneWidget);
      expect(find.text('+966501234567'), findsOneWidget);
      expect(find.byKey(const Key('account_user_email')), findsOneWidget);
      expect(find.text('customer@esouq.com'), findsOneWidget);
      expect(find.byKey(const Key('account_email_verified_badge')), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('Customer'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
    });

    testWidgets(
      'does not mark email verified merely because email exists when backend omits verified flag',
      (tester) async {
        const unverifiedUser = UserModel(
          id: 'usr_customer_old',
          phoneNumber: '+966501234568',
          email: 'older.gmail@gmail.com',
          fullName: 'Older Customer',
          role: UserRole.customer,
          isEmailVerified: false,
          isActive: true,
        );
        await tester.pumpWidget(buildTestWidget(initialUser: unverifiedUser));
        await tester.pumpAndSettle();

        expect(find.text('older.gmail@gmail.com'), findsOneWidget);
        expect(
          find.byKey(const Key('account_email_verified_badge')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Edit Profile action exists and navigates to CustomerEditProfileScreen',
      (tester) async {
        await tester.pumpWidget(buildTestWidget(initialUser: testUser));
        await tester.pumpAndSettle();

        final editTile = find.byKey(const Key('account_edit_profile_tile'));
        expect(editTile, findsOneWidget);

        await tester.tap(editTile);
        await tester.pumpAndSettle();

        expect(find.byType(CustomerEditProfileScreen), findsOneWidget);
        expect(find.text('Edit Profile'), findsOneWidget);
      },
    );

    testWidgets(
      'Sign Out button remains functional and calls repository logout',
      (tester) async {
        await tester.pumpWidget(buildTestWidget(initialUser: testUser));
        await tester.pumpAndSettle();

        final signOutBtn = find.byKey(const Key('account_signout_button'));
        expect(signOutBtn, findsOneWidget);

        await tester.ensureVisible(signOutBtn);
        await tester.pumpAndSettle();
        await tester.tap(signOutBtn);
        await tester.pumpAndSettle();

        expect(mockAuthRepository.logoutCallCount, equals(1));
        expect(find.text('Login Screen'), findsOneWidget);
      },
    );

    testWidgets('refreshes profile information when refresh button is tapped', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(initialUser: testUser));
      await tester.pumpAndSettle();

      // Update the user in repository
      final updatedUser = const UserModel(
        id: 'usr_customer_1',
        phoneNumber: '+966501234567',
        email: 'newemail@esouq.com',
        fullName: 'Fatima Updated',
        role: UserRole.customer,
      );
      mockAuthRepository.currentUser = updatedUser;

      final refreshBtn = find.byKey(const Key('account_refresh_button'));
      expect(refreshBtn, findsOneWidget);
      await tester.tap(refreshBtn);
      await tester.pumpAndSettle();

      expect(find.text('Fatima Updated'), findsOneWidget);
      expect(find.text('newemail@esouq.com'), findsOneWidget);
    });

    testWidgets(
      'mounts cleanly and loads user asynchronously when initialUser is null (didChangeDependencies)',
      (tester) async {
        // Mount without initialUser - should trigger _loadUser via didChangeDependencies
        await tester.pumpWidget(buildTestWidget(initialUser: null));

        // Before settle, may show loading indicator or user once resolved
        await tester.pumpAndSettle();

        expect(find.text('Customer Account'), findsOneWidget);
        expect(find.text('Fatima Al-Zahra'), findsOneWidget);
        expect(find.text('+966501234567'), findsOneWidget);
        expect(find.text('customer@esouq.com'), findsOneWidget);
        expect(find.text('Customer'), findsOneWidget);
      },
    );

    testWidgets(
      'mounts cleanly within AuthScope ancestor without initState lifecycle crash',
      (tester) async {
        // Mount inside AuthScope without passing widget.authRepository or widget.initialUser
        await tester.pumpWidget(
          MaterialApp(
            home: AuthScope(
              repository: mockAuthRepository,
              child: const CustomerAccountScreen(),
            ),
          ),
        );

        // This would throw "dependOnInheritedWidgetOfExactType<AuthScope>() called before initState completed"
        // if user loading or repository access is performed in initState.
        expect(tester.takeException(), isNull);

        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Customer Account'), findsOneWidget);
        expect(find.text('Fatima Al-Zahra'), findsOneWidget);
        expect(find.text('+966501234567'), findsOneWidget);
      },
    );

    testWidgets('renders loyalty points card with available balance and monetary worth', (
      tester,
    ) async {
      final mockOrderRepo = MockOrderRepository();
      final pointsNotifier = PointsNotifier(
        orderRepository: mockOrderRepo,
        initialPointsInfo: const CustomerPointsInfo(
          isEnabled: true,
          pointsPerCurrencyUnit: 0.10,
          balance: 250,
        ),
      );

      await tester.pumpWidget(
        buildTestWidget(
          initialUser: testUser,
          pointsNotifier: pointsNotifier,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('account_loyalty_points_card')), findsOneWidget);
      expect(find.text('Loyalty Points'), findsOneWidget);
      expect(find.byKey(const Key('account_points_balance_text')), findsOneWidget);
      expect(find.text('Available Points: 250'), findsOneWidget);
      expect(find.text('Worth 25.00 SAR (1 pt = 0.10 SAR)'), findsOneWidget);
      expect(
        find.text('Redeemable at checkout for discounts on eligible orders.'),
        findsOneWidget,
      );

      pointsNotifier.dispose();
    });

    testWidgets('loyalty points card renders 0 points gracefully when notifier has no points', (
      tester,
    ) async {
      final mockOrderRepo = MockOrderRepository();
      final pointsNotifier = PointsNotifier(
        orderRepository: mockOrderRepo,
        initialPointsInfo: const CustomerPointsInfo(
          isEnabled: true,
          pointsPerCurrencyUnit: 0.10,
          balance: 0,
        ),
      );

      await tester.pumpWidget(
        buildTestWidget(
          initialUser: testUser,
          pointsNotifier: pointsNotifier,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('account_loyalty_points_card')), findsOneWidget);
      expect(find.text('Available Points: 0'), findsOneWidget);
      expect(find.textContaining('Worth'), findsNothing);

      pointsNotifier.dispose();
    });

    testWidgets('refreshing account profile triggers points balance refresh', (
      tester,
    ) async {
      final mockOrderRepo = MockOrderRepository();
      mockOrderRepo.pointsInfoToReturn = const CustomerPointsInfo(
        isEnabled: true,
        pointsPerCurrencyUnit: 0.10,
        balance: 50,
      );
      final pointsNotifier = PointsNotifier(
        orderRepository: mockOrderRepo,
        initialPointsInfo: const CustomerPointsInfo(
          isEnabled: true,
          pointsPerCurrencyUnit: 0.10,
          balance: 10,
        ),
      );
      await pointsNotifier.loadForStore('store-1');

      await tester.pumpWidget(
        buildTestWidget(
          initialUser: testUser,
          pointsNotifier: pointsNotifier,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Available Points: 50'), findsOneWidget);

      // Now update mock order repository points
      mockOrderRepo.pointsInfoToReturn = const CustomerPointsInfo(
        isEnabled: true,
        pointsPerCurrencyUnit: 0.10,
        balance: 120,
      );

      // Tap refresh button on AppBar
      final refreshBtn = find.byKey(const Key('account_refresh_button'));
      await tester.tap(refreshBtn);
      await tester.pumpAndSettle();

      // Verify points were refreshed
      expect(find.text('Available Points: 120'), findsOneWidget);

      pointsNotifier.dispose();
    });

    testWidgets(
      'editing profile keeps verified email locked, updates name on Account screen, and persists across fresh profile fetch',
      (tester) async {
        await tester.pumpWidget(buildTestWidget(initialUser: testUser));
        await tester.pumpAndSettle();

        // Navigate to Edit Profile
        await tester.tap(find.byKey(const Key('account_edit_profile_tile')));
        await tester.pumpAndSettle();

        // Phone field stays locked
        final phoneField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('edit_profile_phone_field')),
            matching: find.byType(TextField),
          ),
        );
        expect(phoneField.readOnly, isTrue);
        expect(phoneField.enabled, isFalse);

        // Verified email field stays locked and shows Verified badge
        final emailField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('edit_profile_email_field')),
            matching: find.byType(TextField),
          ),
        );
        expect(emailField.readOnly, isTrue);
        expect(emailField.enabled, isFalse);
        expect(
          find.byKey(const Key('edit_profile_email_verified_badge')),
          findsOneWidget,
        );

        // Update name only
        await tester.enterText(
          find.byKey(const Key('edit_profile_name_field')),
          'Fatima Persisted',
        );
        await tester.tap(find.byKey(const Key('edit_profile_save_button')));
        await tester.pumpAndSettle();

        expect(mockAuthRepository.lastUpdateName, equals('Fatima Persisted'));
        expect(mockAuthRepository.lastUpdateEmail, isNull);

        // Returned to Account screen and displays updated name + preserved verified email
        expect(find.byType(CustomerAccountScreen), findsOneWidget);
        expect(find.text('Fatima Persisted'), findsOneWidget);
        expect(find.text('customer@esouq.com'), findsOneWidget);
        expect(find.text('+966501234567'), findsOneWidget);

        // Fresh profile fetch retains updated name and verified email
        await tester.tap(find.byKey(const Key('account_refresh_button')));
        await tester.pumpAndSettle();

        expect(find.text('Fatima Persisted'), findsOneWidget);
        expect(find.text('customer@esouq.com'), findsOneWidget);
      },
    );

    testWidgets(
      'Notification Settings shows Denied/Enable, PermanentlyDenied/Settings, and refreshes + syncs FCM on app resume',
      (tester) async {
        final storage = _MemorySecureStorage();
        await storage.write(key: StorageKeys.authToken, value: 'jwt_account_1');
        final transport = _SpyHttpTransport();
        final apiClient = DefaultApiClient(
          baseUrl: 'https://api.esouqstore.com/',
          transport: transport,
          tokenProvider: () => storage.read(key: StorageKeys.authToken),
          secureStorage: storage,
        );
        final client = _FakeSettingsFcmClient();
        final pushService = FcmPushService(
          apiClient: apiClient,
          secureStorage: storage,
          messagingClient: client,
        );
        addTearDown(() async {
          await pushService.dispose();
          await client.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: CustomerAccountScreen(
              authRepository: mockAuthRepository,
              initialUser: testUser,
              pushService: pushService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('notification_permission_card')), findsOneWidget);
        expect(find.text('Notification Settings'), findsOneWidget);
        expect(find.text('Denied'), findsOneWidget);
        expect(find.text('Disabled — tap Enable for order updates'), findsNothing);
        expect(find.text('Push alerts enabled on this device'), findsNothing);
        expect(find.text('Blocked in Android Settings'), findsNothing);
        expect(find.text('Dark Mode'), findsNothing);
        expect(find.byKey(const Key('enable_notifications_button')), findsOneWidget);
        expect(find.byKey(const Key('notification_order_updates_row')), findsNothing);
        expect(find.byKey(const Key('notification_promotions_row')), findsNothing);
        expect(find.textContaining('Order Updates:'), findsNothing);
        expect(find.textContaining('Promotional Alerts:'), findsNothing);

        // User taps Enable Notifications and denies -> becomes permanentlyDenied on next check
        client.requestedResult = NotificationPermissionState.denied;
        await tester.ensureVisible(
          find.byKey(const Key('enable_notifications_button')),
        );
        await tester.tap(find.byKey(const Key('enable_notifications_button')));
        await tester.pumpAndSettle();

        expect(client.requestCount, equals(1));
        expect(transport.postCount, equals(0));

        // Next resume sees permanentlyDenied and shows Open Device Settings
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(find.text('Blocked in Settings'), findsOneWidget);
        expect(find.byKey(const Key('open_device_settings_button')), findsOneWidget);

        // Tapping Open Device Settings calls platform settings launcher
        await tester.ensureVisible(
          find.byKey(const Key('open_device_settings_button')),
        );
        await tester.tap(find.byKey(const Key('open_device_settings_button')));
        await tester.pumpAndSettle();
        expect(client.openSettingsCount, equals(1));

        // Returning from Settings with granted permission updates badge and syncs FCM token
        client.currentStatus = NotificationPermissionState.granted;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(find.text('Enabled'), findsOneWidget);
        expect(find.byKey(const Key('enable_notifications_button')), findsNothing);
        expect(find.byKey(const Key('open_device_settings_button')), findsNothing);
        expect(transport.postCount, equals(1));
      },
    );

    testWidgets(
      'shows green Verified Account badge only when hasVerifiedEmail is true',
      (tester) async {
        final verifiedUser = testUser.copyWith(isEmailVerified: true);

        await tester.pumpWidget(
          MaterialApp(
            home: CustomerAccountScreen(
              authRepository: mockAuthRepository,
              initialUser: verifiedUser,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('account_verified_badge')), findsOneWidget);
        expect(find.text('Verified Account'), findsOneWidget);
      },
    );

    testWidgets(
      'hides Verified Account badge when email is present but unverified',
      (tester) async {
        final unverifiedUser = testUser.copyWith(
          email: 'unverified@esouqstore.com',
          isEmailVerified: false,
          emailVerifiedAt: null,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: CustomerAccountScreen(
              authRepository: mockAuthRepository,
              initialUser: unverifiedUser,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('unverified@esouqstore.com'), findsOneWidget);
        expect(find.byKey(const Key('account_verified_badge')), findsNothing);
        expect(find.text('Verified Account'), findsNothing);
      },
    );
  });
}

class _MemorySecureStorage implements SecureStorage {
  final Map<String, String> _data = {};

  @override
  Future<void> write({required String key, required String value}) async =>
      _data[key] = value;

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<void> deleteAll() async => _data.clear();

  @override
  Future<bool> containsKey({required String key}) async =>
      _data.containsKey(key);
}

class _SpyHttpTransport implements HttpTransport {
  int postCount = 0;

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    if (method == HttpMethod.post && uri.path == '/users/me/fcm-token') {
      postCount++;
    }
    return const HttpResponseData(
      statusCode: 200,
      body: '{"message":"FCM token registered successfully."}',
      headers: {},
    );
  }
}

class _FakeSettingsFcmClient implements FcmMessagingClient {
  NotificationPermissionState currentStatus =
      NotificationPermissionState.denied;
  NotificationPermissionState requestedResult =
      NotificationPermissionState.granted;
  int requestCount = 0;
  int openSettingsCount = 0;

  final _refresh = StreamController<String>.broadcast();
  final _fg = StreamController<PushNotificationMessage>.broadcast();
  final _opened = StreamController<PushNotificationMessage>.broadcast();

  @override
  Future<bool> ensureInitialized() async => true;

  @override
  Future<NotificationPermissionState> getPermissionStatus() async =>
      currentStatus;

  @override
  Future<NotificationPermissionState> requestPermission() async {
    requestCount++;
    currentStatus = requestedResult;
    return requestedResult;
  }

  @override
  Future<bool> openNotificationSettings() async {
    openSettingsCount++;
    return true;
  }

  @override
  Future<String?> getToken() async => 'fcm_resumed_token_789';

  @override
  Stream<String> get onTokenRefresh => _refresh.stream;

  @override
  Stream<PushNotificationMessage> get onMessage => _fg.stream;

  @override
  Stream<PushNotificationMessage> get onMessageOpenedApp => _opened.stream;

  @override
  Future<PushNotificationMessage?> getInitialMessage() async => null;

  Future<void> dispose() async {
    await _refresh.close();
    await _fg.close();
    await _opened.close();
  }
}
