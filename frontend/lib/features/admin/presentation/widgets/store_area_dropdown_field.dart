import 'package:flutter/material.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/result.dart';
import '../../domain/models/admin_area_model.dart';
import '../../domain/repositories/admin_stores_repository.dart';

/// Predefined Saudi Arabia cities available during store creation & editing.
const List<String> kPredefinedSaudiCities = [
  'Riyadh',
  'Jeddah',
  'Makkah',
  'Madinah',
  'Dammam',
  'Al Khobar',
  'Dhahran',
  'Taif',
  'Tabuk',
  'Abha',
  'Khamis Mushait',
  'Jubail',
  'Yanbu',
  'Hail',
  'Jazan',
  'Najran',
  'Al Ahsa',
];

/// Shared delivery area dropdown backed by live `GET /stores/areas` records,
/// expanded Saudi cities, and a manual city/area entry option (`POST /stores/areas`).
class StoreAreaDropdownField extends StatelessWidget {
  static const String manualOptionValue = '__manual__';
  static const String predefinedCityPrefix = '__city__:';

  final Key dropdownKey;
  final Key? manualFieldKey;
  final List<AdminAreaModel> areas;
  final String? selectedAreaId;
  final TextEditingController? manualAreaController;
  final bool isLoading;
  final bool isEnabled;
  final String? errorMessage;
  final VoidCallback onRetry;
  final ValueChanged<String?> onChanged;

  const StoreAreaDropdownField({
    super.key,
    required this.dropdownKey,
    this.manualFieldKey,
    required this.areas,
    required this.selectedAreaId,
    this.manualAreaController,
    required this.isLoading,
    required this.isEnabled,
    required this.errorMessage,
    required this.onRetry,
    required this.onChanged,
  });

  /// Combines live backend areas with predefined Saudi cities (deduplicated)
  /// plus the manual entry option at the end.
  static List<({String value, String label})> buildDropdownOptions(
    List<AdminAreaModel> liveAreas,
  ) {
    final options = <({String value, String label})>[];
    final seenNames = <String>{};

    for (final area in liveAreas) {
      final cleanName = area.name.trim();
      if (area.id.trim().isEmpty || cleanName.isEmpty) continue;
      seenNames.add(cleanName.toLowerCase());
      options.add((value: area.id, label: cleanName));
    }

    for (final city in kPredefinedSaudiCities) {
      if (seenNames.add(city.toLowerCase())) {
        options.add((value: '$predefinedCityPrefix$city', label: city));
      }
    }

    options.add((value: manualOptionValue, label: 'Other (Enter manually)'));
    return options;
  }

  /// Matches any candidate ID or case-insensitive area name against live [areas].
  static String? resolveMatchingAreaId(
    List<AdminAreaModel> areas,
    List<String?> candidates,
  ) {
    for (final candidate in candidates) {
      final trimmed = candidate?.trim();
      if (trimmed == null || trimmed.isEmpty) continue;

      for (final area in areas) {
        if (area.id == trimmed) return area.id;
      }
      final lower = trimmed.toLowerCase();
      for (final area in areas) {
        if (area.name.trim().toLowerCase() == lower) return area.id;
      }
    }
    return null;
  }

  /// Resolves [selectedValue] (and optional [manualEntryText]) to a live backend
  /// `areaId` CUID, creating the area via `POST /stores/areas` when needed.
  static Future<Result<String>> resolveAreaIdForSelection({
    required AdminStoresRepository repository,
    required List<AdminAreaModel> loadedAreas,
    required String? selectedValue,
    String? manualEntryText,
  }) async {
    final rawSelection = selectedValue?.trim() ?? '';
    if (rawSelection.isEmpty) {
      return Result.failure(
        const ValidationFailure(message: 'Please select a delivery area'),
      );
    }

    final String targetName;
    if (rawSelection == manualOptionValue) {
      targetName = manualEntryText?.trim() ?? '';
      if (targetName.isEmpty) {
        return Result.failure(
          const ValidationFailure(message: 'Please enter a city or area name'),
        );
      }
      if (targetName.length < 2) {
        return Result.failure(
          const ValidationFailure(
            message: 'City or area name must be at least 2 characters',
          ),
        );
      }
    } else if (rawSelection.startsWith(predefinedCityPrefix)) {
      targetName = rawSelection.substring(predefinedCityPrefix.length).trim();
    } else {
      return Result.success(rawSelection);
    }

    final existingMatch = resolveMatchingAreaId(loadedAreas, [targetName]);
    if (existingMatch != null) {
      return Result.success(existingMatch);
    }

    final createRes = await repository.createArea(name: targetName);
    if (createRes.isSuccess) {
      final created = createRes.dataOrNull!;
      if (created.id.trim().isNotEmpty) {
        return Result.success(created.id.trim());
      }
    }

    // If creation conflicted (area created concurrently), re-fetch areas and match by name.
    final failure = createRes.failureOrNull;
    if (failure is ConflictFailure) {
      final refreshRes = await repository.getAreas();
      if (refreshRes.isSuccess) {
        final refreshedMatch = resolveMatchingAreaId(
          refreshRes.dataOrNull ?? const [],
          [targetName],
        );
        if (refreshedMatch != null) {
          return Result.success(refreshedMatch);
        }
      }
    }

    return Result.failure(
      failure ??
          const ServerFailure(
            message: 'Unable to register selected delivery area',
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return InputDecorator(
        decoration: InputDecoration(
          labelText: 'Delivery Area',
          prefixIcon: const Icon(Icons.location_on_outlined, size: 20),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.spacingMd,
            vertical: AppDimensions.spacingSm,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
            borderSide: const BorderSide(color: AppColors.borderStrong),
          ),
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: AppDimensions.spacingSm),
            Expanded(
              child: Text(
                'Loading delivery areas...',
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (errorMessage != null) {
      return Container(
        padding: const EdgeInsets.all(AppDimensions.spacingSm),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
          border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: AppColors.error, size: 18),
            const SizedBox(width: AppDimensions.spacingXs),
            Expanded(
              child: Text(
                errorMessage!,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
              ),
            ),
            TextButton(
              onPressed: isEnabled ? onRetry : null,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final options = buildDropdownOptions(areas);
    final validSelection = options.any((o) => o.value == selectedAreaId)
        ? selectedAreaId
        : null;
    final isManualSelected = validSelection == manualOptionValue;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          key: dropdownKey,
          initialValue: validSelection,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Delivery Area',
            hintText: 'Select delivery area',
            prefixIcon: const Icon(Icons.location_on_outlined, size: 20),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.spacingMd,
              vertical: AppDimensions.spacingSm,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              borderSide: const BorderSide(color: AppColors.borderStrong),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              borderSide: const BorderSide(color: AppColors.borderStrong),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              borderSide: const BorderSide(color: AppColors.primary, width: 2),
            ),
          ),
          items: options
              .map(
                (option) => DropdownMenuItem<String>(
                  value: option.value,
                  child: Text(
                    option.label,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: isEnabled ? onChanged : null,
          validator: (val) {
            if (val == null || val.isEmpty) {
              return 'Please select a delivery area';
            }
            return null;
          },
        ),
        if (isManualSelected && manualAreaController != null) ...[
          const SizedBox(height: AppDimensions.spacingSm),
          TextFormField(
            key: manualFieldKey,
            controller: manualAreaController,
            enabled: isEnabled,
            maxLength: 100,
            decoration: InputDecoration(
              labelText: 'City / Area Name',
              hintText: 'Enter city or area name',
              prefixIcon: const Icon(Icons.edit_location_alt_outlined, size: 20),
              counterText: '',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.spacingMd,
                vertical: AppDimensions.spacingSm,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                borderSide: const BorderSide(color: AppColors.borderStrong),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                borderSide: const BorderSide(color: AppColors.borderStrong),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                borderSide: const BorderSide(color: AppColors.primary, width: 2),
              ),
            ),
            validator: (val) {
              final trimmed = val?.trim() ?? '';
              if (trimmed.isEmpty) {
                return 'Please enter a city or area name';
              }
              if (trimmed.length < 2) {
                return 'City or area name must be at least 2 characters';
              }
              return null;
            },
          ),
        ],
      ],
    );
  }
}
