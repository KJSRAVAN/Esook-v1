import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../constants/storage_keys.dart';
import '../storage/secure_storage.dart';
import 'location_web_stub.dart'
    if (dart.library.html) 'location_web_impl.dart';

/// Foreground-only location permission state.
enum LocationPermissionState {
  granted,
  denied,
  permanentlyDenied,
  unavailable,
}

/// Outcome of attempting to obtain the device's current coordinates.
enum LocationLookupStatus {
  success,
  disabled,
  timedOut,
  permissionDenied,
  unavailable,
}

/// Simple latitude/longitude pair returned on contextual location lookup.
class LocationCoordinates {
  final double latitude;
  final double longitude;

  const LocationCoordinates({
    required this.latitude,
    required this.longitude,
  });
}

/// Structured result of a coordinate lookup distinguishing disabled GPS,
/// timeouts, permission issues, and unavailable hardware/services.
class LocationLookupResult {
  final LocationLookupStatus status;
  final LocationCoordinates? coordinates;
  final String? message;

  const LocationLookupResult({
    required this.status,
    this.coordinates,
    this.message,
  });

  bool get isSuccess =>
      status == LocationLookupStatus.success && coordinates != null;
}

/// Abstraction over platform location permissions and coordinate retrieval.
abstract interface class LocationPlatformClient {
  Future<LocationPermissionState> getPermissionStatus();
  Future<LocationPermissionState> requestPermission();
  Future<LocationCoordinates?> getCurrentCoordinates();
  Future<bool> openAppSettings();
}

/// Default Android + Web implementation of [LocationPlatformClient].
class NativeLocationPlatformClient implements LocationPlatformClient {
  static const MethodChannel _channel = MethodChannel(
    'com.esouq.esouq/permissions',
  );

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  LocationPermissionState _parseState(String? raw) {
    switch (raw) {
      case 'granted':
        return LocationPermissionState.granted;
      case 'permanentlyDenied':
        return LocationPermissionState.permanentlyDenied;
      case 'denied':
        return LocationPermissionState.denied;
      default:
        return LocationPermissionState.unavailable;
    }
  }

  @override
  Future<LocationPermissionState> getPermissionStatus() async {
    if (_isAndroid) {
      try {
        final raw = await _channel.invokeMethod<String>(
          'getLocationPermissionStatus',
        );
        return _parseState(raw);
      } catch (_) {
        return LocationPermissionState.unavailable;
      }
    }

    if (kIsWeb) {
      final state = await getBrowserLocationPermissionImpl();
      if (state == 'granted') return LocationPermissionState.granted;
      if (state == 'denied') return LocationPermissionState.permanentlyDenied;
      return LocationPermissionState.denied;
    }

    return LocationPermissionState.unavailable;
  }

  @override
  Future<LocationPermissionState> requestPermission() async {
    if (_isAndroid) {
      try {
        final raw = await _channel.invokeMethod<String>(
          'requestLocationPermission',
        );
        return _parseState(raw);
      } catch (_) {
        return LocationPermissionState.unavailable;
      }
    }

    if (kIsWeb) {
      final coords = await getBrowserPositionImpl();
      if (coords != null) return LocationPermissionState.granted;
      final state = await getBrowserLocationPermissionImpl();
      if (state == 'denied') return LocationPermissionState.permanentlyDenied;
      return LocationPermissionState.denied;
    }

    return LocationPermissionState.unavailable;
  }

  @override
  Future<LocationCoordinates?> getCurrentCoordinates() async {
    if (_isAndroid) {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getCurrentLocation',
      );
      final lat = (raw?['lat'] as num?)?.toDouble();
      final lng = (raw?['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) return null;
      return LocationCoordinates(latitude: lat, longitude: lng);
    }

    if (kIsWeb) {
      final pos = await getBrowserPositionImpl();
      if (pos == null) return null;
      return LocationCoordinates(latitude: pos.lat, longitude: pos.lng);
    }

    return null;
  }

  @override
  Future<bool> openAppSettings() async {
    if (_isAndroid) {
      try {
        final opened = await _channel.invokeMethod<bool>('openAppSettings');
        return opened ?? false;
      } catch (_) {
        return false;
      }
    }
    return false;
  }
}

/// Coordinates contextual foreground-only location permission and coordinates.
///
/// Never prompts at startup and avoids repeated prompts if previously denied.
class LocationService {
  final LocationPlatformClient _client;
  final SecureStorage? _secureStorage;

  LocationService({
    LocationPlatformClient? client,
    SecureStorage? secureStorage,
  }) : _client = client ?? NativeLocationPlatformClient(),
       _secureStorage = secureStorage;

  Future<LocationPermissionState> getPermissionStatus() async {
    var status = await _client.getPermissionStatus();
    if (status == LocationPermissionState.denied && await _wasPrompted()) {
      final isAndroid =
          !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
      if (!isAndroid || _client is! NativeLocationPlatformClient) {
        status = LocationPermissionState.permanentlyDenied;
      }
    }
    return status;
  }

  Future<LocationPermissionState> requestPermission({
    bool userInitiated = false,
  }) async {
    final current = await _client.getPermissionStatus();
    if (current == LocationPermissionState.granted ||
        current == LocationPermissionState.permanentlyDenied ||
        current == LocationPermissionState.unavailable) {
      return current;
    }

    final prompted = await _wasPrompted();
    if (prompted && !userInitiated) {
      return LocationPermissionState.permanentlyDenied;
    }

    final result = await _client.requestPermission();
    await _markPrompted();
    if (result == LocationPermissionState.denied && prompted) {
      return LocationPermissionState.permanentlyDenied;
    }
    return result;
  }

  Future<LocationCoordinates?> getCurrentCoordinates() async {
    final detailed = await getCurrentCoordinatesWithStatus();
    return detailed.coordinates;
  }

  Future<LocationLookupResult> getCurrentCoordinatesWithStatus({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    try {
      final coords = await _client.getCurrentCoordinates().timeout(timeout);
      if (coords == null) {
        return const LocationLookupResult(
          status: LocationLookupStatus.unavailable,
          message: 'Unable to determine your current location.',
        );
      }
      return LocationLookupResult(
        status: LocationLookupStatus.success,
        coordinates: coords,
      );
    } on TimeoutException {
      return const LocationLookupResult(
        status: LocationLookupStatus.timedOut,
        message: 'Location lookup timed out.',
      );
    } on PlatformException catch (e) {
      switch (e.code) {
        case 'LOCATION_DISABLED':
          return LocationLookupResult(
            status: LocationLookupStatus.disabled,
            message:
                e.message ?? 'Device GPS / location services are disabled.',
          );
        case 'TIMEOUT':
          return LocationLookupResult(
            status: LocationLookupStatus.timedOut,
            message: e.message ?? 'Timed out obtaining device location.',
          );
        case 'PERMISSION_DENIED':
          return LocationLookupResult(
            status: LocationLookupStatus.permissionDenied,
            message: e.message ?? 'Location permission is not granted.',
          );
        default:
          return LocationLookupResult(
            status: LocationLookupStatus.unavailable,
            message: e.message ?? 'Location service is unavailable.',
          );
      }
    } catch (_) {
      return const LocationLookupResult(
        status: LocationLookupStatus.unavailable,
        message: 'Unable to read your current location.',
      );
    }
  }

  Future<bool> openAppSettings() => _client.openAppSettings();

  Future<bool> _wasPrompted() async {
    try {
      return await _secureStorage?.read(
            key: StorageKeys.locationPermissionPrompted,
          ) ==
          'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> _markPrompted() async {
    try {
      await _secureStorage?.write(
        key: StorageKeys.locationPermissionPrompted,
        value: 'true',
      );
    } catch (_) {}
  }
}
