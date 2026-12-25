import 'package:esouq/core/error/failures.dart';
import 'package:esouq/core/location/location_service.dart';
import 'package:esouq/core/theme/app_theme.dart';
import 'package:esouq/core/utils/result.dart';
import 'package:esouq/features/customer/domain/models/store_model.dart';
import 'package:esouq/features/customer/presentation/widgets/store_card.dart';
import 'package:esouq/features/customer/presentation/widgets/store_selection_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../mocks/mock_store_repository.dart';

class _FakeLocationClient implements LocationPlatformClient {
  LocationPermissionState status = LocationPermissionState.denied;
  LocationPermissionState requestOutcome = LocationPermissionState.granted;
  LocationCoordinates? coords = const LocationCoordinates(
    latitude: 24.7136,
    longitude: 46.6753,
  );
  int requestCalls = 0;
  int openSettingsCalls = 0;
  Duration? coordsDelay;
  Object? coordsError;

  @override
  Future<LocationCoordinates?> getCurrentCoordinates() async {
    if (coordsDelay != null) {
      await Future<void>.delayed(coordsDelay!);
    }
    if (coordsError != null) {
      throw coordsError!;
    }
    return coords;
  }

  @override
  Future<LocationPermissionState> getPermissionStatus() async => status;

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<LocationPermissionState> requestPermission() async {
    requestCalls++;
    status = requestOutcome;
    return requestOutcome;
  }
}

void main() {
  late MockStoreRepository mockStoreRepo;

  setUp(() {
    mockStoreRepo = MockStoreRepository();
  });

  Widget buildWidget({
    StoreModel? currentSelectedStore,
    required ValueChanged<StoreModel> onStoreSelected,
    VoidCallback? onCancel,
    LocationService? locationService,
  }) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: StoreSelectionView(
          storeRepository: mockStoreRepo,
          currentSelectedStore: currentSelectedStore,
          onStoreSelected: onStoreSelected,
          onCancel: onCancel,
          locationService: locationService,
        ),
      ),
    );
  }

  group('StoreSelectionView', () {
    testWidgets('renders loading state initially and then lists stores', (
      tester,
    ) async {
      await tester.pumpWidget(buildWidget(onStoreSelected: (_) {}));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(StoreCard), findsNWidgets(2));
      expect(find.text('eSOuQ Olaya Flagship'), findsOneWidget);
      expect(find.text('eSOuQ Al Malqa Fresh'), findsOneWidget);
      expect(find.text('Riyadh - Olaya'), findsOneWidget);
      expect(find.text('Riyadh - Al Malqa'), findsOneWidget);
    });

    testWidgets('calls onStoreSelected when tapping a store', (tester) async {
      StoreModel? selected;
      await tester.pumpWidget(
        buildWidget(onStoreSelected: (s) => selected = s),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('eSOuQ Olaya Flagship'));
      await tester.pumpAndSettle();

      expect(selected, isNotNull);
      expect(selected!.id, equals('store-1'));
    });

    testWidgets('renders error view on failure and allows retry', (
      tester,
    ) async {
      mockStoreRepo.getStoresResult = Result.failure(
        const NetworkFailure(message: 'Connection failed'),
      );

      await tester.pumpWidget(buildWidget(onStoreSelected: (_) {}));
      await tester.pumpAndSettle();

      expect(find.text('Could Not Load Stores'), findsOneWidget);
      expect(find.text('Connection failed'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      // Now set success and tap Try Again
      mockStoreRepo.getStoresResult = Result.success(
        mockStoreRepo.defaultStores,
      );
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();

      expect(find.byType(StoreCard), findsNWidgets(2));
      expect(find.text('eSOuQ Olaya Flagship'), findsOneWidget);
    });

    testWidgets('renders empty view when no stores exist', (tester) async {
      mockStoreRepo.getStoresResult = Result.success([]);

      await tester.pumpWidget(buildWidget(onStoreSelected: (_) {}));
      await tester.pumpAndSettle();

      expect(find.text('No Active Stores Found'), findsOneWidget);
      expect(find.byType(StoreCard), findsNothing);
    });

    testWidgets(
      'tapping Nearby requests contextual location, calls getNearbyStores, and renders distanceKm',
      (tester) async {
        final fakeClient = _FakeLocationClient()
          ..status = LocationPermissionState.denied
          ..requestOutcome = LocationPermissionState.granted
          ..coords = const LocationCoordinates(
            latitude: 24.7136,
            longitude: 46.6753,
          );
        final locationService = LocationService(client: fakeClient);

        mockStoreRepo.getNearbyStoresResult = Result.success([
          const StoreModel(
            id: 'store-near',
            name: 'Fresh Mart Nearby',
            area: 'Riyadh - North',
            isActive: true,
            latitude: 24.72,
            longitude: 46.68,
            distanceKm: 2.4,
          ),
        ]);

        await tester.pumpWidget(
          buildWidget(onStoreSelected: (_) {}, locationService: locationService),
        );
        await tester.pumpAndSettle();

        expect(fakeClient.requestCalls, 0);
        expect(mockStoreRepo.getStoresCallCount, 1);

        await tester.tap(find.byKey(const Key('nearby_stores_button')));
        await tester.pumpAndSettle();

        expect(fakeClient.requestCalls, 1);
        expect(mockStoreRepo.getNearbyStoresCallCount, 1);
        expect(mockStoreRepo.lastNearbyLat, closeTo(24.7136, 0.0001));
        expect(mockStoreRepo.lastNearbyLng, closeTo(46.6753, 0.0001));
        expect(mockStoreRepo.lastNearbyRadiusKm, 10.0);
        expect(find.text('Fresh Mart Nearby'), findsOneWidget);
        expect(
          find.byKey(const Key('store_distance_badge_store-near')),
          findsOneWidget,
        );
        expect(find.text('2.4 km'), findsOneWidget);
      },
    );

    testWidgets(
      'falls back to regular stores when location denied and offers settings when permanently denied',
      (tester) async {
        final fakeClient = _FakeLocationClient()
          ..status = LocationPermissionState.permanentlyDenied;
        final locationService = LocationService(client: fakeClient);

        await tester.pumpWidget(
          buildWidget(onStoreSelected: (_) {}, locationService: locationService),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('nearby_stores_button')));
        await tester.pumpAndSettle();

        expect(fakeClient.requestCalls, 0);
        expect(mockStoreRepo.getNearbyStoresCallCount, 0);
        expect(mockStoreRepo.getStoresCallCount, greaterThanOrEqualTo(2));
        expect(
          find.byKey(const Key('nearby_location_notice')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('open_location_settings_button')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('open_location_settings_button')));
        await tester.pumpAndSettle();
        expect(fakeClient.openSettingsCalls, 1);

        // Simulate returning from OS Settings with permission granted
        fakeClient.status = LocationPermissionState.granted;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(mockStoreRepo.getNearbyStoresCallCount, 1);
      },
    );

    testWidgets(
      'stops loading after 6s timeout, ignores stale nearby response, and falls back to available supermarkets',
      (tester) async {
        final fakeClient = _FakeLocationClient()
          ..status = LocationPermissionState.granted
          ..requestOutcome = LocationPermissionState.granted
          ..coordsDelay = const Duration(milliseconds: 250);
        final locationService = LocationService(client: fakeClient);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: StoreSelectionView(
                storeRepository: mockStoreRepo,
                locationService: locationService,
                nearbyTimeout: const Duration(milliseconds: 80),
                onStoreSelected: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('nearby_stores_button')));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        // Wait past fakeClient.coordsDelay to confirm stale location doesn't hijack UI
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();

        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byKey(const Key('nearby_location_notice')), findsOneWidget);
        expect(
          find.textContaining('Location lookup timed out'),
          findsOneWidget,
        );
        expect(find.text('eSOuQ Olaya Flagship'), findsOneWidget);
      },
    );

    testWidgets(
      'handles empty nearby results with clear message and falls back to all available supermarkets',
      (tester) async {
        final fakeClient = _FakeLocationClient()
          ..status = LocationPermissionState.granted
          ..requestOutcome = LocationPermissionState.granted;
        final locationService = LocationService(client: fakeClient);
        mockStoreRepo.getNearbyStoresResult = Result.success(const []);

        await tester.pumpWidget(
          buildWidget(onStoreSelected: (_) {}, locationService: locationService),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('nearby_stores_button')));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('No nearby supermarkets found'),
          findsOneWidget,
        );
        expect(find.byType(StoreCard), findsNWidgets(2));
        expect(find.text('eSOuQ Olaya Flagship'), findsOneWidget);
      },
    );

    testWidgets(
      'distinguishes GPS disabled error from empty stores and falls back to all stores',
      (tester) async {
        final fakeClient = _FakeLocationClient()
          ..status = LocationPermissionState.granted
          ..requestOutcome = LocationPermissionState.granted
          ..coordsError = PlatformException(
            code: 'LOCATION_DISABLED',
            message: 'GPS disabled',
          );
        final locationService = LocationService(client: fakeClient);

        await tester.pumpWidget(
          buildWidget(onStoreSelected: (_) {}, locationService: locationService),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('nearby_stores_button')));
        await tester.pumpAndSettle();

        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          find.textContaining('GPS / location services are disabled'),
          findsOneWidget,
        );
        expect(find.textContaining('No nearby supermarkets'), findsNothing);
        expect(find.byType(StoreCard), findsNWidgets(2));
      },
    );
  });
}
