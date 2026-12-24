import 'dart:convert';

import 'package:esouq/core/config/app_config.dart';
import 'package:esouq/core/config/environment.dart';
import 'package:esouq/core/constants/storage_keys.dart';
import 'package:esouq/core/network/api_client.dart';
import 'package:esouq/core/network/http_method.dart';
import 'package:esouq/core/network/http_transport.dart';
import 'package:esouq/core/routing/app_routes.dart';
import 'package:esouq/core/storage/in_memory_secure_storage.dart';
import 'package:esouq/core/theme/app_theme.dart';
import 'package:esouq/core/theme/theme_controller.dart';
import 'package:esouq/core/utils/result.dart';
import 'package:esouq/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:esouq/features/auth/domain/models/user_model.dart';
import 'package:esouq/features/auth/domain/models/user_role.dart';
import 'package:esouq/features/customer/application/wishlist_notifier.dart';
import 'package:esouq/features/customer/cart/application/cart_notifier.dart';
import 'package:esouq/features/customer/domain/models/product_model.dart';
import 'package:esouq/features/customer/presentation/screens/customer_account_screen.dart';
import 'package:esouq/features/customer/presentation/screens/customer_shell.dart';
import 'package:esouq/features/customer/presentation/screens/wishlist_screen.dart';
import 'package:esouq/features/customer/presentation/widgets/product_card.dart';
import 'package:esouq/features/customer/presentation/widgets/product_detail_sheet.dart';
import 'package:esouq/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/mocks/mock_auth_repository.dart';
import 'mocks/mock_cart_repository.dart';
import 'mocks/mock_order_repository.dart';
import 'mocks/mock_product_repository.dart';
import 'mocks/mock_store_repository.dart';

void main() {
  const sampleProductA = ProductModel(
    id: 'prod-101',
    storeId: 'store-1',
    name: 'Organic Green Apples',
    category: 'Fruits',
    price: 12.50,
    offerPrice: 9.90,
    isAvailable: true,
    loyaltyPointsPerUnit: 4,
  );

  const sampleProductB = ProductModel(
    id: 'prod-102',
    storeId: 'store-1',
    name: 'Fresh Olive Oil 500ml',
    category: 'Pantry',
    price: 28.00,
    isAvailable: true,
    loyaltyPointsPerUnit: 8,
  );

  group('ThemeController & Dark/Light Mode persistence', () {
    test('defaults to light, toggles immediately, and persists across reload', () async {
      final storage = InMemorySecureStorage();
      final controller = ThemeController(secureStorage: storage);

      expect(controller.themeMode, ThemeMode.light);
      expect(controller.isDarkMode, isFalse);

      var notified = 0;
      controller.addListener(() => notified++);

      await controller.toggleDarkMode(true);
      expect(controller.themeMode, ThemeMode.dark);
      expect(controller.isDarkMode, isTrue);
      expect(notified, 1);
      expect(await storage.read(key: StorageKeys.themeMode), 'dark');

      // Simulate app restart with a fresh controller backed by the same storage
      final restartedController = ThemeController(secureStorage: storage);
      await restartedController.load();
      expect(restartedController.themeMode, ThemeMode.dark);
      expect(restartedController.isDarkMode, isTrue);

      await restartedController.toggleDarkMode(false);
      expect(restartedController.themeMode, ThemeMode.light);
      expect(await storage.read(key: StorageKeys.themeMode), 'light');
    });

    testWidgets(
      'EsouqApp restores persisted dark theme on launch and updates live when toggled',
      (tester) async {
        final storage = InMemorySecureStorage();
        await storage.write(key: StorageKeys.themeMode, value: 'dark');

        final themeController = ThemeController(secureStorage: storage);
        await themeController.load();

        const config = AppConfig(
          apiBaseUrl: 'https://test.esouq.com',
          environment: Environment.dev,
        );
        final mockAuthRepo = MockAuthRepository()
          ..checkSessionResult = Result.success(null);

        await tester.pumpWidget(
          EsouqApp(
            config: config,
            secureStorage: storage,
            apiClient: DefaultApiClient(baseUrl: config.apiBaseUrl),
            authRepository: mockAuthRepo,
            themeController: themeController,
          ),
        );
        await tester.pumpAndSettle();

        final ctx = tester.element(find.byType(Scaffold).first);
        expect(Theme.of(ctx).brightness, Brightness.dark);

        await themeController.toggleDarkMode(false);
        await tester.pumpAndSettle();

        final updatedCtx = tester.element(find.byType(Scaffold).first);
        expect(Theme.of(updatedCtx).brightness, Brightness.light);
      },
    );

    testWidgets(
      'Dark Mode switch in CustomerAccountScreen updates ThemeScope immediately and persists',
      (tester) async {
        final storage = InMemorySecureStorage();
        final themeController = ThemeController(secureStorage: storage);
        final authRepo = MockAuthRepository();
        const user = UserModel(
          id: 'usr-1',
          phoneNumber: '+966501234567',
          email: 'user@esouq.com',
          fullName: 'Sara Ali',
          role: UserRole.customer,
          isActive: true,
        );

        await tester.pumpWidget(
          ThemeScope(
            controller: themeController,
            child: ListenableBuilder(
              listenable: themeController,
              builder: (_, __) => MaterialApp(
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: themeController.themeMode,
                home: CustomerAccountScreen(
                  authRepository: authRepo,
                  initialUser: user,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          Theme.of(tester.element(find.byType(CustomerAccountScreen))).brightness,
          Brightness.light,
        );

        await tester.scrollUntilVisible(
          find.byKey(const Key('account_dark_mode_switch')),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('account_dark_mode_switch')));
        await tester.pumpAndSettle();

        expect(themeController.isDarkMode, isTrue);
        expect(
          Theme.of(tester.element(find.byType(CustomerAccountScreen))).brightness,
          Brightness.dark,
        );
        expect(await storage.read(key: StorageKeys.themeMode), 'dark');
      },
    );
  });

  group('WishlistNotifier & Wishlist UI integration', () {
    test('toggles, removes, syncs metadata, and persists per user across app restart', () async {
      final storage = InMemorySecureStorage();
      await storage.write(key: StorageKeys.userId, value: 'cust-A');
      final wishlist = WishlistNotifier(secureStorage: storage);

      expect(wishlist.isEmpty, isTrue);

      // Add
      final added = await wishlist.toggle(sampleProductA);
      expect(added, isTrue);
      expect(wishlist.contains(sampleProductA.id), isTrue);
      expect(wishlist.count, 1);

      await wishlist.toggle(sampleProductB);
      expect(wishlist.count, 2);
      expect(
        await storage.containsKey(
          key: WishlistNotifier.storageKeyForUser('cust-A'),
        ),
        isTrue,
      );
      expect(
        await storage.containsKey(key: StorageKeys.wishlistItems),
        isFalse,
      );

      // Simulate restart with fresh WishlistNotifier while cust-A stays authenticated
      final reloaded = WishlistNotifier(secureStorage: storage);
      await reloaded.load();
      expect(reloaded.count, 2);
      expect(reloaded.contains(sampleProductA.id), isTrue);
      expect(reloaded.contains(sampleProductB.id), isTrue);
      expect(reloaded.items.last.name, 'Organic Green Apples');

      // Sync updated product price
      await reloaded.syncUpdatedProducts([
        sampleProductA.copyWith(price: 11.00, offerPrice: 8.50),
      ]);
      final updatedA = reloaded.items.firstWhere(
        (p) => p.id == sampleProductA.id,
      );
      expect(updatedA.price, 11.00);
      expect(updatedA.offerPrice, 8.50);

      // Toggle off removes product
      final stillSaved = await reloaded.toggle(sampleProductA);
      expect(stillSaved, isFalse);
      expect(reloaded.contains(sampleProductA.id), isFalse);
      expect(reloaded.count, 1);
    });

    test('unauthenticated WishlistNotifier does not read or leak global storage', () async {
      final storage = InMemorySecureStorage();
      await storage.write(
        key: StorageKeys.wishlistItems,
        value: jsonEncode([sampleProductA.toJson()]),
      );

      final wishlist = WishlistNotifier(secureStorage: storage);
      await wishlist.load();
      expect(wishlist.isEmpty, isTrue);
    });

    testWidgets(
      'ProductCard & ProductDetailSheet distinguish selected/unselected heart states without triggering cart',
      (tester) async {
        final storage = InMemorySecureStorage();
        final wishlist = WishlistNotifier(secureStorage: storage);
        final mockCartRepo = MockCartRepository();
        final cartNotifier = CartNotifier(cartRepository: mockCartRepo);
        await cartNotifier.loadForStore('store-1');

        var cardTapped = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SizedBox(
                width: 180,
                height: 242,
                child: ProductCard(
                  product: sampleProductA,
                  cartNotifier: cartNotifier,
                  wishlistNotifier: wishlist,
                  onTap: () => cardTapped = true,
                ),
              ),
            ),
          ),
        );

        // Unselected state initially
        expect(
          find.byIcon(Icons.favorite_border_rounded),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.favorite_rounded), findsNothing);

        // Tap heart -> adds to wishlist cleanly without triggering onTap/cart
        await tester.tap(find.byKey(const Key('wishlist_toggle_prod-101')));
        await tester.pumpAndSettle();

        expect(cardTapped, isFalse);
        expect(mockCartRepo.addItemCallCount, 0);
        expect(wishlist.contains('prod-101'), isTrue);
        expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);

        // Tap heart again -> removes from wishlist
        await tester.tap(find.byKey(const Key('wishlist_toggle_prod-101')));
        await tester.pumpAndSettle();
        expect(wishlist.contains('prod-101'), isFalse);
        expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);

        // Open ProductDetailSheet and toggle from sheet
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: ProductDetailSheet(
                product: sampleProductA,
                cartNotifier: cartNotifier,
                wishlistNotifier: wishlist,
              ),
            ),
          ),
        );

        await tester.tap(
          find.byKey(const Key('detail_wishlist_toggle_prod-101')),
        );
        await tester.pumpAndSettle();
        expect(wishlist.contains('prod-101'), isTrue);
      },
    );

    testWidgets(
      'WishlistScreen renders empty state on empty list and updates across Market, Wishlist, and Account navigation',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final storage = InMemorySecureStorage();
        final wishlist = WishlistNotifier(secureStorage: storage);
        final storeRepo = MockStoreRepository();
        final productRepo = MockProductRepository();
        final cartRepo = MockCartRepository();
        final orderRepo = MockOrderRepository();
        final authRepo = MockAuthRepository()
          ..currentUser = const UserModel(
            id: 'usr-w-1',
            phoneNumber: '+966501234567',
            email: 'w@esouq.com',
            fullName: 'Layla',
            role: UserRole.customer,
            isActive: true,
          );

        final firstStore = storeRepo.defaultStores.first;
        productRepo.getProductsByStoreResult = Result.success([
          sampleProductA,
          sampleProductB,
        ]);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: CustomerShell(
              authRepository: authRepo,
              storeRepository: storeRepo,
              productRepository: productRepo,
              cartRepository: cartRepo,
              orderRepository: orderRepo,
              wishlistNotifier: wishlist,
              initialSelectedStore: firstStore,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Open Wishlist via Account tab while empty -> shows empty state
        await tester.tap(find.byKey(const Key('customer_nav_account')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('account_wishlist_tile')));
        await tester.pumpAndSettle();

        expect(find.byType(WishlistScreen), findsOneWidget);
        expect(find.byKey(const Key('wishlist_empty_state')), findsOneWidget);
        expect(find.text('Your Wishlist is Empty'), findsOneWidget);

        // Return using Browse Products button
        await tester.tap(find.byKey(const Key('wishlist_browse_button')));
        await tester.pumpAndSettle();

        // 2. Switch back to Market and save Product A
        await tester.tap(find.byKey(const Key('customer_nav_market')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('wishlist_toggle_prod-101')));
        await tester.pumpAndSettle();
        expect(wishlist.count, 1);

        // 3. Open Wishlist from Market overflow menu -> saved item appears
        await tester.tap(find.byKey(const Key('customer_market_overflow_menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('menu_wishlist')));
        await tester.pumpAndSettle();

        expect(find.byType(WishlistScreen), findsOneWidget);
        expect(find.text('1 saved'), findsOneWidget);
        expect(find.text('Organic Green Apples'), findsOneWidget);

        // 4. Remove from WishlistScreen -> empty state appears & Market card syncs
        await tester.tap(find.byKey(const Key('wishlist_toggle_prod-101')));
        await tester.pumpAndSettle();

        expect(wishlist.isEmpty, isTrue);
        expect(find.byKey(const Key('wishlist_empty_state')), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();

        // Market card heart is unselected again and Add to Cart still works
        final marketCard = find.byKey(const Key('product_card_prod-101'));
        expect(
          find.descendant(
            of: marketCard,
            matching: find.byIcon(Icons.favorite_border_rounded),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'WishlistScreen renders responsively on mobile & desktop without overflow',
      (tester) async {
        final wishlist = WishlistNotifier(
          initialItems: const [sampleProductA, sampleProductB],
        );

        for (final size in const [Size(360, 740), Size(1200, 800)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: WishlistScreen(wishlistNotifier: wishlist),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('Organic Green Apples'), findsOneWidget);
          expect(find.text('Fresh Olive Oil 500ml'), findsOneWidget);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'isolates wishlists across two customer accounts while preserving device theme preference',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final sharedStorage = InMemorySecureStorage();
        final themeController = ThemeController(secureStorage: sharedStorage);
        final transport = _AccountSwitchAuthTransport();
        final apiClient = DefaultApiClient(
          baseUrl: 'https://api.esouqstore.com',
          transport: transport,
          tokenProvider: () => sharedStorage.read(key: StorageKeys.authToken),
          secureStorage: sharedStorage,
        );
        final authRepo = AuthRepositoryImpl(
          apiClient: apiClient,
          secureStorage: sharedStorage,
        );

        final storeRepo = MockStoreRepository();
        final productRepo = MockProductRepository()
          ..getProductsByStoreResult = Result.success([
            sampleProductA,
            sampleProductB,
          ]);
        final cartRepo = MockCartRepository();
        final orderRepo = MockOrderRepository();
        final firstStore = storeRepo.defaultStores.first;

        Future<void> pumpShellForLoggedInUser() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          await tester.pumpWidget(
            ThemeScope(
              controller: themeController,
              child: ListenableBuilder(
                listenable: themeController,
                builder: (_, __) => MaterialApp(
                  theme: AppTheme.lightTheme,
                  darkTheme: AppTheme.darkTheme,
                  themeMode: themeController.themeMode,
                  routes: {
                    AppRoutes.login: (_) =>
                        const Scaffold(body: Text('Login Placeholder')),
                  },
                  home: CustomerShell(
                    authRepository: authRepo,
                    storeRepository: storeRepo,
                    productRepository: productRepo,
                    cartRepository: cartRepo,
                    orderRepository: orderRepo,
                    secureStorage: sharedStorage,
                    themeController: themeController,
                    initialSelectedStore: firstStore,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        // 1. Customer A logs in, saves Product A, and enables Dark Mode
        transport.nextUser = {
          'id': 'cust-alpha',
          'phone': '+966500000001',
          'email': 'alpha@esouq.com',
          'name': 'Customer Alpha',
          'role': 'CUSTOMER',
          'isActive': true,
        };
        await authRepo.verifyOtp(phone: '+966500000001', code: '111111');
        await pumpShellForLoggedInUser();

        await tester.tap(find.byKey(const Key('wishlist_toggle_prod-101')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('customer_nav_account')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('account_dark_mode_switch')),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('account_dark_mode_switch')));
        await tester.pumpAndSettle();
        expect(themeController.isDarkMode, isTrue);

        // Customer A signs out via Account screen
        final signOutBtnA = find.byKey(const Key('account_signout_button'));
        await tester.ensureVisible(signOutBtnA);
        await tester.pumpAndSettle();
        await tester.tap(signOutBtnA);
        await tester.pumpAndSettle();

        // Dark mode stays enabled at device level after logout
        expect(themeController.isDarkMode, isTrue);
        expect(await sharedStorage.read(key: StorageKeys.themeMode), 'dark');
        expect(await sharedStorage.read(key: StorageKeys.userId), isNull);

        // 2. Customer B logs into the same device -> sees empty wishlist, NOT Alpha's item
        transport.nextUser = {
          'id': 'cust-beta',
          'phone': '+966500000002',
          'email': 'beta@esouq.com',
          'name': 'Customer Beta',
          'role': 'CUSTOMER',
          'isActive': true,
        };
        await authRepo.verifyOtp(phone: '+966500000002', code: '222222');
        await pumpShellForLoggedInUser();

        // Theme remains dark for Customer B
        expect(
          Theme.of(tester.element(find.byType(CustomerShell))).brightness,
          Brightness.dark,
        );

        // Open Wishlist from Market menu -> must be empty
        await tester.tap(find.byKey(const Key('customer_market_overflow_menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('menu_wishlist')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('wishlist_empty_state')), findsOneWidget);
        expect(find.text('Organic Green Apples'), findsNothing);

        // Customer B saves Product B instead and logs out
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('wishlist_toggle_prod-102')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('customer_nav_account')));
        await tester.pumpAndSettle();
        final signOutBtnB = find.byKey(const Key('account_signout_button'));
        await tester.ensureVisible(signOutBtnB);
        await tester.pumpAndSettle();
        await tester.tap(signOutBtnB);
        await tester.pumpAndSettle();

        // 3. Customer A logs back in -> sees Product A only, NOT Beta's Product B
        transport.nextUser = {
          'id': 'cust-alpha',
          'phone': '+966500000001',
          'email': 'alpha@esouq.com',
          'name': 'Customer Alpha',
          'role': 'CUSTOMER',
          'isActive': true,
        };
        await authRepo.verifyOtp(phone: '+966500000001', code: '333333');
        await pumpShellForLoggedInUser();

        await tester.tap(find.byKey(const Key('customer_nav_account')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('account_wishlist_tile')));
        await tester.pumpAndSettle();

        expect(find.text('1 saved'), findsOneWidget);
        expect(find.text('Organic Green Apples'), findsOneWidget);
        expect(find.text('Fresh Olive Oil 500ml'), findsNothing);
      },
    );
  });
}

class _AccountSwitchAuthTransport implements HttpTransport {
  Map<String, dynamic> nextUser = const {};

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    if (uri.path == '/auth/otp/verify') {
      return HttpResponseData(
        statusCode: 200,
        body: jsonEncode({
          'accessToken': 'jwt_${nextUser['id']}',
          'refreshToken': 'ref_${nextUser['id']}',
          'user': nextUser,
          'isNew': false,
        }),
        headers: const {},
      );
    }
    if (uri.path == '/users/me') {
      return HttpResponseData(
        statusCode: 200,
        body: jsonEncode({'user': nextUser}),
        headers: const {},
      );
    }
    if (uri.path == '/auth/logout') {
      return const HttpResponseData(statusCode: 200, body: '{}', headers: {});
    }
    return const HttpResponseData(statusCode: 404, body: '{}', headers: {});
  }
}
