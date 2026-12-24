import '../../error/exceptions.dart';
import '../../error/failures.dart';
import '../../network/api_client.dart';
import '../result.dart';
import 'file_picker_helper.dart';

/// Shared validation + multipart upload helper for 5 MB image assets.
abstract final class ImageUploadHelper {
  static const int maxBytes = 5 * 1024 * 1024;
  static const Set<String> allowedExtensions = {'jpg', 'jpeg', 'png', 'webp'};
  static const Set<String> bannerAllowedExtensions = allowedExtensions;

  /// Validates extension, magic bytes, & size before upload. Returns an error message or null.
  static String? validateImage({
    required String fileName,
    required List<int> fileBytes,
    Set<String> extensions = allowedExtensions,
  }) {
    if (fileBytes.isEmpty) {
      return 'Selected image file is empty.';
    }
    if (fileBytes.length > maxBytes) {
      return 'Selected image exceeds the 5 MB limit.';
    }
    final lower = fileName.trim().toLowerCase();
    final dotIndex = lower.lastIndexOf('.');
    final ext = dotIndex >= 0 ? lower.substring(dotIndex + 1) : '';
    final detectedMagicExt = detectImageExtensionFromBytes(fileBytes);
    final isGif = ext == 'gif' || detectedMagicExt == 'gif';
    if (isGif && !extensions.contains('gif')) {
      return 'GIF uploads are not supported yet. Only JPEG, PNG, and WebP images are allowed.';
    }
    if (!extensions.contains(ext)) {
      final supportsGif = extensions.contains('gif');
      return supportsGif
          ? 'Unsupported image format. Please use JPEG, PNG, WebP, or GIF.'
          : 'Unsupported image format. Please use JPEG, PNG, or WebP.';
    }
    return null;
  }

  /// Uploads a multipart image file (`fileField: 'file'`) to [endpoint] and
  /// extracts the returned URL from any of [responseKeys].
  ///
  /// Uses a 120-second upload timeout by default so multi-megabyte uploads over
  /// mobile networks do not share short API request timeouts.
  static Future<Result<String>> uploadImage({
    required ApiClient apiClient,
    required String endpoint,
    required List<int> fileBytes,
    required String fileName,
    List<String> responseKeys = const ['imageUrl', 'iconUrl', 'url'],
    Set<String> extensions = allowedExtensions,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final validationError = validateImage(
      fileName: fileName,
      fileBytes: fileBytes,
      extensions: extensions,
    );
    if (validationError != null) {
      return Result.failure(ValidationFailure(message: validationError));
    }

    try {
      final response = await apiClient.postMultipart<dynamic>(
        endpoint,
        fileBytes: fileBytes,
        filename: fileName.trim(),
        fileField: 'file',
        timeout: timeout,
      );

      final url = _extractUrl(response.data, responseKeys);
      if (url == null || url.isEmpty) {
        return Result.failure(
          const ServerFailure(
            message: 'Upload succeeded but server response missed image URL.',
          ),
        );
      }
      return Result.success(url);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to upload image: $e'),
      );
    }
  }

  static String? _extractUrl(dynamic rawData, List<String> keys) {
    if (rawData is! Map<String, dynamic>) return null;
    final candidates = <Map<String, dynamic>>[
      rawData,
      if (rawData['data'] is Map<String, dynamic>)
        rawData['data'] as Map<String, dynamic>,
      if (rawData['store'] is Map<String, dynamic>)
        rawData['store'] as Map<String, dynamic>,
      if (rawData['banner'] is Map<String, dynamic>)
        rawData['banner'] as Map<String, dynamic>,
    ];
    for (final map in candidates) {
      for (final key in keys) {
        final value = map[key];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
      }
    }
    return null;
  }
}
