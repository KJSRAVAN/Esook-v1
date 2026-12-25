// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;

Future<({double lat, double lng})?> getBrowserPositionImpl() async {
  try {
    final pos = await html.window.navigator.geolocation.getCurrentPosition(
      enableHighAccuracy: false,
      timeout: const Duration(milliseconds: 5500),
    );
    final coords = pos.coords;
    if (coords == null) return null;
    final lat = coords.latitude?.toDouble();
    final lng = coords.longitude?.toDouble();
    if (lat == null || lng == null) return null;
    return (lat: lat, lng: lng);
  } catch (_) {
    return null;
  }
}

Future<String?> getBrowserLocationPermissionImpl() async {
  try {
    final permissions = html.window.navigator.permissions;
    if (permissions == null) return null;
    final status = await permissions.query({'name': 'geolocation'});
    return status.state;
  } catch (_) {
    return null;
  }
}

bool openBrowserUrlImpl(String url) {
  try {
    html.window.open(url, '_blank');
    return true;
  } catch (_) {
    return false;
  }
}
