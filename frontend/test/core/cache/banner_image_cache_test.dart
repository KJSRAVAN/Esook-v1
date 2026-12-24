import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:esouq/core/cache/banner_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal valid 1x1 2-frame animated GIF89a.
final Uint8List _kAnimated2FrameGif = Uint8List.fromList([
  0x47, 0x49, 0x46, 0x38, 0x39, 0x61, // GIF89a
  0x01, 0x00, 0x01, 0x00, 0x80, 0x00, 0x00, // 1x1, GCT=2
  0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, // Black, White
  0x21, 0xF9, 0x04, 0x00, 0x0A, 0x00, 0x00, 0x00, // GCE 1
  0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, // Image 1
  0x02, 0x02, 0x44, 0x01, 0x00, // Data 1
  0x21, 0xF9, 0x04, 0x00, 0x0A, 0x00, 0x00, 0x00, // GCE 2
  0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, // Image 2
  0x02, 0x02, 0x4C, 0x01, 0x00, // Data 2
  0x3B, // Trailer
]);

void main() {
  group('BannerImageCache', () {
    late int fetchCount;
    late Uint8List bytesToReturn;

    setUp(() async {
      fetchCount = 0;
      bytesToReturn = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3, 4]);
      final probe = BannerImageCache();
      await probe.clearAll();
    });

    tearDown(() async {
      final probe = BannerImageCache();
      await probe.clearAll();
    });

    test(
      'caches downloaded image bytes in app-private cache and avoids repeat downloads',
      () async {
        final cache = BannerImageCache(
          fetcher: (uri) async {
            fetchCount++;
            return bytesToReturn;
          },
        );

        const url = 'https://cdn.esouqstore.com/banners/global-1.png';
        final first = await cache.getImageBytes(url, cacheVersion: '100');
        final second = await cache.getImageBytes(url, cacheVersion: '100');

        expect(first, equals(bytesToReturn));
        expect(second, equals(bytesToReturn));
        expect(fetchCount, 1);

        // Even a fresh cache instance reads from app-private disk cache without re-downloading.
        final freshMemoryCache = BannerImageCache(
          fetcher: (uri) async {
            fetchCount++;
            return bytesToReturn;
          },
        );
        final third = await freshMemoryCache.getImageBytes(
          url,
          cacheVersion: '100',
        );
        expect(third, equals(bytesToReturn));
        expect(fetchCount, 1);
      },
    );

    test(
      'deduplicates concurrent requests for the same banner URL and version',
      () async {
        final completer = Completer<Uint8List?>();
        final cache = BannerImageCache(
          fetcher: (uri) {
            fetchCount++;
            return completer.future;
          },
        );

        const url = 'https://cdn.esouqstore.com/banners/concurrent.png';
        final f1 = cache.getImageBytes(url, cacheVersion: 'v1');
        final f2 = cache.getImageBytes(url, cacheVersion: 'v1');

        completer.complete(bytesToReturn);
        final results = await Future.wait([f1, f2]);

        expect(results[0], equals(bytesToReturn));
        expect(results[1], equals(bytesToReturn));
        expect(fetchCount, 1);
      },
    );

    test(
      'cacheVersion change or invalidate forces fresh download without stale leftovers',
      () async {
        final cache = BannerImageCache(
          fetcher: (uri) async {
            fetchCount++;
            return Uint8List.fromList([fetchCount, 10, 20]);
          },
        );

        const url = 'https://cdn.esouqstore.com/banners/hero.webp';
        final v1 = await cache.getImageBytes(url, cacheVersion: '1');
        expect(v1, equals(Uint8List.fromList([1, 10, 20])));
        expect(fetchCount, 1);

        final v2 = await cache.getImageBytes(url, cacheVersion: '2');
        expect(v2, equals(Uint8List.fromList([2, 10, 20])));
        expect(fetchCount, 2);

        await cache.invalidate(url, cacheVersion: '2');
        final afterInvalidate = await cache.getImageBytes(
          url,
          cacheVersion: '2',
        );
        expect(afterInvalidate, equals(Uint8List.fromList([3, 10, 20])));
        expect(fetchCount, 3);
      },
    );

    test('returns null cleanly on invalid URLs or fetch failures', () async {
      final cache = BannerImageCache(
        fetcher: (uri) async => throw Exception('Network offline'),
      );

      expect(await cache.getImageBytes('not-a-url'), isNull);
      expect(await cache.getImageBytes('ftp://example.com/a.png'), isNull);
      expect(
        await cache.getImageBytes('https://cdn.esouqstore.com/fail.png'),
        isNull,
      );
    });

    test(
      'preserves multi-frame animated GIF bytes across memory & disk cache and supports sync memory hit',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final cache = BannerImageCache(
          fetcher: (uri) async {
            fetchCount++;
            return _kAnimated2FrameGif;
          },
        );

        const gifUrl = 'https://cdn.esouqstore.com/banners/animated.gif';
        expect(cache.getCachedMemoryBytes(gifUrl, cacheVersion: 'g1'), isNull);

        final cached = await cache.getImageBytes(gifUrl, cacheVersion: 'g1');
        expect(cached, equals(_kAnimated2FrameGif));
        expect(BannerImageCache.isGifBytes(cached!), isTrue);

        // Synchronous memory lookup returns immediately with full GIF bytes
        final syncHit = cache.getCachedMemoryBytes(gifUrl, cacheVersion: 'g1');
        expect(syncHit, equals(_kAnimated2FrameGif));

        // Verify disk-cached copy retains all GIF frames (not flattened to 1 frame)
        final freshCache = BannerImageCache(
          fetcher: (uri) async {
            fetchCount++;
            return _kAnimated2FrameGif;
          },
        );
        final diskHit = await freshCache.getImageBytes(
          gifUrl,
          cacheVersion: 'g1',
        );
        expect(diskHit, equals(_kAnimated2FrameGif));
        expect(fetchCount, 1);

        final codec = await ui.instantiateImageCodec(diskHit!);
        expect(codec.frameCount, 2);
        codec.dispose();
      },
    );
  });
}
