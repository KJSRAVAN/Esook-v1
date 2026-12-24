import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'file_picker_helper.dart';

/// Optional test hook for deterministically exercising [pickImageFile] in widget tests.
@visibleForTesting
Future<SelectedImageFile?> Function()? imageFilePickerOverride;

/// Representation of a picked image file with its filename and raw bytes.
class SelectedImageFile {
  final String name;
  final List<int> bytes;

  const SelectedImageFile({
    required this.name,
    required this.bytes,
  });
}

/// Opens the platform photo/file picker (Android Photo Picker / SAF & Web)
/// to select a store icon or product image (.jpg, .jpeg, .png, .webp).
///
/// Returns `null` if cancelled. Throws [FormatException] if invalid or unreadable.
Future<SelectedImageFile?> pickImageFile() async {
  if (imageFilePickerOverride != null) {
    return imageFilePickerOverride!();
  }

  final picked = await pickValidatedPlatformFile(
    dialogTitle: 'Select Product Image',
    primaryType: FileType.image,
    allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
    unsupportedMessage:
        'Unsupported image selected. Please choose a JPG, PNG, or WEBP file.',
    allowMagicByteImageDetection: true,
  );
  if (picked == null) {
    return null;
  }

  return SelectedImageFile(name: picked.name, bytes: picked.bytes);
}

/// Opens the platform photo/file picker to select a banner image
/// (.jpg, .jpeg, .png, or .webp).
Future<SelectedImageFile?> pickBannerImageFile() async {
  if (imageFilePickerOverride != null) {
    return imageFilePickerOverride!();
  }

  final picked = await pickValidatedPlatformFile(
    dialogTitle: 'Select Banner Image',
    primaryType: FileType.image,
    allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
    unsupportedMessage:
        'Unsupported banner image format. Please choose a JPEG, PNG, or WebP image (GIF uploads are not supported yet).',
    allowMagicByteImageDetection: true,
  );
  if (picked == null) {
    return null;
  }

  return SelectedImageFile(name: picked.name, bytes: picked.bytes);
}
