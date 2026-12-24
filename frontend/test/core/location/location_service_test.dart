import 'package:esouq/core/constants/storage_keys.dart';
import 'package:esouq/core/location/location_service.dart';
import 'package:esouq/core/storage/secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemorySecureStorage implements SecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<bool> containsKey({required String key}) async =>
      _store.containsKey(key);

  @override
  Future<void> delete({required String key}) async => _store.remove(key);

  @override
  Future<void> deleteAll() async => _store.clear();

  @override
  Future<String?> read({required String key}) async => _store[key];

  @override
  Future<void> write({required String key, required String value}) async {
    _store[key] = value;
  }
}

class _FakeLocationPlatformClient implements LocationPlatformClient {
  LocationPermissionState statusResult = LocationPermissionState.denied;
  LocationPermissionState requestResult = LocationPermissionState.granted;
  LocationCoordinates? coordsResult = const LocationCoordinates(
    latitude: 24.7136,
    longitude: 46.6753,
  );
  bool openSettingsResult = true;

  int requestCallCount = 0;
  int openSettingsCallCount = 0;

  @override
  Future<LocationCoordinates?> getCurrentCoordinates() async => coordsResult;

  @override
  Future<LocationPermissionState> getPermissionStatus() async => statusResult;

  @override
  Future<bool> openAppSettings() async {
    openSettingsCallCount++;
    return openSettingsResult;
  }

  @override
  Future<LocationPermissionState> requestPermission() async {
    requestCallCount++;
    statusResult = requestResult;
    return requestResult;
  }
}

void main() {
  group('LocationService', () {
    late _FakeLocationPlatformClient fakeClient;
    late _InMemorySecureStorage storage;
    late LocationService service;

    setUp(() {
      fakeClient = _FakeLocationPlatformClient();
      storage = _InMemorySecureStorage();
      service = LocationService(client: fakeClient, secureStorage: storage);
    });

    test('requests permission contextually and persists prompted flag', () async {
      final result = await service.requestPermission(userInitiated: true);

      expect(result, LocationPermissionState.granted);
      expect(fakeClient.requestCallCount, 1);
      expect(
        await storage.read(key: StorageKeys.locationPermissionPrompted),
        'true',
      );
    });

    test('does not re-prompt automatically after user already denied once', () async {
      fakeClient.statusResult = LocationPermissionState.denied;
      fakeClient.requestResult = LocationPermissionState.denied;

      final first = await service.requestPermission(userInitiated: true);
      expect(first, LocationPermissionState.denied);
      expect(fakeClient.requestCallCount, 1);

      // Non-user-initiated check returns permanentlyDenied without popping another dialog
      final secondAuto = await service.requestPermission(userInitiated: false);
      expect(secondAuto, LocationPermissionState.permanentlyDenied);
      expect(fakeClient.requestCallCount, 1);
    });

    test(
      'returns permanentlyDenied without prompting when OS marks permanentlyDenied',
      () async {
        fakeClient.statusResult = LocationPermissionState.permanentlyDenied;

        final result = await service.requestPermission(userInitiated: true);
        expect(result, LocationPermissionState.permanentlyDenied);
        expect(fakeClient.requestCallCount, 0);

        final opened = await service.openAppSettings();
        expect(opened, isTrue);
        expect(fakeClient.openSettingsCallCount, 1);
      },
    );

    test('fetches current coordinates and exposes getPermissionStatus', () async {
      fakeClient.statusResult = LocationPermissionState.granted;

      expect(await service.getPermissionStatus(), LocationPermissionState.granted);
      final coords = await service.getCurrentCoordinates();
      expect(coords?.latitude, closeTo(24.7136, 0.0001));
      expect(coords?.longitude, closeTo(46.6753, 0.0001));
    });
  });
}
