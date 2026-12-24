import '../../../../core/utils/result.dart';
import '../models/banner_model.dart';

/// Unified repository contract for both Global (`storeId == null`) and
/// Per-Store (`storeId != null`) banners.
abstract interface class BannerRepository {
  /// Public active banners: `GET /banners` or `GET /stores/:storeId/banners`.
  Future<Result<List<BannerModel>>> getPublicBanners({String? storeId});

  /// All managed banners: `GET /banners/manage` or `GET /stores/:storeId/banners/manage`.
  Future<Result<List<BannerModel>>> getManagedBanners({String? storeId});

  /// Uploads a banner image (`POST /banners/upload-image` or `POST /stores/:storeId/banners/upload-image`).
  Future<Result<String>> uploadBannerImage({
    String? storeId,
    required List<int> fileBytes,
    required String fileName,
  });

  /// Creates a global or per-store banner.
  Future<Result<BannerModel>> createBanner({
    String? storeId,
    required String imageUrl,
    String? title,
    String? linkUrl,
    int sortOrder = 0,
    bool isActive = true,
    DateTime? startsAt,
    DateTime? endsAt,
  });

  /// Updates an existing global or per-store banner.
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
  });

  /// Deletes a global or per-store banner.
  Future<Result<void>> deleteBanner({
    String? storeId,
    required String bannerId,
  });
}
