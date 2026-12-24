import '../../../../core/cache/banner_image_cache.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/file_picker/image_upload_helper.dart';
import '../../../../core/utils/result.dart';
import '../../domain/models/banner_model.dart';
import '../../domain/repositories/banner_repository.dart';

/// Concrete [BannerRepository] handling both global and per-store endpoints uniformly.
class BannerRepositoryImpl implements BannerRepository {
  final ApiClient _apiClient;
  final BannerImageCache? _cache;

  const BannerRepositoryImpl({
    required ApiClient apiClient,
    BannerImageCache? cache,
  }) : _apiClient = apiClient,
       _cache = cache;

  BannerImageCache get _effectiveCache => _cache ?? BannerImageCache.instance;

  String _basePath(String? storeId) {
    final clean = storeId?.trim();
    if (clean != null && clean.isNotEmpty) {
      return '/stores/$clean/banners';
    }
    return '/banners';
  }

  @override
  Future<Result<List<BannerModel>>> getPublicBanners({String? storeId}) =>
      _fetchList(_basePath(storeId));

  @override
  Future<Result<List<BannerModel>>> getManagedBanners({String? storeId}) =>
      _fetchList('${_basePath(storeId)}/manage');

  Future<Result<List<BannerModel>>> _fetchList(String path) async {
    try {
      final response = await _apiClient.get<dynamic>(path);
      final dynamic rawData = response.data;
      final List<dynamic> rawList;
      if (rawData is List) {
        rawList = rawData;
      } else if (rawData is Map<String, dynamic>) {
        rawList =
            (rawData['banners'] ?? rawData['data'] ?? rawData['value'])
                as List<dynamic>? ??
            const [];
      } else {
        rawList = const [];
      }

      final banners = BannerModel.sortForDisplay(
        rawList.whereType<Map<String, dynamic>>().map(BannerModel.fromJson),
      );
      return Result.success(banners);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to load banners: $e'),
      );
    }
  }

  @override
  Future<Result<String>> uploadBannerImage({
    String? storeId,
    required List<int> fileBytes,
    required String fileName,
  }) {
    return ImageUploadHelper.uploadImage(
      apiClient: _apiClient,
      endpoint: '${_basePath(storeId)}/upload-image',
      fileBytes: fileBytes,
      fileName: fileName,
      responseKeys: const ['imageUrl', 'image_url', 'url'],
      extensions: ImageUploadHelper.bannerAllowedExtensions,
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
    try {
      final body = <String, dynamic>{
        'imageUrl': imageUrl.trim(),
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
        if (linkUrl != null && linkUrl.trim().isNotEmpty)
          'linkUrl': linkUrl.trim(),
        'sortOrder': sortOrder,
        'isActive': isActive,
        if (startsAt != null) 'startsAt': startsAt.toUtc().toIso8601String(),
        if (endsAt != null) 'endsAt': endsAt.toUtc().toIso8601String(),
      };

      final response = await _apiClient.post<dynamic>(
        _basePath(storeId),
        body: body,
        timeout: const Duration(seconds: 60),
      );
      final banner = _parseSingleBanner(response.data);
      await _effectiveCache.invalidate(banner.imageUrl);
      return Result.success(banner);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to create banner: $e'),
      );
    }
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
    try {
      final cleanTitle = title?.trim();
      final cleanLink = linkUrl?.trim();
      final body = <String, dynamic>{
        if (imageUrl != null && imageUrl.trim().isNotEmpty)
          'imageUrl': imageUrl.trim(),
        if (clearTitle)
          'title': null
        else if (cleanTitle != null && cleanTitle.isNotEmpty)
          'title': cleanTitle,
        if (clearLinkUrl)
          'linkUrl': null
        else if (cleanLink != null && cleanLink.isNotEmpty)
          'linkUrl': cleanLink,
        if (sortOrder != null) 'sortOrder': sortOrder,
        if (isActive != null) 'isActive': isActive,
        if (clearStartsAt)
          'startsAt': null
        else if (startsAt != null)
          'startsAt': startsAt.toUtc().toIso8601String(),
        if (clearEndsAt)
          'endsAt': null
        else if (endsAt != null)
          'endsAt': endsAt.toUtc().toIso8601String(),
      };

      final response = await _apiClient.patch<dynamic>(
        '${_basePath(storeId)}/$bannerId',
        body: body,
        timeout: const Duration(seconds: 60),
      );
      final banner = _parseSingleBanner(response.data);
      await _effectiveCache.invalidate(
        banner.imageUrl,
        cacheVersion: banner.cacheVersion,
      );
      return Result.success(banner);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to update banner: $e'),
      );
    }
  }

  @override
  Future<Result<void>> deleteBanner({
    String? storeId,
    required String bannerId,
  }) async {
    try {
      await _apiClient.delete<dynamic>('${_basePath(storeId)}/$bannerId');
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to delete banner: $e'),
      );
    }
  }

  BannerModel _parseSingleBanner(dynamic rawData) {
    if (rawData is Map<String, dynamic>) {
      if (rawData['banner'] is Map<String, dynamic>) {
        return BannerModel.fromJson(rawData['banner'] as Map<String, dynamic>);
      }
      if (rawData['data'] is Map<String, dynamic>) {
        return BannerModel.fromJson(rawData['data'] as Map<String, dynamic>);
      }
      return BannerModel.fromJson(rawData);
    }
    return const BannerModel(id: '', imageUrl: '');
  }
}
