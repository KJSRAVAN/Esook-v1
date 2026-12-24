import 'package:esouq/core/constants/app_constants.dart';
import 'package:esouq/core/error/failures.dart';
import 'package:esouq/core/theme/app_theme.dart';
import 'package:esouq/core/utils/result.dart';
import 'package:esouq/features/customer/application/points_notifier.dart';
import 'package:esouq/features/customer/cart/application/cart_notifier.dart';
import 'package:esouq/features/customer/domain/models/store_model.dart';
import 'package:esouq/features/customer/domain/repositories/order_repository.dart';
import 'package:esouq/features/customer/presentation/screens/customer_market_screen.dart';
import 'package:esouq/features/customer/presentation/widgets/category_filter_bar.dart';
import 'package:esouq/features/customer/presentation/widgets/customer_points_badge.dart';
import 'package:esouq/features/customer/presentation/widgets/product_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../mocks/mock_cart_repository.dart';
import '../../mocks/mock_order_repository.dart';
import '../../mocks/mock_product_repository.dart';
import '../../mocks/mock_store_repository.dart';

void main() {
  late MockStoreRepository mockStoreRepo;
  late MockProductRepository mockProductRepo;
  late ValueNotifier<StoreModel?> selectedStoreNotifier;

  setUp(() {
    mockStoreRepo = MockStoreRepository();
    mockProductRepo = MockProductRepository();
    selectedStoreNotifier = ValueNotifier<StoreModel?>(null);
  });

  tearDown(() {
    selectedStoreNotifier.dispose();
  });

  Widget buildWidget({
    StoreModel? initialStore,
    CartNotifier? cartNotifier,
    PointsNotifier? pointsNotifier,
    VoidCallback? onViewCart,
  }) {
    if (initialStore != null) {
      selectedStoreNotifier.value = initialStore;
    }

    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: CustomerMarketScreen(
        storeRepository: mockStoreRepo,
        productRepository: mockProductRepo,
        selectedStoreNotifier: selectedStoreNotifier,
        cartNotifier: cartNotifier,
        pointsNotifier: pointsNotifier,
        onViewCart: onViewCart,
      ),
    );
  }

  group('CustomerMarketScreen', () {
    testWidgets('renders StoreSelectionView when no store is selected', (
      tester,
    ) async {
      await tester.pumpWidget(buildWidget(initialStore: null));
      await tester.pumpAndSettle();

      expect(find.text('Select Supermarket'), findsOneWidget);
      expect(find.text('eSOuQ Olaya Flagship'), findsOneWidget);
    });

    testWidgets('loads catalog and renders products when a store is selected', (
      tester,
    ) async {
      final store = mockStoreRepo.defaultStores.first;
      await tester.pumpWidget(buildWidget(initialStore: store));
      await tester.pumpAndSettle();

      expect(mockProductRepo.getProductsByStoreCallCount, equals(1));
      expect(mockProductRepo.lastStoreIdParam, equals(store.id));

      // Header shows store name and area
      expect(find.text('eSOuQ Olaya Flagship'), findsOneWidget);
      expect(find.text('Riyadh - Olaya'), findsOneWidget);

      // Search bar and category chips
      expect(find.byKey(const Key('market_search_text_field')), findsOneWidget);
      expect(find.byType(CategoryFilterBar), findsOneWidget);
      expect(find.byKey(const Key('category_chip_All')), findsOneWidget);
      expect(
        find.byKey(const Key('category_chip_Dairy & Eggs')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('category_chip_Fresh Produce')),
        findsOneWidget,
      );

      // Product cards
      expect(find.byType(ProductCard), findsNWidgets(3));
      expect(find.text('Fresh Whole Milk 1L'), findsOneWidget);
      expect(find.text('1.25 ${AppConstants.defaultCurrency}'), findsOneWidget);
      expect(find.text('+5 pts'), findsOneWidget);
      expect(find.text('Organic Bananas 1kg'), findsOneWidget);
      expect(find.text('0.85 ${AppConstants.defaultCurrency}'), findsOneWidget);
      expect(find.text('+2 pts'), findsOneWidget);
      expect(find.text('Greek Yogurt 500g'), findsOneWidget);
      expect(find.text('Unavailable'), findsOneWidget);
    });

    testWidgets('filters products locally by category chip', (tester) async {
      final store = mockStoreRepo.defaultStores.first;
      await tester.pumpWidget(buildWidget(initialStore: store));
      await tester.pumpAndSettle();

      expect(find.byType(ProductCard), findsNWidgets(3));

      // Tap Fresh Produce category
      await tester.tap(find.byKey(const Key('category_chip_Fresh Produce')));
      await tester.pumpAndSettle();

      expect(find.byType(ProductCard), findsOneWidget);
      expect(find.text('Organic Bananas 1kg'), findsOneWidget);
      expect(find.text('Fresh Whole Milk 1L'), findsNothing);

      // Tap All to restore
      await tester.tap(find.byKey(const Key('category_chip_All')));
      await tester.pumpAndSettle();

      expect(find.byType(ProductCard), findsNWidgets(3));
    });

    testWidgets('filters products locally by in-memory search query', (
      tester,
    ) async {
      final store = mockStoreRepo.defaultStores.first;
      await tester.pumpWidget(buildWidget(initialStore: store));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('market_search_text_field')),
        'Milk',
      );
      await tester.pumpAndSettle();

      expect(find.byType(ProductCard), findsOneWidget);
      expect(find.text('Fresh Whole Milk 1L'), findsOneWidget);
      expect(find.text('Organic Bananas 1kg'), findsNothing);
    });

    testWidgets('shows empty search result and allows clearing search', (
      tester,
    ) async {
      final store = mockStoreRepo.defaultStores.first;
      await tester.pumpWidget(buildWidget(initialStore: store));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('market_search_text_field')),
        'NonexistentProduct123',
      );
      await tester.pumpAndSettle();

      expect(find.byType(ProductCard), findsNothing);
      expect(find.text('No Matching Products'), findsOneWidget);

      await tester.tap(find.text('Clear Filters'));
      await tester.pumpAndSettle();

      expect(find.byType(ProductCard), findsNWidgets(3));
    });

    testWidgets('shows error state and retries on API failure', (tester) async {
      final store = mockStoreRepo.defaultStores.first;
      mockProductRepo.getProductsByStoreResult = Result.failure(
        const ServerFailure(message: 'Server error loading catalog'),
      );

      await tester.pumpWidget(buildWidget(initialStore: store));
      await tester.pumpAndSettle();

      expect(find.text('Could Not Load Products'), findsOneWidget);
      expect(find.text('Server error loading catalog'), findsOneWidget);
      expect(find.byKey(const Key('market_retry_button')), findsOneWidget);

      // Now set success and tap retry
      mockProductRepo.getProductsByStoreResult = Result.success(
        mockProductRepo.defaultProducts,
      );
      await tester.tap(find.byKey(const Key('market_retry_button')));
      await tester.pumpAndSettle();

      expect(find.byType(ProductCard), findsNWidgets(3));
    });

    testWidgets('shows empty store catalog message when store has 0 products', (
      tester,
    ) async {
      final store = mockStoreRepo.defaultStores.first;
      mockProductRepo.getProductsByStoreResult = Result.success([]);

      await tester.pumpWidget(buildWidget(initialStore: store));
      await tester.pumpAndSettle();

      expect(find.text('No Products in this Store'), findsOneWidget);
    });

    testWidgets('opens store switcher sheet when tapping store header', (
      tester,
    ) async {
      final store = mockStoreRepo.defaultStores.first;
      await tester.pumpWidget(buildWidget(initialStore: store));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('market_store_switcher_button')));
      await tester.pumpAndSettle();

      expect(find.text('Select Supermarket'), findsOneWidget);
      expect(find.text('eSOuQ Al Malqa Fresh'), findsOneWidget);

      // Select second store from sheet
      await tester.tap(find.text('eSOuQ Al Malqa Fresh'));
      await tester.pumpAndSettle();

      expect(selectedStoreNotifier.value?.name, equals('eSOuQ Al Malqa Fresh'));
      expect(find.text('eSOuQ Al Malqa Fresh'), findsOneWidget);
      expect(find.text('Riyadh - Al Malqa'), findsOneWidget);
    });

    testWidgets(
      'tapping ProductCard opens ProductDetailSheet and shows details',
      (tester) async {
        final store = mockStoreRepo.defaultStores.first;
        await tester.pumpWidget(buildWidget(initialStore: store));
        await tester.pumpAndSettle();

        // Tap on the first product card (Fresh Whole Milk 1L)
        await tester.tap(find.byKey(const Key('product_card_prod-1')));
        await tester.pumpAndSettle();

        // ProductDetailSheet is displayed
        expect(find.byKey(const Key('product_detail_sheet')), findsOneWidget);
        expect(find.text('Fresh Whole Milk 1L'), findsNWidgets(2)); // Card + sheet
        expect(find.text('In Stock'), findsOneWidget);

        // Close the sheet
        await tester.tap(find.byKey(const Key('detail_close_button')));
        await tester.pumpAndSettle();

        // Sheet dismissed, catalog intact
        expect(find.byKey(const Key('product_detail_sheet')), findsNothing);
        expect(find.byType(ProductCard), findsNWidgets(3));
      },
    );

    testWidgets(
      'allows adding available product to cart from opened ProductDetailSheet',
      (tester) async {
        final store = mockStoreRepo.defaultStores.first;
        final mockCartRepo = MockCartRepository();
        mockCartRepo.cartToReturn = mockCartRepo.defaultCart.copyWith(items: []);
        final cartNotifier = CartNotifier(cartRepository: mockCartRepo);
        await cartNotifier.loadForStore(store.id);

        await tester.pumpWidget(
          buildWidget(initialStore: store, cartNotifier: cartNotifier),
        );
        await tester.pumpAndSettle();

        // Tap on Fresh Whole Milk card
        await tester.tap(find.byKey(const Key('product_card_prod-1')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('product_detail_sheet')), findsOneWidget);
        expect(
          find.byKey(const Key('detail_add_to_cart_button')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('detail_add_to_cart_button')));
        await tester.pumpAndSettle();

        expect(mockCartRepo.addItemCallCount, equals(1));
        expect(mockCartRepo.lastProductIdParam, equals('prod-1'));
      },
    );

    testWidgets('renders persistent bottom cart bar when cart has items, and triggers onViewCart on tap', (
      tester,
    ) async {
      final store = mockStoreRepo.defaultStores.first;
      final mockCartRepo = MockCartRepository();
      final cartNotifier = CartNotifier(cartRepository: mockCartRepo);
      await cartNotifier.loadForStore(store.id);

      bool viewCartCalled = false;
      await tester.pumpWidget(
        buildWidget(
          initialStore: store,
          cartNotifier: cartNotifier,
          onViewCart: () {
            viewCartCalled = true;
          },
        ),
      );
      await tester.pumpAndSettle();

      // Initially cart has 3 items in defaultCart
      expect(find.byKey(const Key('market_persistent_cart_bar')), findsOneWidget);
      expect(find.textContaining('in cart'), findsOneWidget);
      expect(find.byKey(const Key('market_view_cart_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('market_view_cart_button')));
      await tester.pumpAndSettle();
      expect(viewCartCalled, isTrue);
    });

    testWidgets('hides persistent bottom cart bar when cart is empty', (
      tester,
    ) async {
      final store = mockStoreRepo.defaultStores.first;
      final mockCartRepo = MockCartRepository();
      mockCartRepo.cartToReturn = mockCartRepo.defaultCart.copyWith(items: []);
      final cartNotifier = CartNotifier(cartRepository: mockCartRepo);
      await cartNotifier.loadForStore(store.id);

      await tester.pumpWidget(
        buildWidget(initialStore: store, cartNotifier: cartNotifier),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('market_persistent_cart_bar')), findsNothing);
    });

    testWidgets('displays CustomerPointsBadge in market header when store is selected', (
      tester,
    ) async {
      final store = mockStoreRepo.defaultStores.first;
      final mockOrderRepo = MockOrderRepository();
      final pointsNotifier = PointsNotifier(
        orderRepository: mockOrderRepo,
        initialPointsInfo: const CustomerPointsInfo(
          isEnabled: true,
          balance: 320,
        ),
      );

      await tester.pumpWidget(
        buildWidget(
          initialStore: store,
          pointsNotifier: pointsNotifier,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CustomerPointsBadge), findsOneWidget);
      expect(find.byKey(const Key('customer_points_badge')), findsOneWidget);
      expect(find.text('320 pts'), findsOneWidget);

      pointsNotifier.dispose();
    });

    testWidgets('displays CustomerPointsBadge in market header when no store is selected', (
      tester,
    ) async {
      final mockOrderRepo = MockOrderRepository();
      final pointsNotifier = PointsNotifier(
        orderRepository: mockOrderRepo,
        initialPointsInfo: const CustomerPointsInfo(
          isEnabled: true,
          balance: 140,
        ),
      );

      await tester.pumpWidget(
        buildWidget(
          initialStore: null,
          pointsNotifier: pointsNotifier,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CustomerPointsBadge), findsOneWidget);
      expect(find.byKey(const Key('customer_points_badge')), findsOneWidget);
      expect(find.text('140 pts'), findsOneWidget);

      pointsNotifier.dispose();
    });

    testWidgets(
      'uses responsive grid columns (4 desktop, 3 tablet, 2 mobile) with compact card heights',
      (tester) async {
        final store = mockStoreRepo.defaultStores.first;

        Future<SliverGridDelegateWithFixedCrossAxisCount> pumpWithWidth(
          double width,
        ) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(buildWidget(initialStore: store));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final gridView = tester.widget<GridView>(find.byType(GridView));
          return gridView.gridDelegate
              as SliverGridDelegateWithFixedCrossAxisCount;
        }

        final desktopDelegate = await pumpWithWidth(1200);
        expect(desktopDelegate.crossAxisCount, equals(4));
        expect(desktopDelegate.mainAxisExtent, equals(232.0));

        final tabletDelegate = await pumpWithWidth(720);
        expect(tabletDelegate.crossAxisCount, equals(3));
        expect(tabletDelegate.mainAxisExtent, equals(236.0));

        final mobileDelegate = await pumpWithWidth(390);
        expect(mobileDelegate.crossAxisCount, equals(2));
        expect(mobileDelegate.mainAxisExtent, equals(242.0));
      },
    );
  });
}
