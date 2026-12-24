import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:esouq/core/cache/banner_image_cache.dart';
import 'package:esouq/core/error/failures.dart';
import 'package:esouq/core/network/api_client.dart';
import 'package:esouq/core/network/http_method.dart';
import 'package:esouq/core/network/http_transport.dart';
import 'package:esouq/core/theme/app_theme.dart';
import 'package:esouq/core/utils/external_url_helper.dart';
import 'package:esouq/core/utils/file_picker/file_picker_helper.dart';
import 'package:esouq/core/utils/file_picker/image_file_picker.dart';
import 'package:esouq/features/auth/domain/models/user_model.dart';
import 'package:esouq/features/auth/domain/models/user_role.dart';
import 'package:esouq/features/auth/domain/repositories/auth_repository.dart';
import 'package:esouq/features/banners/data/repositories/banner_repository_impl.dart';
import 'package:esouq/features/banners/domain/models/banner_model.dart';
import 'package:esouq/features/banners/domain/repositories/banner_repository.dart';
import 'package:esouq/features/banners/presentation/screens/banner_management_screen.dart';
import 'package:esouq/features/banners/presentation/widgets/banner_carousel.dart';
import 'package:esouq/features/banners/presentation/widgets/banner_form_dialog.dart';
import 'package:esouq/features/customer/domain/models/order_model.dart';
import 'package:esouq/features/customer/domain/models/product_model.dart';
import 'package:esouq/features/store/domain/models/store_category_model.dart';
import 'package:esouq/features/store/domain/repositories/store_categories_repository.dart';
import 'package:esouq/features/store/domain/repositories/store_orders_repository.dart';
import 'package:esouq/features/store/domain/repositories/store_products_repository.dart';
import 'package:esouq/features/store/presentation/screens/store_dashboard_screen.dart';
import 'package:esouq/features/store/presentation/screens/store_shell.dart';
import 'package:esouq/features/store/presentation/widgets/store_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal valid 1x1 transparent PNG so Image.memory decodes cleanly in widget tests.
final Uint8List _kValid1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

/// Minimal valid 1x1 2-frame animated GIF89a.
final Uint8List _kAnimated2FrameGif = Uint8List.fromList([
  0x47, 0x49, 0x46, 0x38, 0x39, 0x61,
  0x01, 0x00, 0x01, 0x00, 0x80, 0x00, 0x00,
  0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
  0x21, 0xF9, 0x04, 0x00, 0x0A, 0x00, 0x00, 0x00,
  0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
  0x02, 0x02, 0x44, 0x01, 0x00,
  0x21, 0xF9, 0x04, 0x00, 0x0A, 0x00, 0x00, 0x00,
  0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
  0x02, 0x02, 0x4C, 0x01, 0x00,
  0x3B,
]);

class _DelayedFakeBannerRepository extends _FakeBannerRepository {
  Completer<Result<List<BannerModel>>>? completer;

  @override
  Future<Result<List<BannerModel>>> getPublicBanners({String? storeId}) {
    lastRequestedStoreId = storeId;
    if (completer != null) return completer!.future;
    return super.getPublicBanners(storeId: storeId);
  }
}

class _MockBannerTransport implements HttpTransport, MultipartHttpTransport {
  int statusCode = 200;
  String responseBody = '[]';
  final List<({HttpMethod method, String path, String? body})> calls = [];
  String? lastMultipartField;
  String? lastMultipartFilename;
  Duration? lastTimeout;

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    calls.add((method: method, path: uri.path, body: body));
    lastTimeout = timeout;
    return HttpResponseData(
      statusCode: statusCode,
      body: responseBody,
      headers: const {},
    );
  }

  @override
  Future<HttpResponseData> sendMultipart({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    required List<int> fileBytes,
    required String filename,
    required String fileField,
    Map<String, String>? fields,
    Duration? timeout,
  }) async {
    calls.add((method: method, path: uri.path, body: null));
    lastTimeout = timeout;
    lastMultipartField = fileField;
    lastMultipartFilename = filename;
    return HttpResponseData(
      statusCode: statusCode,
      body: responseBody,
      headers: const {},
    );
  }
}

class _StatefulBannerBackendTransport
    implements HttpTransport, MultipartHttpTransport {
  final String Function(String path, String filename) onUpload;
  final Map<String, dynamic> Function(Map<String, dynamic> bodyJson) onCreate;
  final List<Map<String, dynamic>> Function() onList;

  _StatefulBannerBackendTransport({
    required this.onUpload,
    required this.onCreate,
    required this.onList,
  });

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    if (method == HttpMethod.get) {
      return HttpResponseData(
        statusCode: 200,
        body: jsonEncode(onList()),
        headers: const {},
      );
    }
    if (method == HttpMethod.post) {
      final decoded = jsonDecode(body ?? '{}') as Map<String, dynamic>;
      return HttpResponseData(
        statusCode: 201,
        body: jsonEncode(onCreate(decoded)),
        headers: const {},
      );
    }
    return const HttpResponseData(statusCode: 404, body: '{}', headers: {});
  }

  @override
  Future<HttpResponseData> sendMultipart({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    required List<int> fileBytes,
    required String filename,
    required String fileField,
    Map<String, String>? fields,
    Duration? timeout,
  }) async {
    final url = onUpload(uri.path, filename);
    return HttpResponseData(
      statusCode: 201,
      body: jsonEncode({'imageUrl': url}),
      headers: const {},
    );
  }
}

class _FakeBannerRepository implements BannerRepository {
  List<BannerModel> publicBanners = [];
  List<BannerModel> managedBanners = [];
  String? lastRequestedStoreId;
  bool updateCalled = false;
  bool deleteCalled = false;
  bool createCalled = false;
  bool uploadCalled = false;
  bool lastClearStartsAt = false;
  bool lastClearEndsAt = false;

  @override
  Future<Result<List<BannerModel>>> getPublicBanners({String? storeId}) async {
    lastRequestedStoreId = storeId;
    return Result.success(publicBanners);
  }

  @override
  Future<Result<List<BannerModel>>> getManagedBanners({String? storeId}) async {
    lastRequestedStoreId = storeId;
    return Result.success(managedBanners);
  }

  @override
  Future<Result<String>> uploadBannerImage({
    String? storeId,
    required List<int> fileBytes,
    required String fileName,
  }) async {
    uploadCalled = true;
    lastRequestedStoreId = storeId;
    return Result.success('https://cdn.esouqstore.com/banners/uploaded.png');
  }

  @override
  Future<Result<BannerModel>> createBanner({
    String? storeId,
    required String imageUrl,
    String? title,
    String? linkUrl,
    int sortOrder = 0,
    bool isActive = true,
    DateTime? startsAt,
    DateTime? endsAt,
  }) async {
    createCalled = true;
    final created = BannerModel(
      id: 'b-new',
      imageUrl: imageUrl,
      title: title,
      linkUrl: linkUrl,
      sortOrder: sortOrder,
      isActive: isActive,
      startsAt: startsAt,
      endsAt: endsAt,
      storeId: storeId,
    );
    managedBanners = [...managedBanners, created];
    return Result.success(created);
  }

  @override
  Future<Result<BannerModel>> updateBanner({
    String? storeId,
    required String bannerId,
    String? imageUrl,
    String? title,
    String? linkUrl,
    int? sortOrder,
    bool? isActive,
    DateTime? startsAt,
    DateTime? endsAt,
    bool clearTitle = false,
    bool clearLinkUrl = false,
    bool clearStartsAt = false,
    bool clearEndsAt = false,
  }) async {
    updateCalled = true;
    lastClearStartsAt = clearStartsAt;
    lastClearEndsAt = clearEndsAt;
    final idx = managedBanners.indexWhere((b) => b.id == bannerId);
    final existing = managedBanners[idx];
    final updated = BannerModel(
      id: existing.id,
      imageUrl: imageUrl ?? existing.imageUrl,
      title: clearTitle ? null : (title ?? existing.title),
      linkUrl: clearLinkUrl ? null : (linkUrl ?? existing.linkUrl),
      sortOrder: sortOrder ?? existing.sortOrder,
      isActive: isActive ?? existing.isActive,
      startsAt: clearStartsAt ? null : (startsAt ?? existing.startsAt),
      endsAt: clearEndsAt ? null : (endsAt ?? existing.endsAt),
      createdAt: existing.createdAt,
      storeId: existing.storeId,
    );
    managedBanners[idx] = updated;
    return Result.success(updated);
  }

  @override
  Future<Result<void>> deleteBanner({
    String? storeId,
    required String bannerId,
  }) async {
    deleteCalled = true;
    managedBanners.removeWhere((b) => b.id == bannerId);
    return Result.success(null);
  }
}

class _FlakyBannerRepository extends _FakeBannerRepository {
  bool failNextUpload = false;
  bool failNextCreate = false;
  int uploadAttempts = 0;
  int createAttempts = 0;

  @override
  Future<Result<String>> uploadBannerImage({
    String? storeId,
    required List<int> fileBytes,
    required String fileName,
  }) async {
    uploadAttempts++;
    if (failNextUpload) {
      failNextUpload = false;
      return Result.failure(
        const NetworkFailure(
          message:
              'Connection timed out while waiting for server response (POST /stores/store-green-basket-jeddah/banners/upload-image after 120s)',
        ),
      );
    }
    return super.uploadBannerImage(
      storeId: storeId,
      fileBytes: fileBytes,
      fileName: fileName,
    );
  }

  @override
  Future<Result<BannerModel>> createBanner({
    String? storeId,
    required String imageUrl,
    String? title,
    String? linkUrl,
    int sortOrder = 0,
    bool isActive = true,
    DateTime? startsAt,
    DateTime? endsAt,
  }) async {
    createAttempts++;
    if (failNextCreate) {
      failNextCreate = false;
      return Result.failure(
        const NetworkFailure(
          message:
              'Connection timed out while waiting for server response (POST /stores/store-green-basket-jeddah/banners after 60s)',
        ),
      );
    }
    return super.createBanner(
      storeId: storeId,
      imageUrl: imageUrl,
      title: title,
      linkUrl: linkUrl,
      sortOrder: sortOrder,
      isActive: isActive,
      startsAt: startsAt,
      endsAt: endsAt,
    );
  }
}

class _StubAuthRepo implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubOrdersRepo implements StoreOrdersRepository {
  @override
  Future<Result<List<OrderModel>>> getStoreOrders({
    required String storeId,
    String? status,
    int page = 1,
    int limit = 50,
  }) async => Result.success(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubProductsRepo implements StoreProductsRepository {
  @override
  Future<Result<List<ProductModel>>> getStoreProducts(String storeId) async =>
      Result.success(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubCategoriesRepo implements StoreCategoriesRepository {
  @override
  Future<Result<List<StoreCategoryModel>>> getCategories(String storeId) async =>
      Result.success(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late BannerImageCache previousGlobalCache;

  setUp(() async {
    previousGlobalCache = BannerImageCache.instance;
    BannerImageCache.instance = BannerImageCache(
      enableDiskCache: false,
      fetcher: (_) async => _kValid1x1Png,
    );
  });

  tearDown(() async {
    ExternalUrlHelper.openUrlOverride = null;
    imageFilePickerOverride = null;
    await BannerImageCache.instance.clearAll();
    BannerImageCache.instance = previousGlobalCache;
  });

  group('BannerRepositoryImpl (Global & Per-Store)', () {
    late _MockBannerTransport transport;
    late BannerRepositoryImpl repo;

    setUp(() {
      transport = _MockBannerTransport();
      final client = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com',
        transport: transport,
      );
      repo = BannerRepositoryImpl(
        apiClient: client,
        cache: BannerImageCache.instance,
      );
    });

    test('uses global /banners endpoints when storeId is null', () async {
      transport.responseBody = jsonEncode([
        {
          'id': 'gb-1',
          'title': 'Global Sale',
          'imageUrl': 'https://cdn.esouqstore.com/g1.png',
          'linkUrl': 'https://esouqstore.com/sale',
          'sortOrder': 1,
          'isActive': true,
        },
      ]);

      final publicRes = await repo.getPublicBanners();
      expect(publicRes.isSuccess, isTrue);
      expect(publicRes.dataOrNull!.first.id, 'gb-1');

      await repo.getManagedBanners();

      transport.responseBody = jsonEncode({
        'imageUrl': 'https://cdn.esouqstore.com/uploaded.webp',
      });
      final uploadRes = await repo.uploadBannerImage(
        fileBytes: [1, 2, 3],
        fileName: 'hero.webp',
      );
      expect(uploadRes.dataOrNull, 'https://cdn.esouqstore.com/uploaded.webp');
      expect(transport.lastMultipartField, 'file');

      transport.responseBody = jsonEncode({
        'id': 'gb-2',
        'imageUrl': 'https://cdn.esouqstore.com/uploaded.webp',
        'sortOrder': 2,
        'isActive': true,
      });
      await repo.createBanner(
        imageUrl: 'https://cdn.esouqstore.com/uploaded.webp',
        title: 'Ramadan Deals',
        sortOrder: 2,
      );
      await repo.updateBanner(bannerId: 'gb-2', isActive: false);
      await repo.deleteBanner(bannerId: 'gb-2');

      expect(
        transport.calls.map((c) => '${c.method.name.toUpperCase()} ${c.path}'),
        [
          'GET /banners',
          'GET /banners/manage',
          'POST /banners/upload-image',
          'POST /banners',
          'PATCH /banners/gb-2',
          'DELETE /banners/gb-2',
        ],
      );
    });

    test('uses per-store /stores/:storeId/banners endpoints when storeId is set', () async {
      transport.responseBody = jsonEncode([
        {
          'id': 'sb-1',
          'storeId': 'store-42',
          'imageUrl': 'https://cdn.esouqstore.com/s1.png',
          'isActive': true,
        },
      ]);

      final res = await repo.getPublicBanners(storeId: 'store-42');
      expect(res.dataOrNull!.first.storeId, 'store-42');

      await repo.getManagedBanners(storeId: 'store-42');

      transport.responseBody = jsonEncode({
        'imageUrl': 'https://cdn.esouqstore.com/store-up.png',
      });
      await repo.uploadBannerImage(
        storeId: 'store-42',
        fileBytes: [1, 2, 3],
        fileName: 'store.png',
      );
      await repo.createBanner(
        storeId: 'store-42',
        imageUrl: 'https://cdn.esouqstore.com/store-up.png',
      );
      await repo.updateBanner(
        storeId: 'store-42',
        bannerId: 'sb-1',
        isActive: false,
      );
      await repo.deleteBanner(storeId: 'store-42', bannerId: 'sb-1');

      expect(
        transport.calls.map((c) => '${c.method.name.toUpperCase()} ${c.path}'),
        [
          'GET /stores/store-42/banners',
          'GET /stores/store-42/banners/manage',
          'POST /stores/store-42/banners/upload-image',
          'POST /stores/store-42/banners',
          'PATCH /stores/store-42/banners/sb-1',
          'DELETE /stores/store-42/banners/sb-1',
        ],
      );
    });
  });

  group('ExternalUrlHelper & BannerCarousel', () {
    test('isSafeHttpUrl allows only valid http/https URLs', () {
      expect(ExternalUrlHelper.isSafeHttpUrl('https://esouqstore.com'), isTrue);
      expect(ExternalUrlHelper.isSafeHttpUrl('http://localhost:4000/x'), isTrue);
      expect(ExternalUrlHelper.isSafeHttpUrl('javascript:alert(1)'), isFalse);
      expect(ExternalUrlHelper.isSafeHttpUrl('ftp://files.com/a'), isFalse);
      expect(ExternalUrlHelper.isSafeHttpUrl(''), isFalse);
    });

    testWidgets('renders active banners in API order and safely opens https linkUrl on tap', (
      tester,
    ) async {
      final openedUrls = <String>[];
      ExternalUrlHelper.openUrlOverride = (url) async {
        openedUrls.add(url);
        return true;
      };

      final fakeRepo = _FakeBannerRepository()
        ..publicBanners = [
          const BannerModel(
            id: 'b-active-1',
            title: 'Fresh Dates Offer',
            imageUrl: 'https://cdn.esouqstore.com/dates.png',
            linkUrl: 'https://esouqstore.com/dates',
            sortOrder: 0,
            isActive: true,
          ),
          const BannerModel(
            id: 'b-inactive',
            title: 'Hidden Inactive',
            imageUrl: 'https://cdn.esouqstore.com/hidden.png',
            isActive: false,
          ),
          const BannerModel(
            id: 'b-unsafe',
            title: 'Unsafe Link',
            imageUrl: 'https://cdn.esouqstore.com/unsafe.png',
            linkUrl: 'javascript:alert(1)',
            isActive: true,
          ),
        ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: BannerCarousel(
              bannerRepository: fakeRepo,
              imageCache: BannerImageCache.instance,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('banner_carousel')), findsOneWidget);
      expect(find.text('Fresh Dates Offer'), findsOneWidget);
      expect(find.byKey(const Key('banner_slide_b-inactive')), findsNothing);

      await tester.tap(find.byKey(const Key('banner_slide_b-active-1')));
      await tester.pump();
      expect(openedUrls, ['https://esouqstore.com/dates']);

      // Slide to second active banner ('b-unsafe') and ensure unsafe link is NOT opened
      await tester.fling(
        find.byType(PageView),
        const Offset(-500, 0),
        1200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('banner_slide_b-unsafe')));
      await tester.pump();
      expect(openedUrls, ['https://esouqstore.com/dates']);

      // Unmount widget to clean up any active auto-play timer cleanly
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'renders zero layout space during initial loading and empty/failed states (no flicker)',
      (tester) async {
        final delayedRepo = _DelayedFakeBannerRepository()
          ..completer = Completer<Result<List<BannerModel>>>();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Column(
                children: [
                  BannerCarousel(
                    bannerRepository: delayedRepo,
                    imageCache: BannerImageCache.instance,
                  ),
                  const Text('Stores List Anchor'),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        // No loading box, no margin, no height reserved while loading
        expect(find.byKey(const Key('banner_carousel_loading')), findsNothing);
        expect(find.byKey(const Key('banner_carousel')), findsNothing);
        final anchorTop = tester.getTopLeft(find.text('Stores List Anchor')).dy;
        expect(anchorTop, 0.0);

        // Complete with empty banner list -> still collapses with zero layout shift
        delayedRepo.completer!.complete(Result.success(const []));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('banner_carousel')), findsNothing);
        expect(tester.getTopLeft(find.text('Stores List Anchor')).dy, 0.0);
      },
    );

    testWidgets(
      'single banner hides carousel dots/PageView and failed image loads collapse cleanly',
      (tester) async {
        final selectiveCache = BannerImageCache(
          enableDiskCache: false,
          fetcher: (uri) async {
            if (uri.path.contains('broken')) return null;
            if (uri.path.contains('promo.gif')) return _kAnimated2FrameGif;
            return _kValid1x1Png;
          },
        );

        final repo = _FakeBannerRepository()
          ..publicBanners = [
            const BannerModel(
              id: 'b-broken',
              title: 'Broken Banner',
              imageUrl: 'https://cdn.esouqstore.com/broken.png',
              isActive: true,
            ),
            const BannerModel(
              id: 'b-gif',
              title: 'Animated Deal',
              imageUrl: 'https://cdn.esouqstore.com/promo.gif',
              isActive: true,
            ),
          ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: BannerCarousel(
                bannerRepository: repo,
                imageCache: selectiveCache,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Broken banner skipped; 1 valid GIF banner shown without PageView or dots
        expect(find.byKey(const Key('banner_slide_b-broken')), findsNothing);
        expect(find.byKey(const Key('banner_slide_b-gif')), findsOneWidget);
        expect(find.text('Animated Deal'), findsOneWidget);
        expect(find.byType(PageView), findsNothing);
        expect(find.byKey(const Key('banner_carousel_dots')), findsNothing);
      },
    );

    testWidgets(
      'auto-rotates multiple banners every 4s and pauses when inactive (TickerMode / AppLifecycleState)',
      (tester) async {
        final tickerEnabled = ValueNotifier<bool>(true);
        final repo = _FakeBannerRepository()
          ..publicBanners = [
            const BannerModel(
              id: 'b-1',
              title: 'First Banner',
              imageUrl: 'https://cdn.esouqstore.com/1.png',
              isActive: true,
            ),
            const BannerModel(
              id: 'b-2',
              title: 'Second Banner',
              imageUrl: 'https://cdn.esouqstore.com/2.png',
              isActive: true,
            ),
          ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: tickerEnabled,
                builder: (context, active, _) => TickerMode(
                  enabled: active,
                  child: BannerCarousel(
                    bannerRepository: repo,
                    imageCache: BannerImageCache.instance,
                    autoPlayInterval: const Duration(seconds: 4),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Slide indicator bar is removed and does not occupy extra space.
        expect(find.byKey(const Key('banner_carousel_dots')), findsNothing);
        expect(
          tester.getSize(find.byKey(const Key('banner_carousel'))).height,
          140,
        );
        expect(find.byKey(const Key('banner_slide_b-1')), findsOneWidget);

        // Advance 4 seconds -> auto-rotates to Second Banner
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-2')), findsOneWidget);

        // Pause when screen/tab becomes inactive via TickerMode(false)
        tickerEnabled.value = false;
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-2')), findsOneWidget);

        // Resume when screen becomes active again and pause on AppLifecycleState.paused
        tickerEnabled.value = true;
        await tester.pumpAndSettle();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-2')), findsOneWidget);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-1')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    test('BannerModel handles date visibility windows and combined sorting', () {
      final now = DateTime.utc(2026, 12, 22, 12, 0);

      final noDates = BannerModel(
        id: 'b-no-dates',
        imageUrl: 'https://cdn.esouqstore.com/a.png',
        isActive: true,
        sortOrder: 2,
        createdAt: DateTime.utc(2026, 12, 20),
      );
      final inactive = BannerModel(
        id: 'b-inactive',
        imageUrl: 'https://cdn.esouqstore.com/b.png',
        isActive: false,
      );
      final startOnlyVisible = BannerModel(
        id: 'b-start-ok',
        imageUrl: 'https://cdn.esouqstore.com/c.png',
        isActive: true,
        startsAt: DateTime.utc(2026, 12, 22, 0, 0),
        sortOrder: 1,
        createdAt: DateTime.utc(2026, 12, 21),
      );
      final scheduledFuture = BannerModel(
        id: 'b-scheduled',
        imageUrl: 'https://cdn.esouqstore.com/d.png',
        isActive: true,
        startsAt: DateTime.utc(2026, 12, 23, 0, 0),
      );
      final endOnlyVisible = BannerModel(
        id: 'b-end-ok',
        imageUrl: 'https://cdn.esouqstore.com/e.png',
        isActive: true,
        endsAt: DateTime.utc(2026, 12, 22, 23, 59),
        sortOrder: 1,
        createdAt: DateTime.utc(2026, 12, 22, 8, 0),
      );
      final expiredPast = BannerModel(
        id: 'b-expired',
        imageUrl: 'https://cdn.esouqstore.com/f.png',
        isActive: true,
        endsAt: DateTime.utc(2026, 12, 21, 23, 59),
      );
      final rangeVisible = BannerModel(
        id: 'b-range-ok',
        imageUrl: 'https://cdn.esouqstore.com/g.png',
        isActive: true,
        startsAt: DateTime.utc(2026, 12, 21, 0, 0),
        endsAt: DateTime.utc(2026, 12, 24, 23, 59),
        sortOrder: 0,
      );

      expect(noDates.isCurrentlyVisible(at: now), isTrue);
      expect(inactive.scheduleStatus(at: now), BannerScheduleStatus.inactive);
      expect(inactive.isCurrentlyVisible(at: now), isFalse);
      expect(startOnlyVisible.isCurrentlyVisible(at: now), isTrue);
      expect(
        scheduledFuture.scheduleStatus(at: now),
        BannerScheduleStatus.scheduled,
      );
      expect(scheduledFuture.isCurrentlyVisible(at: now), isFalse);
      expect(endOnlyVisible.isCurrentlyVisible(at: now), isTrue);
      expect(
        expiredPast.scheduleStatus(at: now),
        BannerScheduleStatus.expired,
      );
      expect(expiredPast.isCurrentlyVisible(at: now), isFalse);
      expect(rangeVisible.isCurrentlyVisible(at: now), isTrue);

      final sorted = BannerModel.sortForDisplay([
        noDates,
        startOnlyVisible,
        endOnlyVisible,
        rangeVisible,
      ]);
      expect(sorted.map((b) => b.id).toList(), [
        'b-range-ok',
        'b-end-ok',
        'b-start-ok',
        'b-no-dates',
      ]);
    });

    test('BannerRepositoryImpl serializes UTC ISO dates, sends null on clear, and sorts both endpoints', () async {
      final transport = _MockBannerTransport();
      final client = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com',
        transport: transport,
      );
      final repo = BannerRepositoryImpl(
        apiClient: client,
        cache: BannerImageCache.instance,
      );

      transport.responseBody = jsonEncode([
        {
          'id': 'b-tie-old',
          'imageUrl': 'https://cdn.esouqstore.com/1.png',
          'sortOrder': 1,
          'createdAt': '2026-12-20T10:00:00.000Z',
        },
        {
          'id': 'b-first',
          'imageUrl': 'https://cdn.esouqstore.com/0.png',
          'sortOrder': 0,
          'createdAt': '2026-12-19T10:00:00.000Z',
        },
        {
          'id': 'b-tie-new',
          'imageUrl': 'https://cdn.esouqstore.com/2.png',
          'sortOrder': 1,
          'createdAt': '2026-12-22T10:00:00.000Z',
        },
      ]);

      final listRes = await repo.getPublicBanners(storeId: 'store-7');
      expect(listRes.dataOrNull!.map((b) => b.id).toList(), [
        'b-first',
        'b-tie-new',
        'b-tie-old',
      ]);

      transport.responseBody = jsonEncode({
        'id': 'b-clear',
        'imageUrl': 'https://cdn.esouqstore.com/0.png',
        'startsAt': null,
        'endsAt': null,
        'sortOrder': 3,
      });
      final bothCleared = await repo.updateBanner(
        bannerId: 'b-clear',
        sortOrder: 3,
        clearStartsAt: true,
        clearEndsAt: true,
      );
      var sentPatch =
          jsonDecode(transport.calls.last.body!) as Map<String, dynamic>;
      expect(sentPatch.containsKey('startsAt'), isTrue);
      expect(sentPatch['startsAt'], isNull);
      expect(sentPatch.containsKey('endsAt'), isTrue);
      expect(sentPatch['endsAt'], isNull);
      expect(sentPatch['sortOrder'], 3);
      expect(bothCleared.dataOrNull?.startsAt, isNull);
      expect(bothCleared.dataOrNull?.endsAt, isNull);

      // Clearing only Start Date preserves End Date in PATCH and parses backend response
      final preservedEnd = DateTime(2026, 12, 29, 23, 59, 59, 999);
      transport.responseBody = jsonEncode({
        'banner': {
          'id': 'b-clear-one',
          'imageUrl': 'https://cdn.esouqstore.com/0.png',
          'startsAt': null,
          'endsAt': preservedEnd.toUtc().toIso8601String(),
        },
      });
      final startOnlyCleared = await repo.updateBanner(
        storeId: 'store-7',
        bannerId: 'b-clear-one',
        clearStartsAt: true,
        endsAt: preservedEnd,
      );
      sentPatch =
          jsonDecode(transport.calls.last.body!) as Map<String, dynamic>;
      expect(transport.calls.last.path, '/stores/store-7/banners/b-clear-one');
      expect(sentPatch.containsKey('startsAt'), isTrue);
      expect(sentPatch['startsAt'], isNull);
      expect(sentPatch['endsAt'], preservedEnd.toUtc().toIso8601String());
      expect(startOnlyCleared.dataOrNull?.startsAt, isNull);
      expect(startOnlyCleared.dataOrNull?.endsAt?.day, 29);

      // Clearing only End Date sends explicit endsAt: null and parses null from response
      transport.responseBody = jsonEncode({
        'banner': {
          'id': 'b-clear-one',
          'imageUrl': 'https://cdn.esouqstore.com/0.png',
          'startsAt': '2026-12-22T00:00:00.000Z',
          'endsAt': null,
        },
      });
      final endOnlyCleared = await repo.updateBanner(
        bannerId: 'b-clear-one',
        clearEndsAt: true,
      );
      sentPatch =
          jsonDecode(transport.calls.last.body!) as Map<String, dynamic>;
      expect(transport.calls.last.path, '/banners/b-clear-one');
      expect(sentPatch.containsKey('startsAt'), isFalse);
      expect(sentPatch.containsKey('endsAt'), isTrue);
      expect(sentPatch['endsAt'], isNull);
      expect(endOnlyCleared.dataOrNull?.startsAt, isNotNull);
      expect(endOnlyCleared.dataOrNull?.endsAt, isNull);
    });

    testWidgets(
      'supports more than two banners (global & per-store), respects schedule bounds, and applies combined sorting',
      (tester) async {
        final now = DateTime.utc(2026, 12, 22, 12, 0);
        final repo = _FakeBannerRepository()
          ..publicBanners = [
            BannerModel(
              id: 'b-3',
              title: 'Third Tie Older',
              imageUrl: 'https://cdn.esouqstore.com/3.png',
              sortOrder: 1,
              createdAt: DateTime.utc(2026, 12, 20),
              isActive: true,
            ),
            BannerModel(
              id: 'b-4',
              title: 'Fourth Banner',
              imageUrl: 'https://cdn.esouqstore.com/4.png',
              sortOrder: 5,
              createdAt: DateTime.utc(2026, 12, 22),
              isActive: true,
            ),
            BannerModel(
              id: 'b-1',
              title: 'First Banner',
              imageUrl: 'https://cdn.esouqstore.com/1.png',
              sortOrder: 0,
              createdAt: DateTime.utc(2026, 12, 19),
              startsAt: DateTime.utc(2026, 12, 21),
              endsAt: DateTime.utc(2026, 12, 25),
              isActive: true,
            ),
            BannerModel(
              id: 'b-2',
              title: 'Second Tie Newer',
              imageUrl: 'https://cdn.esouqstore.com/2.png',
              sortOrder: 1,
              createdAt: DateTime.utc(2026, 12, 22),
              isActive: true,
            ),
            BannerModel(
              id: 'b-scheduled',
              title: 'Scheduled Future',
              imageUrl: 'https://cdn.esouqstore.com/sched.png',
              startsAt: DateTime.utc(2026, 12, 23),
              isActive: true,
            ),
            BannerModel(
              id: 'b-expired',
              title: 'Expired Past',
              imageUrl: 'https://cdn.esouqstore.com/exp.png',
              endsAt: DateTime.utc(2026, 12, 21),
              isActive: true,
            ),
          ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: BannerCarousel(
                storeId: 'store-42',
                bannerRepository: repo,
                imageCache: BannerImageCache.instance,
                autoPlayInterval: const Duration(seconds: 4),
                nowProvider: () => now,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(repo.lastRequestedStoreId, 'store-42');
        expect(find.byKey(const Key('banner_slide_b-1')), findsOneWidget);
        expect(find.byKey(const Key('banner_slide_b-scheduled')), findsNothing);
        expect(find.byKey(const Key('banner_slide_b-expired')), findsNothing);
        expect(find.byKey(const Key('banner_carousel_dots')), findsNothing);

        final pageView = tester.widget<PageView>(find.byType(PageView));
        final controller = pageView.controller!;
        final initialPixels = controller.position.pixels;

        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-2')), findsOneWidget);

        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-3')), findsOneWidget);

        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-4')), findsOneWidget);
        final lastSlidePixels = controller.position.pixels;

        // Smooth forward transition 4 -> 1 (pixels keep increasing, no rewind)
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-1')), findsOneWidget);
        expect(controller.position.pixels, greaterThan(lastSlidePixels));
        expect(lastSlidePixels, greaterThan(initialPixels));

        // Continues repeating indefinitely: 1 -> 2
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-2')), findsOneWidget);

        // Manual backward swipe works seamlessly across the loop boundary (2 -> 1 -> 4)
        await tester.fling(
          find.byType(PageView),
          const Offset(500, 0),
          1200,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-1')), findsOneWidget);

        await tester.fling(
          find.byType(PageView),
          const Offset(500, 0),
          1200,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-4')), findsOneWidget);

        // Manual forward swipe works seamlessly across the loop boundary (4 -> 1)
        await tester.fling(
          find.byType(PageView),
          const Offset(-500, 0),
          1200,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('banner_slide_b-1')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('BannerManagementScreen & BannerFormDialog', () {
    testWidgets('supports create validation, image upload, toggle, and delete', (
      tester,
    ) async {
      final repo = _FakeBannerRepository()
        ..managedBanners = [
          const BannerModel(
            id: 'b-1',
            title: 'Existing Banner',
            imageUrl: 'https://cdn.esouqstore.com/b1.png',
            sortOrder: 1,
            isActive: true,
          ),
        ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: BannerManagementScreen(
            storeId: 'store-99',
            title: 'Store Banners',
            bannerRepository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Existing Banner'), findsOneWidget);

      // Toggle active switch
      await tester.tap(find.byKey(const Key('toggle_banner_b-1')));
      await tester.pumpAndSettle();
      expect(repo.updateCalled, isTrue);

      // Delete flow
      await tester.tap(find.byKey(const Key('delete_banner_b-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_delete_banner_b-1')));
      await tester.pumpAndSettle();
      expect(repo.deleteCalled, isTrue);
      expect(find.text('Existing Banner'), findsNothing);

      // Open create dialog via BannerFormDialog directly with mock picker
      BannerModel? createdResult;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  createdResult = await BannerFormDialog.show(
                    context,
                    storeId: 'store-99',
                    bannerRepository: repo,
                    onPickImage: () async => SelectedImageFile(
                      name: 'promo.png',
                      bytes: _kValid1x1Png,
                    ),
                  );
                },
                child: const Text('Open Form'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Form'));
      await tester.pumpAndSettle();

      // Verify Start Date and End Date fields render visibly in Create Banner dialog
      expect(find.byKey(const Key('banner_start_date_btn')), findsOneWidget);
      expect(find.byKey(const Key('banner_end_date_btn')), findsOneWidget);
      expect(find.text('Start Date (optional): Not set'), findsOneWidget);
      expect(find.text('End Date (optional): Not set'), findsOneWidget);

      // Submitting empty URL triggers validation error
      await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('banner_submit_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Banner image URL is required'), findsOneWidget);

      // Upload populates URL field and creates banner cleanly
      await tester.ensureVisible(
        find.byKey(const Key('banner_upload_image_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('banner_upload_image_btn')));
      await tester.pumpAndSettle();
      expect(repo.uploadCalled, isTrue);

      await tester.enterText(
        find.byKey(const Key('banner_title_field')),
        'Weekend Promo',
      );
      await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('banner_submit_btn')));
      await tester.pumpAndSettle();

      expect(repo.createCalled, isTrue);
      expect(createdResult?.title, 'Weekend Promo');
      expect(createdResult?.storeId, 'store-99');
    });

    testWidgets(
      'edit banner loads and clears saved dates, reorders by sortOrder/createdAt, and validates end >= start',
      (tester) async {
        final savedStart = DateTime(2026, 12, 22);
        final savedEnd = DateTime(2026, 12, 28, 23, 59, 59);
        final repo = _FakeBannerRepository()
          ..managedBanners = [
            BannerModel(
              id: 'b-later',
              title: 'Higher Sort Order',
              imageUrl: 'https://cdn.esouqstore.com/a.png',
              sortOrder: 5,
              createdAt: DateTime.utc(2026, 12, 20),
              startsAt: savedStart,
              endsAt: savedEnd,
              isActive: true,
            ),
            BannerModel(
              id: 'b-earlier',
              title: 'Lower Sort Order',
              imageUrl: 'https://cdn.esouqstore.com/b.png',
              sortOrder: 1,
              createdAt: DateTime.utc(2026, 12, 19),
              isActive: true,
            ),
          ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: BannerManagementScreen(
              title: 'Global Banners',
              bannerRepository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final firstTop = tester
            .getTopLeft(find.byKey(const Key('managed_banner_card_b-earlier')))
            .dy;
        final secondTop = tester
            .getTopLeft(find.byKey(const Key('managed_banner_card_b-later')))
            .dy;
        expect(firstTop, lessThan(secondTop));
        expect(find.text('Start: 2026-12-22 · End: 2026-12-28'), findsOneWidget);

        await tester.tap(find.byKey(const Key('edit_banner_b-later')));
        await tester.pumpAndSettle();

        expect(find.text('Start Date (optional): 2026-12-22'), findsOneWidget);
        expect(find.text('End Date (optional): 2026-12-28'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('banner_clear_start_date_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_clear_start_date_btn')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('banner_clear_end_date_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_clear_end_date_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Start Date (optional): Not set'), findsOneWidget);
        expect(find.text('End Date (optional): Not set'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('banner_sort_order_field')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('banner_sort_order_field')),
          '0',
        );
        await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();

        expect(repo.lastClearStartsAt, isTrue);
        expect(repo.lastClearEndsAt, isTrue);

        final updatedFirstTop = tester
            .getTopLeft(find.byKey(const Key('managed_banner_card_b-later')))
            .dy;
        final updatedSecondTop = tester
            .getTopLeft(find.byKey(const Key('managed_banner_card_b-earlier')))
            .dy;
        expect(updatedFirstTop, lessThan(updatedSecondTop));
      },
    );

    testWidgets(
      'rejects submission when end date is earlier than start date',
      (tester) async {
        final repo = _FakeBannerRepository();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: BannerFormDialog(
                bannerRepository: repo,
                initialBanner: BannerModel(
                  id: 'b-bad-dates',
                  imageUrl: 'https://cdn.esouqstore.com/a.png',
                  startsAt: DateTime(2026, 12, 28),
                  endsAt: DateTime(2026, 12, 22),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();

        expect(
          find.text('End date must be on or after the start date.'),
          findsOneWidget,
        );
        expect(repo.updateCalled, isFalse);
      },
    );

    test('detectImageExtensionFromBytes detects JPEG, PNG, WebP, and GIF for extensionless picks', () {
      expect(
        detectImageExtensionFromBytes([0xFF, 0xD8, 0xFF, 0xE0]),
        'jpg',
      );
      expect(detectImageExtensionFromBytes(_kValid1x1Png), 'png');
      expect(
        detectImageExtensionFromBytes([
          0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
        ]),
        'webp',
      );
      expect(detectImageExtensionFromBytes(_kAnimated2FrameGif), 'gif');
      expect(detectImageExtensionFromBytes([1, 2, 3]), isNull);
    });

    testWidgets(
      'supports sequential upload and creation of 4+ global and per-store banners without replacing existing ones',
      (tester) async {
        for (final storeId in <String?>[null, 'store-99']) {
          final records = <Map<String, dynamic>>[];
          var uploadCounter = 0;

          final transport = _StatefulBannerBackendTransport(
            onUpload: (path, filename) {
              uploadCounter++;
              return 'https://cdn.esouqstore.com/${storeId ?? 'global'}/$uploadCounter-$filename';
            },
            onCreate: (bodyJson) {
              final created = {
                'id': 'banner-${records.length + 1}',
                'storeId': storeId,
                'title': bodyJson['title'],
                'imageUrl': bodyJson['imageUrl'],
                'linkUrl': bodyJson['linkUrl'],
                'sortOrder': bodyJson['sortOrder'] ?? 0,
                'isActive': bodyJson['isActive'] ?? true,
                'startsAt': bodyJson['startsAt'],
                'endsAt': bodyJson['endsAt'],
                'createdAt':
                    '2026-12-23T09:0${records.length}:00.000Z',
              };
              records.add(created);
              return {'banner': created};
            },
            onList: () => records,
          );

          final apiClient = DefaultApiClient(
            baseUrl: 'https://api.esouqstore.com',
            transport: transport,
          );
          final repo = BannerRepositoryImpl(
            apiClient: apiClient,
            cache: BannerImageCache.instance,
          );

          final files = [
            SelectedImageFile(name: 'one.png', bytes: _kValid1x1Png),
            SelectedImageFile(name: 'two.jpg', bytes: _kValid1x1Png),
            SelectedImageFile(name: 'three.webp', bytes: _kValid1x1Png),
            SelectedImageFile(name: 'four.jpg', bytes: _kValid1x1Png),
          ];

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: BannerManagementScreen(
                storeId: storeId,
                title: storeId == null ? 'Global Banners' : 'Store Banners',
                bannerRepository: repo,
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (var i = 0; i < files.length; i++) {
            imageFilePickerOverride = () async => files[i];
            await tester.tap(find.byKey(const Key('add_banner_fab')));
            await tester.pumpAndSettle();

            await tester.ensureVisible(
              find.byKey(const Key('banner_upload_image_btn')),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('banner_upload_image_btn')));
            await tester.pumpAndSettle();

            await tester.enterText(
              find.byKey(const Key('banner_title_field')),
              'Banner #${i + 1}',
            );
            await tester.enterText(
              find.byKey(const Key('banner_sort_order_field')),
              '$i',
            );
            await tester.ensureVisible(
              find.byKey(const Key('banner_submit_btn')),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('banner_submit_btn')));
            await tester.pumpAndSettle();
          }
          imageFilePickerOverride = null;

          // All 4 created banners persist in backend list and are returned by getManagedBanners
          expect(records.length, 4);
          final managed = await repo.getManagedBanners(storeId: storeId);
          expect(managed.dataOrNull?.length, 4);

          // Verify management UI displays all 4 (scroll through ListView) and none replaced
          expect(find.text('Banner #1'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text('Banner #4'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('Banner #4'), findsOneWidget);

          // Verify BannerCarousel displays and cycles all 4
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: BannerCarousel(
                  storeId: storeId,
                  bannerRepository: repo,
                  imageCache: BannerImageCache.instance,
                  autoPlayInterval: const Duration(seconds: 4),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('banner_carousel_dots')), findsNothing);
          expect(find.byKey(const Key('banner_slide_banner-1')), findsOneWidget);

          await tester.pump(const Duration(seconds: 4));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('banner_slide_banner-2')), findsOneWidget);

          await tester.pump(const Duration(seconds: 4));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('banner_slide_banner-3')), findsOneWidget);

          await tester.pump(const Duration(seconds: 4));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('banner_slide_banner-4')), findsOneWidget);

          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );

    test('ApiClient surfaces array validation errors from NestJS backend cleanly', () async {
      final transport = _MockBannerTransport()
        ..statusCode = 400
        ..responseBody = jsonEncode({
          'message': ['Maximum banner limit reached', 'Invalid sortOrder'],
          'error': 'Bad Request',
        });
      final apiClient = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com',
        transport: transport,
      );
      final repo = BannerRepositoryImpl(
        apiClient: apiClient,
        cache: BannerImageCache.instance,
      );

      final res = await repo.createBanner(
        imageUrl: 'https://cdn.esouqstore.com/a.png',
      );
      expect(res.isFailure, isTrue);
      expect(
        res.failureOrNull?.message,
        'Maximum banner limit reached, Invalid sortOrder',
      );
    });

    test('BannerRepositoryImpl applies 120s upload timeout and 60s save timeout without slowing regular GET requests', () async {
      final transport = _MockBannerTransport();
      final apiClient = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com',
        transport: transport,
        timeout: const Duration(seconds: 35),
      );
      final repo = BannerRepositoryImpl(
        apiClient: apiClient,
        cache: BannerImageCache.instance,
      );

      transport.responseBody = '[]';
      await repo.getPublicBanners(storeId: 'store-green-basket-jeddah');
      expect(transport.lastTimeout, const Duration(seconds: 35));

      transport.responseBody = jsonEncode({
        'imageUrl': 'https://cdn.esouqstore.com/jeddah/b.jpg',
      });
      await repo.uploadBannerImage(
        storeId: 'store-green-basket-jeddah',
        fileBytes: _kValid1x1Png,
        fileName: 'banner.png',
      );
      expect(transport.lastTimeout, const Duration(seconds: 120));

      transport.responseBody = jsonEncode({
        'id': 'b-1',
        'imageUrl': 'https://cdn.esouqstore.com/jeddah/b.jpg',
      });
      await repo.createBanner(
        storeId: 'store-green-basket-jeddah',
        imageUrl: 'https://cdn.esouqstore.com/jeddah/b.jpg',
      );
      expect(transport.lastTimeout, const Duration(seconds: 60));

      await repo.updateBanner(
        storeId: 'store-green-basket-jeddah',
        bannerId: 'b-1',
        isActive: false,
      );
      expect(transport.lastTimeout, const Duration(seconds: 60));
    });

    testWidgets(
      'preserves selected image and entered form fields on upload timeout and allows Retry Upload without re-picking',
      (tester) async {
        final repo = _FlakyBannerRepository()..failNextUpload = true;
        var pickCount = 0;
        BannerModel? created;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    created = await BannerFormDialog.show(
                      context,
                      storeId: 'store-green-basket-jeddah',
                      bannerRepository: repo,
                      onPickImage: () async {
                        pickCount++;
                        return SelectedImageFile(
                          name: 'jeddah-offer.png',
                          bytes: _kValid1x1Png,
                        );
                      },
                    );
                  },
                  child: const Text('Open Banner Dialog'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Banner Dialog'));
        await tester.pumpAndSettle();

        // Fill form fields before upload
        await tester.enterText(
          find.byKey(const Key('banner_title_field')),
          'Jeddah Weekend Offer',
        );
        await tester.enterText(
          find.byKey(const Key('banner_link_url_field')),
          'https://esouqstore.com/jeddah',
        );
        await tester.enterText(
          find.byKey(const Key('banner_sort_order_field')),
          '2',
        );

        // Pick & upload -> first attempt times out
        await tester.ensureVisible(
          find.byKey(const Key('banner_upload_image_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_upload_image_btn')));
        await tester.pumpAndSettle();

        expect(pickCount, 1);
        expect(repo.uploadAttempts, 1);
        expect(
          find.textContaining('Image upload failed: Connection timed out'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('banner_pending_file_label')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('banner_retry_upload_btn')),
          findsOneWidget,
        );
        // Form fields remain preserved
        expect(find.text('Jeddah Weekend Offer'), findsOneWidget);
        expect(find.text('https://esouqstore.com/jeddah'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);

        // Tap Retry Upload -> succeeds WITHOUT re-picking from gallery
        await tester.ensureVisible(
          find.byKey(const Key('banner_retry_upload_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_retry_upload_btn')));
        await tester.pumpAndSettle();

        expect(pickCount, 1);
        expect(repo.uploadAttempts, 2);
        expect(find.byKey(const Key('banner_form_error')), findsNothing);

        await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();

        expect(created?.title, 'Jeddah Weekend Offer');
        expect(created?.sortOrder, 2);
      },
    );

    testWidgets(
      'preserves uploaded URL and entered fields on creation timeout and retries create cleanly',
      (tester) async {
        final repo = _FlakyBannerRepository()..failNextCreate = true;
        BannerModel? created;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    created = await BannerFormDialog.show(
                      context,
                      storeId: 'store-green-basket-jeddah',
                      bannerRepository: repo,
                      onPickImage: () async => SelectedImageFile(
                        name: 'offer.png',
                        bytes: _kValid1x1Png,
                      ),
                    );
                  },
                  child: const Text('Open Banner Dialog'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Banner Dialog'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('banner_upload_image_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_upload_image_btn')));
        await tester.pumpAndSettle();
        expect(repo.uploadAttempts, 1);

        await tester.enterText(
          find.byKey(const Key('banner_title_field')),
          'Second Banner Retry',
        );

        await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();

        expect(repo.createAttempts, 1);
        expect(
          find.textContaining('Banner creation failed: Connection timed out'),
          findsOneWidget,
        );
        // Uploaded URL and entered title stay intact
        expect(
          find.text('https://cdn.esouqstore.com/banners/uploaded.png'),
          findsOneWidget,
        );
        expect(find.text('Second Banner Retry'), findsOneWidget);

        // Retry submission directly without re-uploading
        await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();

        expect(repo.uploadAttempts, 1);
        expect(repo.createAttempts, 2);
        expect(created?.title, 'Second Banner Retry');
      },
    );

    testWidgets(
      'editing banner with null title/linkUrl and unchanged image omits empty strings in PATCH and updates sortOrder cleanly',
      (tester) async {
        final transport = _MockBannerTransport();
        final apiClient = DefaultApiClient(
          baseUrl: 'https://api.esouqstore.com',
          transport: transport,
        );
        final repo = BannerRepositoryImpl(
          apiClient: apiClient,
          cache: BannerImageCache.instance,
        );

        final existing = BannerModel(
          id: 'cmxzmbmvj000ah7ytfmybr6ec',
          storeId: 'store-green-basket-jeddah',
          title: null,
          linkUrl: null,
          imageUrl:
              'https://atjeopyyrsjpyetrbkxb.supabase.co/storage/v1/object/public/item-images/stores/store-green-basket-jeddah/banners/ea37b72f.jpg',
          sortOrder: 0,
          isActive: true,
        );

        transport.statusCode = 200;
        transport.responseBody = jsonEncode({
          'id': existing.id,
          'storeId': existing.storeId,
          'title': null,
          'linkUrl': null,
          'imageUrl': existing.imageUrl,
          'sortOrder': 1,
          'isActive': true,
        });

        BannerModel? updated;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    updated = await BannerFormDialog.show(
                      context,
                      storeId: existing.storeId,
                      bannerRepository: repo,
                      initialBanner: existing,
                    );
                  },
                  child: const Text('Edit Banner'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Edit Banner'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('banner_sort_order_field')),
          '1',
        );
        await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();

        expect(updated?.sortOrder, 1);
        final patchCall = transport.calls.last;
        expect(patchCall.method, HttpMethod.patch);
        expect(
          patchCall.path,
          '/stores/store-green-basket-jeddah/banners/cmxzmbmvj000ah7ytfmybr6ec',
        );
        final patchBody = jsonDecode(patchCall.body!) as Map<String, dynamic>;
        expect(patchBody['sortOrder'], 1);
        expect(patchBody['isActive'], isTrue);
        expect(patchBody.containsKey('title'), isFalse);
        expect(patchBody.containsKey('linkUrl'), isFalse);
        expect(patchBody.containsKey('imageUrl'), isFalse);

        final withText = BannerModel(
          id: 'b-with-text',
          title: 'Old Title',
          linkUrl: 'https://esouqstore.com/old',
          imageUrl: existing.imageUrl,
          sortOrder: 0,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: BannerFormDialog(
                bannerRepository: repo,
                initialBanner: withText,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const Key('banner_title_field')), '');
        await tester.enterText(
          find.byKey(const Key('banner_link_url_field')),
          '',
        );
        await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();

        final clearBody =
            jsonDecode(transport.calls.last.body!) as Map<String, dynamic>;
        expect(clearBody['title'], isNull);
        expect(clearBody['linkUrl'], isNull);
      },
    );

    test('ApiClient surfaces Zod error.details field validation messages clearly', () async {
      final transport = _MockBannerTransport()
        ..statusCode = 400
        ..responseBody = jsonEncode({
          'error': {
            'code': 'INVALID_INPUT',
            'message': 'Validation failed',
            'details': [
              {'field': 'linkUrl', 'message': 'Invalid url'},
            ],
          },
        });
      final apiClient = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com',
        transport: transport,
      );
      final repo = BannerRepositoryImpl(
        apiClient: apiClient,
        cache: BannerImageCache.instance,
      );

      final res = await repo.updateBanner(bannerId: 'b-1', sortOrder: 1);
      expect(res.isFailure, isTrue);
      expect(
        res.failureOrNull?.message,
        'Validation failed (linkUrl: Invalid url)',
      );
    });

    testWidgets(
      'rejects negative sortOrder locally before calling PATCH',
      (tester) async {
        final repo = _FakeBannerRepository();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: BannerFormDialog(
                bannerRepository: repo,
                initialBanner: const BannerModel(
                  id: 'b-1',
                  imageUrl: 'https://cdn.esouqstore.com/a.png',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('banner_sort_order_field')),
          '-1',
        );
        await tester.ensureVisible(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_submit_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Sort order must be 0 or greater'), findsOneWidget);
        expect(repo.updateCalled, isFalse);
      },
    );
  });

  group('StoreDashboardScreen role isolation for Brand Icon & Store Banners', () {
    UserModel makeUser(UserRole role) => UserModel(
      id: 'u-1',
      fullName: 'Store User',
      phoneNumber: '+966500000001',
      role: role,
      storeId: 'store-1',
    );

    testWidgets('Store Manager sees Store Brand Icon & Store Banners management; Staff does not', (
      tester,
    ) async {
      final bannerRepo = _FakeBannerRepository()
        ..publicBanners = [
          const BannerModel(
            id: 'sb-active',
            storeId: 'store-1',
            title: 'Store Only Promo',
            imageUrl: 'https://cdn.esouqstore.com/sb.png',
            isActive: true,
          ),
        ];

      // 1. Store Manager
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: StoreShell(
            key: const ValueKey('manager_shell'),
            initialUser: makeUser(UserRole.storeManager),
            authRepository: _StubAuthRepo(),
            ordersRepository: _StubOrdersRepo(),
            productsRepository: _StubProductsRepo(),
            categoriesRepository: _StubCategoriesRepo(),
            bannerRepository: bannerRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(bannerRepo.lastRequestedStoreId, 'store-1');
      expect(
        find.byKey(const Key('store_dashboard_banners_store-1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('store_upload_icon_tile')), findsOneWidget);
      expect(
        find.byKey(const Key('store_manage_banners_tile')),
        findsOneWidget,
      );

      // 2. Store Staff sees store banners carousel, NOT manager controls
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: StoreShell(
            key: const ValueKey('staff_shell'),
            initialUser: makeUser(UserRole.storeStaff),
            authRepository: _StubAuthRepo(),
            ordersRepository: _StubOrdersRepo(),
            productsRepository: _StubProductsRepo(),
            categoriesRepository: _StubCategoriesRepo(),
            bannerRepository: bannerRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('store_dashboard_banners_store-1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('store_upload_icon_tile')), findsNothing);
      expect(find.byKey(const Key('store_manage_banners_tile')), findsNothing);
    });

    testWidgets(
      'StoreDashboardScreen refreshes BannerCarousel after returning from Store Banners management',
      (tester) async {
        final repo = _FakeBannerRepository()
          ..publicBanners = [
            BannerModel(
              id: 'b-old',
              storeId: 'store-1',
              title: 'Initial First',
              imageUrl: 'https://cdn.esouqstore.com/1.png',
              sortOrder: 0,
              createdAt: DateTime.utc(2026, 12, 20),
            ),
            BannerModel(
              id: 'b-promoted',
              storeId: 'store-1',
              title: 'Later Promoted',
              imageUrl: 'https://cdn.esouqstore.com/2.png',
              sortOrder: 2,
              createdAt: DateTime.utc(2026, 12, 22),
            ),
          ];
        repo.managedBanners = List.of(repo.publicBanners);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: StoreScope(
              ordersRepository: _StubOrdersRepo(),
              productsRepository: _StubProductsRepo(),
              categoriesRepository: _StubCategoriesRepo(),
              bannerRepository: repo,
              authRepository: _StubAuthRepo(),
              currentUser: makeUser(UserRole.storeManager),
              storeId: 'store-1',
              child: StoreDashboardScreen(
                storeId: 'store-1',
                ordersRepository: _StubOrdersRepo(),
                productsRepository: _StubProductsRepo(),
                bannerRepository: repo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('banner_slide_b-old')), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('store_manage_banners_tile')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('store_manage_banners_tile')));
        await tester.pumpAndSettle();

        repo.publicBanners = [
          BannerModel(
            id: 'b-old',
            storeId: 'store-1',
            title: 'Initial First',
            imageUrl: 'https://cdn.esouqstore.com/1.png',
            sortOrder: 5,
            createdAt: DateTime.utc(2026, 12, 20),
          ),
          BannerModel(
            id: 'b-promoted',
            storeId: 'store-1',
            title: 'Later Promoted',
            imageUrl: 'https://cdn.esouqstore.com/2.png',
            sortOrder: 0,
            createdAt: DateTime.utc(2026, 12, 22),
          ),
        ];

        await tester.pageBack();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('banner_slide_b-promoted')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Banner upload format restrictions (JPEG/PNG/WebP only)', () {
    test('rejects GIF filename and spoofed GIF bytes before sending HTTP upload', () async {
      final transport = _MockBannerTransport();
      final apiClient = DefaultApiClient(
        baseUrl: 'https://api.esouqstore.com',
        transport: transport,
      );
      final repo = BannerRepositoryImpl(
        apiClient: apiClient,
        cache: BannerImageCache.instance,
      );

      final gifRes = await repo.uploadBannerImage(
        fileBytes: _kAnimated2FrameGif,
        fileName: 'promo.gif',
      );
      expect(gifRes.isFailure, isTrue);
      expect(gifRes.failureOrNull?.message, contains('GIF uploads are not supported'));
      expect(gifRes.failureOrNull?.message, contains('JPEG, PNG, and WebP'));
      expect(transport.calls, isEmpty);

      final spoofedRes = await repo.uploadBannerImage(
        storeId: 'store-1',
        fileBytes: _kAnimated2FrameGif,
        fileName: 'spoofed.png',
      );
      expect(spoofedRes.isFailure, isTrue);
      expect(spoofedRes.failureOrNull?.message, contains('GIF uploads are not supported'));
      expect(transport.calls, isEmpty);
    });

    testWidgets(
      'BannerFormDialog advertises JPEG/PNG/WebP only and blocks GIF upload before API call',
      (tester) async {
        final repo = _FakeBannerRepository();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: BannerFormDialog(
                storeId: 'store-1',
                bannerRepository: repo,
                onPickImage: () async => SelectedImageFile(
                  name: 'promo.gif',
                  bytes: _kAnimated2FrameGif,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Upload Banner Image (JPEG/PNG/WebP, max 5 MB)'),
          findsOneWidget,
        );
        expect(find.textContaining('GIF'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const Key('banner_upload_image_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('banner_upload_image_btn')));
        await tester.pumpAndSettle();

        expect(repo.uploadCalled, isFalse);
        expect(find.byKey(const Key('banner_form_error')), findsOneWidget);
        expect(find.textContaining('GIF uploads are not supported'), findsOneWidget);
        expect(find.byKey(const Key('banner_retry_upload_btn')), findsNothing);
      },
    );
  });
}
