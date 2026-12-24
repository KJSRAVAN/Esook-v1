import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import 'banner_image_cache.dart';

/// Displays an HTTP/HTTPS banner or icon image backed by [BannerImageCache].
///
/// Uses a synchronous memory-cache fast path when bytes are already cached
/// (preserving multi-frame animated GIF bytes as-is) and notifies [onImageError]
/// if fetching or image decoding fails.
class CachedBannerImage extends StatefulWidget {
  final String? imageUrl;
  final String? cacheVersion;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final BannerImageCache? cache;
  final Widget? fallbackWidget;
  final Widget? loadingWidget;
  final VoidCallback? onImageError;

  const CachedBannerImage({
    super.key,
    required this.imageUrl,
    this.cacheVersion,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.cache,
    this.fallbackWidget,
    this.loadingWidget,
    this.onImageError,
  });

  @override
  State<CachedBannerImage> createState() => _CachedBannerImageState();
}

class _CachedBannerImageState extends State<CachedBannerImage> {
  Uint8List? _syncBytes;
  Future<Uint8List?>? _bytesFuture;
  bool _reportedError = false;

  @override
  void initState() {
    super.initState();
    _initFetch();
  }

  @override
  void didUpdateWidget(covariant CachedBannerImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.cacheVersion != widget.cacheVersion ||
        oldWidget.cache != widget.cache) {
      _initFetch();
    }
  }

  void _initFetch() {
    _reportedError = false;
    final url = widget.imageUrl?.trim();
    if (url == null || url.isEmpty) {
      _syncBytes = null;
      _bytesFuture = null;
      return;
    }

    final cache = widget.cache ?? BannerImageCache.instance;
    final memBytes = cache.getCachedMemoryBytes(
      url,
      cacheVersion: widget.cacheVersion,
    );
    if (memBytes != null && memBytes.isNotEmpty) {
      _syncBytes = memBytes;
      _bytesFuture = null;
      return;
    }

    _syncBytes = null;
    _bytesFuture = cache.getImageBytes(
      url,
      cacheVersion: widget.cacheVersion,
    );
  }

  void _notifyErrorOnce() {
    if (_reportedError || widget.onImageError == null) return;
    _reportedError = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onImageError?.call();
      }
    });
  }

  Widget _buildMemoryImage(Uint8List bytes, Widget fallback) {
    return Image.memory(
      bytes,
      key: ValueKey('${widget.imageUrl?.trim() ?? ''}#${widget.cacheVersion ?? ''}'),
      fit: widget.fit,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) {
        _notifyErrorOnce();
        return fallback;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final fallback =
        widget.fallbackWidget ??
        Container(
          color: AppColors.primaryLight.withValues(alpha: 0.45),
          child: const Center(
            child: Icon(
              Icons.image_outlined,
              color: AppColors.primaryDark,
              size: 28,
            ),
          ),
        );

    final syncBytes = _syncBytes;
    if (syncBytes != null && syncBytes.isNotEmpty) {
      return _wrapRadius(_buildMemoryImage(syncBytes, fallback));
    }

    final future = _bytesFuture;
    if (future == null) {
      _notifyErrorOnce();
      return _wrapRadius(fallback);
    }

    return _wrapRadius(
      FutureBuilder<Uint8List?>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return widget.loadingWidget ?? const SizedBox.shrink();
          }

          final bytes = snapshot.data;
          if (snapshot.hasError || bytes == null || bytes.isEmpty) {
            _notifyErrorOnce();
            return fallback;
          }

          return _buildMemoryImage(bytes, fallback);
        },
      ),
    );
  }

  Widget _wrapRadius(Widget child) {
    final radius = widget.borderRadius;
    if (radius == null) return child;
    return ClipRRect(borderRadius: radius, child: child);
  }
}

/// Shared store brand avatar displaying cached [iconUrl] or storefront icon fallback.
class StoreIconAvatar extends StatelessWidget {
  final String? iconUrl;
  final String? cacheVersion;
  final double size;
  final bool isSelected;
  final bool isActive;
  final BannerImageCache? cache;

  const StoreIconAvatar({
    super.key,
    required this.iconUrl,
    this.cacheVersion,
    this.size = 48,
    this.isSelected = false,
    this.isActive = true,
    this.cache,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = isSelected
        ? AppColors.primary
        : (isActive ? AppColors.primaryLight : const Color(0xFFF1F5F9));
    final fgColor = isSelected
        ? Colors.white
        : (isActive ? AppColors.primaryDark : AppColors.textSecondary);

    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
      ),
      child: Icon(
        Icons.storefront_rounded,
        color: fgColor,
        size: size * 0.54,
      ),
    );

    if (iconUrl == null || iconUrl!.trim().isEmpty) {
      return fallback;
    }

    return SizedBox(
      width: size,
      height: size,
      child: CachedBannerImage(
        imageUrl: iconUrl,
        cacheVersion: cacheVersion,
        cache: cache,
        borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
        fallbackWidget: fallback,
        loadingWidget: fallback,
      ),
    );
  }
}
