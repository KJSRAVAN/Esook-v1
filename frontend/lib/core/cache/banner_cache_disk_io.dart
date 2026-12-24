import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const MethodChannel _platformChannel = MethodChannel('com.esouq.esouq/platform');
const String _cacheSubdir = 'esouq_banners';

String? _resolvedDirPath;

Future<Directory?> _resolveAppPrivateCacheDir() async {
  if (_resolvedDirPath != null) {
    final existing = Directory(_resolvedDirPath!);
    if (!await existing.exists()) {
      await existing.create(recursive: true);
    }
    return existing;
  }

  String? basePath;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      basePath = await _platformChannel.invokeMethod<String>('getAppCacheDir');
    } catch (_) {
      basePath = null;
    }
  }
  basePath ??= Directory.systemTemp.path;

  final dir = Directory('$basePath${Platform.pathSeparator}$_cacheSubdir');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  _resolvedDirPath = dir.path;
  return dir;
}

Future<Uint8List?> readCachedBannerBytesImpl(String key, Duration ttl) async {
  try {
    final dir = await _resolveAppPrivateCacheDir();
    if (dir == null) return null;

    final dataFile = File('${dir.path}${Platform.pathSeparator}$key.bin');
    final metaFile = File('${dir.path}${Platform.pathSeparator}$key.meta');
    if (!await dataFile.exists() || !await metaFile.exists()) {
      return null;
    }

    final savedMs = int.tryParse((await metaFile.readAsString()).trim());
    if (savedMs == null) {
      await deleteCachedBannerKeyImpl(key);
      return null;
    }

    final age = DateTime.now().millisecondsSinceEpoch - savedMs;
    if (age < 0 || age > ttl.inMilliseconds) {
      await deleteCachedBannerKeyImpl(key);
      return null;
    }

    final bytes = await dataFile.readAsBytes();
    if (bytes.isEmpty) {
      await deleteCachedBannerKeyImpl(key);
      return null;
    }
    return bytes;
  } catch (_) {
    return null;
  }
}

Future<void> writeCachedBannerBytesImpl(String key, Uint8List bytes) async {
  try {
    final dir = await _resolveAppPrivateCacheDir();
    if (dir == null) return;

    final dataFile = File('${dir.path}${Platform.pathSeparator}$key.bin');
    final metaFile = File('${dir.path}${Platform.pathSeparator}$key.meta');
    await dataFile.writeAsBytes(bytes, flush: true);
    await metaFile.writeAsString(
      DateTime.now().millisecondsSinceEpoch.toString(),
      flush: true,
    );
  } catch (_) {}
}

Future<void> deleteCachedBannerKeyImpl(String key) async {
  try {
    final dir = await _resolveAppPrivateCacheDir();
    if (dir == null) return;
    final dataFile = File('${dir.path}${Platform.pathSeparator}$key.bin');
    final metaFile = File('${dir.path}${Platform.pathSeparator}$key.meta');
    if (await dataFile.exists()) await dataFile.delete();
    if (await metaFile.exists()) await metaFile.delete();
  } catch (_) {}
}

Future<void> clearCachedBannersImpl() async {
  try {
    final dir = await _resolveAppPrivateCacheDir();
    if (dir != null && await dir.exists()) {
      await dir.delete(recursive: true);
    }
  } catch (_) {}
  _resolvedDirPath = null;
}
