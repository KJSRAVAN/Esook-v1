import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../../../features/admin/presentation/widgets/admin_csv_import_dialog.dart';
import 'file_picker_helper.dart';

/// Optional test hook for deterministically exercising [pickCsvFile] in widget tests.
@visibleForTesting
Future<SelectedCsvFile?> Function()? csvFilePickerOverride;

/// Opens the browser (Web) or native OS file picker (Android/iOS/Desktop)
/// to select a `.csv` file.
///
/// Returns `null` when the user cancels selection. Throws [FormatException]
/// if the selected file is not a `.csv` or its bytes cannot be read.
Future<SelectedCsvFile?> pickCsvFile() async {
  if (csvFilePickerOverride != null) {
    return csvFilePickerOverride!();
  }

  final picked = await pickValidatedPlatformFile(
    dialogTitle: 'Select Product Catalog CSV',
    primaryType: FileType.custom,
    allowedExtensions: const ['csv'],
    unsupportedMessage:
        'Unsupported file selected. Please choose a .csv file.',
  );
  if (picked == null) {
    return null;
  }

  return SelectedCsvFile(name: picked.name, bytes: picked.bytes);
}
