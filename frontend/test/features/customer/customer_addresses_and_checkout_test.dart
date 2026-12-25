import 'dart:convert';

import 'package:esouq/core/location/address_geocoding_service.dart';
import 'package:esouq/core/location/location_service.dart';
import 'package:esouq/core/network/api_client.dart';
import 'package:esouq/core/network/http_method.dart';
import 'package:esouq/core/network/http_transport.dart';
import 'package:esouq/core/theme/app_theme.dart';
import 'package:esouq/core/utils/result.dart';
import 'package:esouq/features/auth/domain/models/user_model.dart';
import 'package:esouq/features/auth/domain/models/user_role.dart';
import 'package:esouq/features/customer/cart/domain/cart_item_model.dart';
import 'package:esouq/features/customer/cart/domain/cart_model.dart';
import 'package:esouq/features/customer/data/repositories/customer_address_repository_impl.dart';
import 'package:esouq/features/customer/domain/models/customer_address_model.dart';
import 'package:esouq/features/customer/domain/repositories/customer_address_repository.dart';
import 'package:esouq/features/customer/presentation/screens/customer_account_screen.dart';
import 'package:esouq/features/customer/presentation/screens/customer_addresses_screen.dart';
import 'package:esouq/features/customer/presentation/widgets/checkout_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/mocks/mock_auth_repository.dart';
import 'mocks/mock_order_repository.dart';

class _MockAddressHttpTransport implements HttpTransport {
  int statusCode = 200;
  String responseBody = '[]';
  final List<({HttpMethod method, String path, String? body})> calls = [];

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    calls.add((method: method, path: uri.path, body: body));
    return HttpResponseData(
      statusCode: statusCode,
      body: responseBody,
      headers: const {},
    );
  }
}

class _FakeCustomerAddressRepository implements CustomerAddressRepository {
  List<CustomerAddressModel> items = [];
  int createCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;
  String? lastCreatedLabel;
  String? lastCreatedAddress;
  bool? lastCreatedIsDefault;
  String? lastUpdatedId;
  String? lastDeletedId;

  @override
  Future<Result<List<CustomerAddressModel>>> getAddresses() async {
    final sorted = [...items]
      ..sort((a, b) {
        if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
        return 0;
      });
    return Result.success(sorted);
  }

  @override
  Future<Result<CustomerAddressModel>> createAddress({
    required String label,
    required String address,
    bool isDefault = false,
  }) async {
    createCalls++;
    lastCreatedLabel = label;
    lastCreatedAddress = address;
    lastCreatedIsDefault = isDefault;
    final effectiveDefault = items.isEmpty ? true : isDefault;
    if (effectiveDefault) {
      items = items
          .map(
            (e) => CustomerAddressModel(
              id: e.id,
              userId: e.userId,
              label: e.label,
              address: e.address,
              isDefault: false,
            ),
          )
          .toList();
    }
    final created = CustomerAddressModel(
      id: 'addr-${items.length + 1}',
      label: label,
      address: address,
      isDefault: effectiveDefault,
    );
    items.add(created);
    return Result.success(created);
  }

  @override
  Future<Result<CustomerAddressModel>> updateAddress({
    required String addressId,
    String? label,
    String? address,
    bool? isDefault,
  }) async {
    updateCalls++;
    lastUpdatedId = addressId;
    if (isDefault == true) {
      items = items
          .map(
            (e) => CustomerAddressModel(
              id: e.id,
              userId: e.userId,
              label: e.label,
              address: e.address,
              isDefault: false,
            ),
          )
          .toList();
    }
    final idx = items.indexWhere((e) => e.id == addressId);
    final old = items[idx];
    final updated = CustomerAddressModel(
      id: old.id,
      userId: old.userId,
      label: label ?? old.label,
      address: address ?? old.address,
      isDefault: isDefault ?? old.isDefault,
    );
    items[idx] = updated;
    return Result.success(updated);
  }

  @override
  Future<Result<void>> deleteAddress(String addressId) async {
    deleteCalls++;
    lastDeletedId = addressId;
    items.removeWhere((e) => e.id == addressId);
    return Result.success(null);
  }
}

void main() {
  group('CustomerAddressRepositoryImpl', () {
    late _MockAddressHttpTransport transport;
    late CustomerAddressRepositoryImpl repo;

    setUp(() {
      transport = _MockAddressHttpTransport();
      repo = CustomerAddressRepositoryImpl(
        apiClient: DefaultApiClient(
          baseUrl: 'https://api.esouqstore.com',
          transport: transport,
          tokenProvider: () async => 'jwt-cust-1',
        ),
      );
    });

    test('getAddresses, createAddress, updateAddress, deleteAddress use /users/me/addresses endpoints', () async {
      transport.statusCode = 200;
      transport.responseBody = jsonEncode([
        {
          'id': 'addr-1',
          'userId': 'usr-1',
          'label': 'Home',
          'address': 'King Fahd Rd, Riyadh',
          'isDefault': true,
        },
      ]);

      final listRes = await repo.getAddresses();
      expect(listRes.isSuccess, isTrue);
      expect(listRes.dataOrNull?.single.label, 'Home');
      expect(transport.calls.last.method, HttpMethod.get);
      expect(transport.calls.last.path, '/users/me/addresses');

      transport.statusCode = 201;
      transport.responseBody = jsonEncode({
        'id': 'addr-2',
        'userId': 'usr-1',
        'label': 'Work',
        'address': 'Olaya Towers, Riyadh',
        'isDefault': false,
      });

      final createRes = await repo.createAddress(
        label: 'Work',
        address: 'Olaya Towers, Riyadh',
        isDefault: false,
      );
      expect(createRes.isSuccess, isTrue);
      expect(transport.calls.last.method, HttpMethod.post);
      expect(transport.calls.last.path, '/users/me/addresses');
      expect(jsonDecode(transport.calls.last.body!), {
        'label': 'Work',
        'address': 'Olaya Towers, Riyadh',
        'isDefault': false,
      });

      transport.statusCode = 200;
      transport.responseBody = jsonEncode({
        'id': 'addr-2',
        'userId': 'usr-1',
        'label': 'Other',
        'address': 'Updated Street',
        'isDefault': true,
      });

      final updateRes = await repo.updateAddress(
        addressId: 'addr-2',
        label: 'Other',
        address: 'Updated Street',
        isDefault: true,
      );
      expect(updateRes.isSuccess, isTrue);
      expect(transport.calls.last.method, HttpMethod.patch);
      expect(transport.calls.last.path, '/users/me/addresses/addr-2');

      transport.statusCode = 204;
      transport.responseBody = '';
      final delRes = await repo.deleteAddress('addr-2');
      expect(delRes.isSuccess, isTrue);
      expect(transport.calls.last.method, HttpMethod.delete);
      expect(transport.calls.last.path, '/users/me/addresses/addr-2');
    });
  });

  group('CustomerAddressesScreen & Account integration', () {
    testWidgets('navigates from Account My Addresses tile and manages add, edit, default, and delete', (
      tester,
    ) async {
      final addressRepo = _FakeCustomerAddressRepository();
      final authRepo = MockAuthRepository();
      const user = UserModel(
        id: 'usr-1',
        phoneNumber: '+966501234567',
        email: 'user@esouq.com',
        fullName: 'Omar',
        role: UserRole.customer,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: CustomerAccountScreen(
            authRepository: authRepo,
            addressRepository: addressRepo,
            initialUser: user,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('account_my_addresses_tile')));
      await tester.pumpAndSettle();

      expect(find.byType(CustomerAddressesScreen), findsOneWidget);
      expect(find.byKey(const Key('addresses_empty_state')), findsOneWidget);

      // Add Home address
      await tester.tap(find.byKey(const Key('empty_add_address_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('address_text_input')),
        'Villa 12, Al Malqa, Riyadh',
      );
      await tester.tap(find.byKey(const Key('address_save_button')));
      await tester.pumpAndSettle();

      expect(addressRepo.createCalls, 1);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Default'), findsOneWidget);
      expect(find.text('Villa 12, Al Malqa, Riyadh'), findsOneWidget);

      // Add Work address
      await tester.tap(find.byKey(const Key('add_address_fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('address_label_chip_Work')));
      await tester.enterText(
        find.byKey(const Key('address_text_input')),
        'Tower A, Olaya, Riyadh',
      );
      await tester.tap(find.byKey(const Key('address_save_button')));
      await tester.pumpAndSettle();

      expect(addressRepo.createCalls, 2);
      expect(find.text('Work'), findsOneWidget);

      // Edit Work -> Other
      await tester.tap(find.byKey(const Key('edit_address_addr-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('address_label_chip_Other')));
      await tester.enterText(
        find.byKey(const Key('address_text_input')),
        'Weekend House, Diriyah',
      );
      await tester.tap(find.byKey(const Key('address_save_button')));
      await tester.pumpAndSettle();

      expect(addressRepo.updateCalls, 1);
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Weekend House, Diriyah'), findsOneWidget);

      // Set Default on addr-2
      await tester.tap(find.byKey(const Key('set_default_address_addr-2')));
      await tester.pumpAndSettle();
      expect(addressRepo.updateCalls, 2);

      // Delete addr-1
      await tester.tap(find.byKey(const Key('delete_address_addr-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_delete_address_button')));
      await tester.pumpAndSettle();

      expect(addressRepo.deleteCalls, 1);
      expect(addressRepo.lastDeletedId, 'addr-1');
      expect(find.text('Villa 12, Al Malqa, Riyadh'), findsNothing);
      expect(find.text('Weekend House, Diriyah'), findsOneWidget);
    });
  });

  group('CheckoutBottomSheet with Saved Addresses', () {
    const sampleCart = CartModel(
      userId: 'usr-1',
      storeId: 'store-1',
      store: CartStoreRef(id: 'store-1', name: 'eSOuQ Olaya'),
      items: [
        CartItemModel(
          itemId: 'prod-1',
          name: 'Fresh Milk',
          price: 5.0,
          quantity: 1,
        ),
      ],
      subtotal: 5.0,
    );

    testWidgets('preselects default saved address and places order cleanly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final orderRepo = MockOrderRepository();
      final addressRepo = _FakeCustomerAddressRepository()
        ..items = [
          const CustomerAddressModel(
            id: 'addr-work',
            label: 'Work',
            address: 'Office 9, Tahlia, Jeddah',
            isDefault: false,
          ),
          const CustomerAddressModel(
            id: 'addr-home',
            label: 'Home',
            address: 'Building 4, Al Rawdah, Jeddah',
            isDefault: true,
          ),
        ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: CheckoutBottomSheet(
              cart: sampleCart,
              orderRepository: orderRepo,
              addressRepository: addressRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default address pre-fills text field without showing Save checkbox
      expect(find.text('Building 4, Al Rawdah, Jeddah'), findsOneWidget);
      expect(
        find.byKey(const Key('checkout_save_address_checkbox')),
        findsNothing,
      );

      // Select Work saved chip -> switches address
      await tester.tap(
        find.byKey(const Key('checkout_saved_address_chip_addr-work')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Office 9, Tahlia, Jeddah'), findsOneWidget);

      await tester.tap(find.byKey(const Key('checkout_place_order_button')));
      await tester.pumpAndSettle();

      expect(orderRepo.createOrderCallCount, 1);
      expect(orderRepo.lastDeliveryAddressParam, 'Office 9, Tahlia, Jeddah');
      expect(addressRepo.createCalls, 0);
    });

    testWidgets(
      'supports entering manual new address, checking Save this address with label, and persisting on order placement',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final orderRepo = MockOrderRepository();
        final addressRepo = _FakeCustomerAddressRepository()
          ..items = [
            const CustomerAddressModel(
              id: 'addr-home',
              label: 'Home',
              address: 'Building 4, Al Rawdah',
              isDefault: true,
            ),
          ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: CheckoutBottomSheet(
                cart: sampleCart,
                orderRepository: orderRepo,
                addressRepository: addressRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('checkout_new_address_chip')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('checkout_delivery_address_input')),
          'Airport Gate 2, Dammam',
        );
        await tester.tap(
          find.byKey(const Key('checkout_save_address_checkbox')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('checkout_save_label_Other')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('checkout_place_order_button')));
        await tester.pumpAndSettle();

        expect(orderRepo.createOrderCallCount, 1);
        expect(orderRepo.lastDeliveryAddressParam, 'Airport Gate 2, Dammam');
        expect(addressRepo.createCalls, 1);
        expect(addressRepo.lastCreatedLabel, 'Other');
        expect(addressRepo.lastCreatedAddress, 'Airport Gate 2, Dammam');
      },
    );

    testWidgets(
      'detects current location via geocoding, populates house/street/landmark, lets user edit, and saves under Home/Work/Other',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final orderRepo = MockOrderRepository();
        final addressRepo = _FakeCustomerAddressRepository();
        final fakeLocation = LocationService(
          client: _FakeAddressLocationClient(),
        );
        final fakeGeocoding = AddressGeocodingService(
          delegate: (_, __) async => const ReverseGeocodedAddress(
            houseOrBuilding: 'Building 14',
            street: 'Olaya St',
            areaOrCity: 'Al Olaya, Riyadh',
            landmark: 'Opposite Kingdom Centre',
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: CheckoutBottomSheet(
                cart: sampleCart,
                orderRepository: orderRepo,
                addressRepository: addressRepo,
                locationService: fakeLocation,
                geocodingService: fakeGeocoding,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('checkout_detect_location_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Building 14'), findsOneWidget);
        expect(find.text('Olaya St, Al Olaya, Riyadh'), findsOneWidget);
        expect(find.text('Opposite Kingdom Centre'), findsOneWidget);

        // User adds apartment/unit number
        await tester.enterText(
          find.byKey(const Key('checkout_address_building_input')),
          'Apt 3, Building 14',
        );
        await tester.tap(
          find.byKey(const Key('checkout_save_address_checkbox')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('checkout_save_label_Work')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('checkout_place_order_button')));
        await tester.pumpAndSettle();

        const expectedAddress =
            'Apt 3, Building 14, Olaya St, Al Olaya, Riyadh (Landmark: Opposite Kingdom Centre)';
        expect(orderRepo.createOrderCallCount, 1);
        expect(orderRepo.lastDeliveryAddressParam, equals(expectedAddress));
        expect(addressRepo.createCalls, 1);
        expect(addressRepo.lastCreatedLabel, 'Work');
        expect(addressRepo.lastCreatedAddress, expectedAddress);
      },
    );
  });
}

class _FakeAddressLocationClient implements LocationPlatformClient {
  @override
  Future<LocationCoordinates?> getCurrentCoordinates() async =>
      const LocationCoordinates(latitude: 24.7136, longitude: 46.6753);

  @override
  Future<LocationPermissionState> getPermissionStatus() async =>
      LocationPermissionState.granted;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<LocationPermissionState> requestPermission() async =>
      LocationPermissionState.granted;
}
