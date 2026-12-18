import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../domain/models/admin_area_model.dart';

/// Shared delivery area dropdown backed by live `GET /stores/areas` records.
class StoreAreaDropdownField extends StatelessWidget {
  final Key dropdownKey;
  final List<AdminAreaModel> areas;
  final String? selectedAreaId;
  final bool isLoading;
  final bool isEnabled;
  final String? errorMessage;
  final VoidCallback onRetry;
  final ValueChanged<String?> onChanged;

  const StoreAreaDropdownField({
    super.key,
    required this.dropdownKey,
    required this.areas,
    required this.selectedAreaId,
    required this.isLoading,
    required this.isEnabled,
    required this.errorMessage,
    required this.onRetry,
    required this.onChanged,
  });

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

    final validSelection = areas.any((area) => area.id == selectedAreaId)
        ? selectedAreaId
        : null;

    return DropdownButtonFormField<String>(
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
      items: areas
          .map(
            (area) => DropdownMenuItem<String>(
              value: area.id,
              child: Text(
                area.name,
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
    );
  }
}
