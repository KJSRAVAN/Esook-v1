import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import 'csv_file_picker_stub.dart'
    if (dart.library.io) 'csv_file_picker_io.dart';

/// Raw file metadata and bytes returned by the cross-platform picker.
class PickedPlatformFile {
  final String name;
  final List<int> bytes;

  const PickedPlatformFile({
    required this.name,
    required this.bytes,
  });
}

/// Detects common raster/animated image extensions from file header magic bytes
/// when a platform content provider supplies a display name without an extension
/// or when validating uploaded image bytes before sending to the backend.
String? detectImageExtensionFromBytes(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'webp';
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61) {
    return 'gif';
  }
  return null;
}

/// Opens the native OS / browser file picker via `file_picker`, reads file bytes
/// cleanly across Android, Desktop, and Web, and enforces [allowedExtensions].
Future<PickedPlatformFile?> pickValidatedPlatformFile({
  required String dialogTitle,
  required FileType primaryType,
  required List<String> allowedExtensions,
  required String unsupportedMessage,
  FileType fallbackType = FileType.any,
  bool allowMagicByteImageDetection = false,
}) async {
  FilePickerResult? result;
  try {
    result = await FilePicker.pickFiles(
      dialogTitle: dialogTitle,
      type: primaryType,
      allowedExtensions: primaryType == FileType.custom ? allowedExtensions : null,
      allowMultiple: false,
      withData: true,
    );
  } on PlatformException {
    // Some Android document/media providers fail with filtered types; fall back to
    // generic selection and enforce the file extension explicitly below.
    result = await FilePicker.pickFiles(
      dialogTitle: dialogTitle,
      type: fallbackType,
      allowMultiple: false,
      withData: true,
    );
  }

  if (result == null || result.files.isEmpty) {
    return null;
  }

  final picked = result.files.first;
  var fileName = picked.name.trim();
  List<int>? bytes = picked.bytes;
  if ((bytes == null || bytes.isEmpty) && picked.path != null) {
    bytes = await readFileBytesImpl(picked.path!);
  }

  if (bytes == null) {
    throw const FormatException('Unable to read bytes from the selected file.');
  }

  final lowerName = fileName.toLowerCase();
  var matchesExtension = allowedExtensions.any(
    (ext) => lowerName.endsWith('.${ext.toLowerCase()}'),
  );

  if (!matchesExtension && allowMagicByteImageDetection) {
    final detectedExt = detectImageExtensionFromBytes(bytes);
    if (detectedExt != null &&
        allowedExtensions.any((ext) => ext.toLowerCase() == detectedExt)) {
      final baseName = fileName.isEmpty ? 'image' : fileName;
      fileName = '$baseName.$detectedExt';
      matchesExtension = true;
    }
  }

  if (!matchesExtension) {
    throw FormatException(unsupportedMessage);
  }

  return PickedPlatformFile(name: fileName, bytes: bytes);
}
