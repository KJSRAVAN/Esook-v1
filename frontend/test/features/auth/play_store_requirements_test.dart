import 'dart:convert';

import 'package:esouq/core/constants/app_constants.dart';
import 'package:esouq/core/constants/storage_keys.dart';
import 'package:esouq/core/error/failures.dart';
import 'package:esouq/core/network/api_client.dart';
import 'package:esouq/core/network/http_method.dart';
import 'package:esouq/core/network/http_transport.dart';
import 'package:esouq/core/routing/app_routes.dart';
import 'package:esouq/core/storage/secure_storage.dart';
import 'package:esouq/core/utils/result.dart';
import 'package:esouq/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:esouq/features/auth/domain/models/user_model.dart';
import 'package:esouq/features/auth/domain/models/user_role.dart';
import 'package:esouq/features/auth/presentation/screens/customer_login_screen.dart';
import 'package:esouq/features/auth/presentation/widgets/account_deletion_helper.dart';
import 'package:esouq/features/customer/presentation/screens/customer_account_screen.dart';
import 'package:esouq/features/rider/data/repositories/rider_repository_impl.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mocks/mock_auth_repository.dart';

class _MemStorage implements SecureStorage {
  final Map<String, String> data = {};

  @override
  Future<bool> containsKey({required String key}) async =>
      data.containsKey(key);

  @override
  Future<void> delete({required String key}) async => data.remove(key);

  @override
  Future<void> deleteAll() async => data.clear();

  @override
  Future<String?> read({required String key}) async => data[key];

  @override
  Future<void> write({required String key, required String value}) async =>
      data[key] = value;
}

class _CaptureTransport implements HttpTransport {
  Uri? lastUri;
  HttpMethod? lastMethod;
  Map<String, dynamic>? lastBody;
  int responseStatus = 200;
  String responseBody = '{}';

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    Map<String, String>? headers,
    dynamic body,
    Duration? timeout,
  }) async {
    lastUri = uri;
    lastMethod = method;
    if (body is String && body.isNotEmpty) {
      lastBody = jsonDecode(body) as Map<String, dynamic>;
    }
    return HttpResponseData(
      statusCode: responseStatus,
      body: responseBody,
      headers: const {},
    );
  }
}

void main() {
  test('AppConstants.privacyPolicyUrl matches partner specification', () {
    expect(
      AppConstants.privacyPolicyUrl,
      equals('https://api.esouqstore.com/privacy'),
    );
  });

  testWidgets('CustomerLoginScreen renders Privacy Policy footer link', (
    tester,
  ) async {
    final mockAuth = MockAuthRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: CustomerLoginScreen(authRepository: mockAuth),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login_privacy_policy_link')), findsOneWidget);
    expect(
      find.textContaining('By continuing, you agree to our Privacy Policy'),
      findsOneWidget,
    );
  });

  testWidgets(
    'CustomerAccountScreen displays Privacy Policy and Delete Account rows',
    (tester) async {
      final mockAuth = MockAuthRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerAccountScreen(
            authRepository: mockAuth,
            initialUser: const UserModel(
              id: 'u1',
              phoneNumber: '+966500000001',
              fullName: 'Sara',
              role: UserRole.customer,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('account_privacy_policy_tile')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('account_delete_account_tile')),
        findsOneWidget,
      );
    },
  );

  test('AuthRepositoryImpl.deleteAccount calls DELETE /users/me and clears storage', () async {
    final storage = _MemStorage();
    await storage.write(key: StorageKeys.authToken, value: 'jwt_123');
    await storage.write(key: StorageKeys.refreshToken, value: 'ref_123');
    await storage.write(key: StorageKeys.userId, value: 'u1');
    await storage.write(key: StorageKeys.userRole, value: 'CUSTOMER');

    final transport = _CaptureTransport();
    final apiClient = DefaultApiClient(
      baseUrl: 'https://api.esouqstore.com/',
      transport: transport,
      tokenProvider: () => storage.read(key: StorageKeys.authToken),
      secureStorage: storage,
    );
    final repo = AuthRepositoryImpl(
      apiClient: apiClient,
      secureStorage: storage,
    );

    final result = await repo.deleteAccount();

    expect(result.isSuccess, isTrue);
    expect(transport.lastMethod, equals(HttpMethod.delete));
    expect(transport.lastUri?.path, equals('/users/me'));
    expect(await storage.read(key: StorageKeys.authToken), isNull);
    expect(await storage.read(key: StorageKeys.refreshToken), isNull);
    expect(await storage.read(key: StorageKeys.userId), isNull);
    expect(await storage.read(key: StorageKeys.userRole), isNull);
  });

  testWidgets(
    'showDeleteAccountFlow shows DRIVER_HAS_ACTIVE_DELIVERY message and stays on screen',
    (tester) async {
      final mockAuth = MockAuthRepository()
        ..deleteAccountResult = Result.failure(
          const ValidationFailure(
            message: 'DRIVER_HAS_ACTIVE_DELIVERY: complete active order first',
          ),
        );

      await tester.pumpWidget(
        MaterialApp(
          routes: {
            AppRoutes.login: (_) => const Scaffold(body: Text('Login Screen')),
          },
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () =>
                    showDeleteAccountFlow(ctx, authRepository: mockAuth),
                child: const Text('Open Delete'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Delete'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('delete_account_dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete_account_confirm_btn')));
      await tester.pumpAndSettle();

      expect(mockAuth.deleteAccountCallCount, equals(1));
      expect(
        find.textContaining('while an active delivery is in progress'),
        findsOneWidget,
      );
      expect(find.text('Login Screen'), findsNothing);
    },
  );

  test(
    'RiderRepositoryImpl.getHistory forwards page, limit, and status query params',
    () async {
      final transport = _CaptureTransport()..responseBody = '{"data": []}';
      final apiClient = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com/',
        transport: transport,
      );
      final repo = RiderRepositoryImpl(apiClient: apiClient);

      final result = await repo.getHistory(
        page: 2,
        limit: 15,
        status: 'DELIVERED',
      );

      expect(result.isSuccess, isTrue);
      expect(transport.lastUri?.path, equals('/drivers/orders/history'));
      expect(transport.lastUri?.queryParameters['page'], equals('2'));
      expect(transport.lastUri?.queryParameters['limit'], equals('15'));
      expect(transport.lastUri?.queryParameters['status'], equals('DELIVERED'));
    },
  );
}
