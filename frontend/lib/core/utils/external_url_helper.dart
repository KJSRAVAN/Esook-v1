import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../location/location_web_stub.dart'
    if (dart.library.html) '../location/location_web_impl.dart';

/// Validates and opens external HTTP/HTTPS URLs safely without extra plugins.
abstract final class ExternalUrlHelper {
  static const MethodChannel _platformChannel = MethodChannel(
    'com.esouq.esouq/platform',
  );

  @visibleForTesting
  static Future<bool> Function(String url)? openUrlOverride;

  /// Returns true only for well-formed `http` or `https` URLs with a non-empty host.
  static bool isSafeHttpUrl(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return false;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    return (scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty;
  }

  /// Opens [rawUrl] externally if it is a safe HTTP/HTTPS link.
  static Future<bool> openSafeUrl(String? rawUrl) async {
    if (!isSafeHttpUrl(rawUrl)) return false;
    final cleanUrl = rawUrl!.trim();

    if (openUrlOverride != null) {
      return openUrlOverride!(cleanUrl);
    }

    if (kIsWeb) {
      return openBrowserUrlImpl(cleanUrl);
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final opened = await _platformChannel.invokeMethod<bool>(
          'openExternalUrl',
          {'url': cleanUrl},
        );
        return opened ?? false;
      } catch (_) {
        return false;
      }
    }

    return false;
  }
}
