import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'banner_cache_disk_stub.dart'
    if (dart.library.io) 'banner_cache_disk_io.dart';

typedef BannerBytesFetcher = Future<Uint8List?> Function(Uri uri);

/// App-private memory + disk image cache for global and per-store banners.
///
/// - Deduplicates concurrent network fetches across rebuilds/navigation.
/// - Keys entries by normalized URL + optional [cacheVersion] (e.g. `updatedAt`)
///   so updated banners never serve stale images.
/// - Enforces TTL expiration and evicts entries when invalidated or expired.
/// - Writes only to app-private cache storage without requiring storage permissions.
class BannerImageCache {
  static BannerImageCache instance = BannerImageCache();

  final Duration ttl;
  final int maxMemoryEntries;
  final bool enableDiskCache;
  final BannerBytesFetcher _fetcher;

  final LinkedHashMap<String, _MemoryCacheEntry> _memoryCache =
      LinkedHashMap<String, _MemoryCacheEntry>();
  final Map<String, Future<Uint8List?>> _inFlight = {};

  BannerImageCache({
    this.ttl = const Duration(hours: 24),
    this.maxMemoryEntries = 24,
    this.enableDiskCache = true,
    BannerBytesFetcher? fetcher,
  }) : _fetcher = fetcher ?? _defaultHttpFetch;

  static Future<Uint8List?> _defaultHttpFetch(Uri uri) async {
    final response = await http
        .get(uri)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return null;
    }
    if (response.bodyBytes.isEmpty) {
      return null;
    }
    return response.bodyBytes;
  }

  /// Generates a stable filesystem-safe key combining [url] and [cacheVersion].
  ///
  /// Uses two independent 32-bit hashes (FNV-1a + DJB2) with JavaScript-safe
  /// integer arithmetic so keys are identical and collision-resistant on both
  /// native VM (Android/iOS) and Flutter Web (`dart2js`).
  static String buildCacheKey(String url, {String? cacheVersion}) {
    final raw = cacheVersion != null && cacheVersion.isNotEmpty
        ? '$url#v=$cacheVersion'
        : url;
    var h1 = 0x811c9dc5; // FNV-1a 32-bit offset basis
    var h2 = 5381; // DJB2 32-bit seed
    for (final byte in utf8.encode(raw)) {
      h1 ^= byte;
      // Multiply by 0x01000193 (16777619) safely within JS 53-bit precision
      final h1Low = (h1 & 0xffff) * 0x01000193;
      final h1High = ((h1 >>> 16) * 0x01000193) << 16;
      h1 = (h1Low + h1High) & 0xffffffff;

      h2 = (((h2 << 5) + h2) ^ byte) & 0xffffffff;
    }
    return 'img_${h1.toRadixString(16).padLeft(8, '0')}_${h2.toRadixString(16).padLeft(8, '0')}_${raw.length}';
  }

  /// Returns true when raw [bytes] carry a `GIF87a` or `GIF89a` header.
  static bool isGifBytes(Uint8List bytes) {
    if (bytes.length < 6) return false;
    return bytes[0] == 0x47 && // G
        bytes[1] == 0x49 && // I
        bytes[2] == 0x46 && // F
        bytes[3] == 0x38 && // 8
        (bytes[4] == 0x37 || bytes[4] == 0x39) && // 7 or 9
        bytes[5] == 0x61; // a
  }

  /// Synchronously returns non-expired bytes from the in-memory LRU cache if present.
  ///
  /// Returning raw encoded bytes (including multi-frame GIF files) lets widgets
  /// render immediately without an async waiting frame or spinner flash.
  Uint8List? getCachedMemoryBytes(String imageUrl, {String? cacheVersion}) {
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) return null;
    final key = buildCacheKey(trimmed, cacheVersion: cacheVersion);
    final memEntry = _memoryCache.remove(key);
    if (memEntry == null) return null;
    if (DateTime.now().difference(memEntry.cachedAt) > ttl) {
      return null;
    }
    _memoryCache[key] = memEntry;
    return memEntry.bytes;
  }

  /// Retrieves cached or freshly downloaded bytes for [imageUrl].
  Future<Uint8List?> getImageBytes(
    String imageUrl, {
    String? cacheVersion,
  }) async {
    final trimmed = imageUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return null;
    }

    final key = buildCacheKey(trimmed, cacheVersion: cacheVersion);

    // 1. In-memory LRU hit (check TTL)
    final memEntry = _memoryCache.remove(key);
    if (memEntry != null) {
      if (DateTime.now().difference(memEntry.cachedAt) <= ttl) {
        _memoryCache[key] = memEntry;
        return memEntry.bytes;
      } else if (enableDiskCache) {
        await deleteCachedBannerKeyImpl(key);
      }
    }

    // 2. Deduplicate concurrent fetches
    final existingFuture = _inFlight[key];
    if (existingFuture != null) {
      return existingFuture;
    }

    final future = _loadOrDownload(key, uri);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    }
  }

  Future<Uint8List?> _loadOrDownload(String key, Uri uri) async {
    // 2a. App-private disk cache check
    if (enableDiskCache) {
      final diskBytes = await readCachedBannerBytesImpl(key, ttl);
      if (diskBytes != null && diskBytes.isNotEmpty) {
        _putInMemory(key, diskBytes);
        return diskBytes;
      }
    }

    // 2b. Network download
    try {
      final fetched = await _fetcher(uri);
      if (fetched == null || fetched.isEmpty) {
        return null;
      }
      _putInMemory(key, fetched);
      if (enableDiskCache) {
        await writeCachedBannerBytesImpl(key, fetched);
      }
      return fetched;
    } catch (_) {
      return null;
    }
  }

  void _putInMemory(String key, Uint8List bytes) {
    _memoryCache.remove(key);
    if (_memoryCache.length >= maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
    _memoryCache[key] = _MemoryCacheEntry(
      bytes: bytes,
      cachedAt: DateTime.now(),
    );
  }

  /// Invalidates cached entries matching [imageUrl] (both unversioned and matching [cacheVersion]).
  Future<void> invalidate(String imageUrl, {String? cacheVersion}) async {
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) return;

    final keysToRemove = <String>{
      buildCacheKey(trimmed),
      if (cacheVersion != null && cacheVersion.isNotEmpty)
        buildCacheKey(trimmed, cacheVersion: cacheVersion),
    };
    for (final key in keysToRemove) {
      _memoryCache.remove(key);
      if (enableDiskCache) {
        await deleteCachedBannerKeyImpl(key);
      }
    }
  }

  /// Clears all cached banner entries from memory and app-private disk cache.
  Future<void> clearAll() async {
    _memoryCache.clear();
    if (enableDiskCache) {
      await clearCachedBannersImpl();
    }
  }
}

class _MemoryCacheEntry {
  final Uint8List bytes;
  final DateTime cachedAt;

  const _MemoryCacheEntry({required this.bytes, required this.cachedAt});
}
