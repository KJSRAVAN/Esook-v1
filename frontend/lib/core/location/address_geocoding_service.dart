import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Structured address fields extracted by reverse geocoding coordinates.
class ReverseGeocodedAddress {
  final String? houseOrBuilding;
  final String? street;
  final String? areaOrCity;
  final String? landmark;

  const ReverseGeocodedAddress({
    this.houseOrBuilding,
    this.street,
    this.areaOrCity,
    this.landmark,
  });

  String get streetAndArea {
    return [
      if (street != null && street!.trim().isNotEmpty) street!.trim(),
      if (areaOrCity != null && areaOrCity!.trim().isNotEmpty)
        areaOrCity!.trim(),
    ].join(', ');
  }

  bool get hasUsableText =>
      (houseOrBuilding ?? '').trim().isNotEmpty ||
      (street ?? '').trim().isNotEmpty ||
      (areaOrCity ?? '').trim().isNotEmpty ||
      (landmark ?? '').trim().isNotEmpty;
}

typedef ReverseGeocodeDelegate =
    Future<ReverseGeocodedAddress?> Function(double lat, double lng);

/// Resolves device latitude/longitude into structured delivery address fields
/// using native platform geocoding when available.
class AddressGeocodingService {
  static const MethodChannel _channel = MethodChannel(
    'com.esouq.esouq/permissions',
  );

  final ReverseGeocodeDelegate? _delegate;

  const AddressGeocodingService({ReverseGeocodeDelegate? delegate})
    : _delegate = delegate;

  Future<ReverseGeocodedAddress?> reverseGeocode(
    double latitude,
    double longitude,
  ) async {
    if (_delegate != null) {
      try {
        return await _delegate(latitude, longitude);
      } catch (_) {
        return null;
      }
    }

    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'reverseGeocode',
        {'lat': latitude, 'lng': longitude},
      );
      if (raw == null) return null;

      final parsed = ReverseGeocodedAddress(
        houseOrBuilding: raw['houseOrBuilding']?.toString().trim(),
        street: raw['street']?.toString().trim(),
        areaOrCity: raw['areaOrCity']?.toString().trim(),
        landmark: raw['landmark']?.toString().trim(),
      );
      return parsed.hasUsableText ? parsed : null;
    } catch (_) {
      return null;
    }
  }
}
