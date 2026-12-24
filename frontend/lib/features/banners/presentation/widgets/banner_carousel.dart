import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/cache/banner_image_cache.dart';
import '../../../../core/cache/cached_banner_image.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/external_url_helper.dart';
import '../../../auth/presentation/widgets/auth_scope.dart';
import '../../../customer/presentation/widgets/customer_scope.dart';
import '../../../store/presentation/widgets/store_scope.dart';
import '../../domain/models/banner_model.dart';
import '../../domain/repositories/banner_repository.dart';

/// Responsive carousel displaying active global (`storeId == null`) or
/// per-store (`storeId != null`) banners backed by [BannerImageCache].
///
/// Supports static images (JPEG/PNG/WebP) and animated GIFs without showing
/// empty placeholder containers during initial loading or when no banners exist.
class BannerCarousel extends StatefulWidget {
  final String? storeId;
  final BannerRepository? bannerRepository;
  final BannerImageCache? imageCache;
  final double height;
  final EdgeInsetsGeometry padding;
  final bool autoPlay;
  final Duration autoPlayInterval;
  final DateTime Function()? nowProvider;
  final int refreshVersion;

  const BannerCarousel({
    super.key,
    this.storeId,
    this.bannerRepository,
    this.imageCache,
    this.height = 140,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppDimensions.spacingMd,
      vertical: AppDimensions.spacingXs,
    ),
    this.autoPlay = true,
    this.autoPlayInterval = const Duration(seconds: 4),
    this.nowProvider,
    this.refreshVersion = 0,
  });

  @override
  State<BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<BannerCarousel>
    with WidgetsBindingObserver {
  static const int _kInfiniteLoopSeed = 1000;

  PageController? _pageController;
  final List<PageController> _retiredControllers = [];
  BannerRepository? _resolvedRepo;
  bool _initialized = false;
  int _loadGeneration = 0;
  int _pageViewGeneration = 0;

  List<BannerModel> _banners = const [];
  final Set<String> _failedBannerIds = {};
  int _currentPage = 0;

  Timer? _autoPlayTimer;
  bool _isTickerActive = true;
  bool _isAppResumed = true;
  bool _isUserInteracting = false;

  static int _initialPageForCount(int count) =>
      count > 1 ? _kInfiniteLoopSeed * count : 0;

  void _resetPageControllerForCount(int count) {
    final previous = _pageController;
    if (previous != null) {
      _retiredControllers.add(previous);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_retiredControllers.remove(previous)) {
          previous.dispose();
        }
      });
    }
    final initialPage = _initialPageForCount(count);
    _pageController = count > 1
        ? PageController(initialPage: initialPage)
        : null;
    _currentPage = initialPage;
    _pageViewGeneration++;
  }

  BannerImageCache get _effectiveCache =>
      widget.imageCache ?? BannerImageCache.instance;

  List<BannerModel> get _visibleBanners =>
      _banners.where((b) => !_failedBannerIds.contains(b.id)).toList();

  BannerRepository? _resolveRepository(BuildContext context) {
    return widget.bannerRepository ??
        CustomerScope.bannerRepositoryOf(context) ??
        StoreScope.bannerRepositoryOf(context) ??
        AuthScope.bannerRepositoryOf(context);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextTickerActive = TickerMode.valuesOf(context).enabled;
    final tickerChanged = nextTickerActive != _isTickerActive;
    _isTickerActive = nextTickerActive;

    final nextRepo = _resolveRepository(context);
    if (!_initialized || nextRepo != _resolvedRepo) {
      _initialized = true;
      _resolvedRepo = nextRepo;
      _loadBanners();
    } else if (tickerChanged) {
      _syncAutoPlayState();
    }
  }

  @override
  void didUpdateWidget(covariant BannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeId != widget.storeId ||
        oldWidget.bannerRepository != widget.bannerRepository ||
        oldWidget.imageCache != widget.imageCache) {
      _resetPageControllerForCount(0);
      _banners = const [];
      _failedBannerIds.clear();
      _cancelAutoPlay();
      _resolvedRepo = _resolveRepository(context);
      _loadBanners();
    } else if (oldWidget.refreshVersion != widget.refreshVersion) {
      _loadBanners();
    } else if (oldWidget.autoPlay != widget.autoPlay ||
        oldWidget.autoPlayInterval != widget.autoPlayInterval) {
      _syncAutoPlayState();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed != _isAppResumed) {
      _isAppResumed = resumed;
      _syncAutoPlayState();
    }
  }

  Future<void> _loadBanners() async {
    final generation = ++_loadGeneration;
    final repo = _resolvedRepo;
    if (repo == null) {
      _cancelAutoPlay();
      if (mounted && _banners.isNotEmpty) {
        _resetPageControllerForCount(0);
        setState(() {
          _banners = const [];
          _failedBannerIds.clear();
        });
      }
      return;
    }

    final result = await repo.getPublicBanners(storeId: widget.storeId);
    if (!mounted || generation != _loadGeneration) return;

    if (!result.isSuccess) {
      _cancelAutoPlay();
      if (_banners.isNotEmpty) {
        _resetPageControllerForCount(0);
        setState(() {
          _banners = const [];
          _failedBannerIds.clear();
        });
      }
      return;
    }

    final now = (widget.nowProvider ?? DateTime.now)();
    final candidates = BannerModel.sortForDisplay(
      (result.dataOrNull ?? const []).where(
        (b) => b.isCurrentlyVisible(at: now) && b.imageUrl.trim().isNotEmpty,
      ),
    );

    if (candidates.isEmpty) {
      _cancelAutoPlay();
      if (_banners.isNotEmpty) {
        _resetPageControllerForCount(0);
        setState(() {
          _banners = const [];
          _failedBannerIds.clear();
        });
      }
      return;
    }

    // Pre-fetch/verify image bytes using BannerImageCache (preserving GIF & static bytes)
    // so valid banners paint immediately on frame 1 and failed URLs never leave blank boxes.
    final cache = _effectiveCache;
    final fetchedBytes = await Future.wait(
      candidates.map(
        (b) => cache.getImageBytes(
          b.imageUrl,
          cacheVersion: b.cacheVersion,
        ),
      ),
    );
    if (!mounted || generation != _loadGeneration) return;

    final validBanners = <BannerModel>[];
    for (var i = 0; i < candidates.length; i++) {
      final bytes = fetchedBytes[i];
      if (bytes != null && bytes.isNotEmpty) {
        validBanners.add(candidates[i]);
      }
    }

    setState(() {
      _resetPageControllerForCount(validBanners.length);
      _banners = validBanners;
      _failedBannerIds.clear();
    });
    _syncAutoPlayState();
  }

  bool get _canAutoPlay =>
      mounted &&
      widget.autoPlay &&
      _visibleBanners.length > 1 &&
      _isTickerActive &&
      _isAppResumed &&
      !_isUserInteracting;

  void _cancelAutoPlay() {
    _autoPlayTimer?.cancel();
    _autoPlayTimer = null;
  }

  void _syncAutoPlayState() {
    _cancelAutoPlay();
    if (!_canAutoPlay) return;

    _autoPlayTimer = Timer(widget.autoPlayInterval, _advanceSlide);
  }

  void _advanceSlide() {
    if (!_canAutoPlay) return;
    final banners = _visibleBanners;
    if (banners.length <= 1) return;

    final nextPage = _currentPage + 1;
    final controller = _pageController;
    if (controller != null && controller.hasClients) {
      controller.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOutCubic,
      );
    } else {
      setState(() => _currentPage = nextPage);
      _syncAutoPlayState();
    }
  }

  void _handleImageDecodeError(String bannerId) {
    if (!mounted || _failedBannerIds.contains(bannerId)) return;
    setState(() {
      _failedBannerIds.add(bannerId);
      _resetPageControllerForCount(_visibleBanners.length);
    });
    _syncAutoPlayState();
  }

  @override
  void dispose() {
    _cancelAutoPlay();
    WidgetsBinding.instance.removeObserver(this);
    _pageController?.dispose();
    _pageController = null;
    for (final controller in _retiredControllers) {
      controller.dispose();
    }
    _retiredControllers.clear();
    super.dispose();
  }

  Widget _buildBannerSlide(BannerModel banner) {
    final hasLink = ExternalUrlHelper.isSafeHttpUrl(banner.linkUrl);
    final borderRadius = BorderRadius.circular(AppDimensions.radiusMd);

    return GestureDetector(
      key: Key('banner_slide_${banner.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: hasLink
          ? () => ExternalUrlHelper.openSafeUrl(banner.linkUrl)
          : null,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedBannerImage(
              imageUrl: banner.imageUrl,
              cacheVersion: banner.cacheVersion,
              cache: _effectiveCache,
              borderRadius: borderRadius,
              fallbackWidget: const SizedBox.shrink(),
              loadingWidget: const SizedBox.shrink(),
              onImageError: () => _handleImageDecodeError(banner.id),
            ),
            if (banner.title != null && banner.title!.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.spacingMd,
                    vertical: AppDimensions.spacingXs + 2,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.65),
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          banner.title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (hasLink)
                        const Icon(
                          Icons.open_in_new_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final banners = _visibleBanners;
    if (banners.isEmpty) {
      return const SizedBox.shrink();
    }

    final isMultiple = banners.length > 1;

    return Padding(
      padding: widget.padding,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SizedBox(
            key: const Key('banner_carousel'),
            height: widget.height,
            child: isMultiple
                ? Listener(
                    onPointerDown: (_) {
                      if (!_isUserInteracting) {
                        _isUserInteracting = true;
                        _syncAutoPlayState();
                      }
                    },
                    onPointerUp: (_) {
                      if (_isUserInteracting) {
                        _isUserInteracting = false;
                        _syncAutoPlayState();
                      }
                    },
                    onPointerCancel: (_) {
                      if (_isUserInteracting) {
                        _isUserInteracting = false;
                        _syncAutoPlayState();
                      }
                    },
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (notification is ScrollStartNotification &&
                            notification.dragDetails != null) {
                          _isUserInteracting = true;
                          _cancelAutoPlay();
                        } else if (notification is ScrollEndNotification) {
                          _isUserInteracting = false;
                          _syncAutoPlayState();
                        }
                        return false;
                      },
                      child: PageView.builder(
                        key: ValueKey('banner_page_view_$_pageViewGeneration'),
                        controller: _pageController,
                        onPageChanged: (index) {
                          setState(() => _currentPage = index);
                          _syncAutoPlayState();
                        },
                        itemBuilder: (context, index) =>
                            _buildBannerSlide(banners[index % banners.length]),
                      ),
                    ),
                  )
                : _buildBannerSlide(banners.first),
          ),
        ),
      ),
    );
  }
}
