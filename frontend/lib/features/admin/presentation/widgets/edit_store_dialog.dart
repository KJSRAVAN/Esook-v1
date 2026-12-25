import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/saudi_phone_helper.dart';
import '../../../auth/presentation/widgets/auth_primary_button.dart';
import '../../../auth/presentation/widgets/auth_text_field.dart';
import '../../domain/models/admin_area_model.dart';
import '../../domain/models/admin_store_model.dart';
import '../../domain/repositories/admin_stores_repository.dart';
import 'store_area_dropdown_field.dart';

/// Modal dialog for Super Admin to edit an existing Store.
class EditStoreDialog extends StatefulWidget {
  final AdminStoreModel store;
  final AdminStoresRepository storesRepository;

  const EditStoreDialog({
    super.key,
    required this.store,
    required this.storesRepository,
  });

  static Future<AdminStoreModel?> show(
    BuildContext context, {
    required AdminStoreModel store,
    required AdminStoresRepository storesRepository,
  }) {
    return showDialog<AdminStoreModel>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) =>
          EditStoreDialog(store: store, storesRepository: storesRepository),
    );
  }

  @override
  State<EditStoreDialog> createState() => _EditStoreDialogState();
}

class _EditStoreDialogState extends State<EditStoreDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _addressController;
  late final TextEditingController _phoneController;
  final TextEditingController _manualAreaController = TextEditingController();
  late bool _isActive;

  List<AdminAreaModel> _areas = const [];
  bool _isLoadingAreas = true;
  String? _areasErrorMessage;
  String? _selectedAreaId;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.store.name);
    _addressController = TextEditingController(
      text: widget.store.address ?? '',
    );
    _phoneController = TextEditingController(text: widget.store.phone ?? '');
    _isActive = widget.store.isActive;
    _loadAreas();
  }

  Future<void> _loadAreas() async {
    setState(() {
      _isLoadingAreas = true;
      _areasErrorMessage = null;
    });

    final result = await widget.storesRepository.getAreas();
    if (!mounted) return;

    if (result.isSuccess) {
      final fetched = result.dataOrNull ?? const [];
      final matchedAreaId = StoreAreaDropdownField.resolveMatchingAreaId(
        fetched,
        [
          _selectedAreaId,
          widget.store.areaId,
          widget.store.areaName,
          widget.store.area,
        ],
      );
      setState(() {
        _areas = fetched;
        _isLoadingAreas = false;
        _selectedAreaId = matchedAreaId;
        _areasErrorMessage = null;
      });
    } else {
      setState(() {
        _isLoadingAreas = false;
        _areasErrorMessage =
            result.failureOrNull?.message ?? 'Failed to load delivery areas';
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _manualAreaController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    final resolvedAreaResult =
        await StoreAreaDropdownField.resolveAreaIdForSelection(
          repository: widget.storesRepository,
          loadedAreas: _areas,
          selectedValue: _selectedAreaId,
          manualEntryText: _manualAreaController.text,
        );
    if (!mounted) return;

    if (resolvedAreaResult.isFailure) {
      setState(() {
        _isSubmitting = false;
        _errorMessage =
            resolvedAreaResult.failureOrNull?.message ??
            'Please select a delivery area';
      });
      return;
    }

    final resolvedAreaId = resolvedAreaResult.dataOrNull!;
    final name = _nameController.text.trim();
    final address = _addressController.text.trim();
    final rawPhone = _phoneController.text.trim();
    final normalizedPhone = rawPhone.isNotEmpty
        ? SaudiPhoneHelper.normalizeStorePhone(rawPhone)
        : null;

    final result = await widget.storesRepository.updateStore(
      storeId: widget.store.id,
      name: name,
      areaId: resolvedAreaId,
      address: address.isNotEmpty ? address : null,
      phone: normalizedPhone,
      isActive: _isActive,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() => _isSubmitting = false);
      Navigator.of(context).pop(result.dataOrNull);
    } else {
      setState(() {
        _isSubmitting = false;
        _errorMessage =
            result.failureOrNull?.message ?? 'Failed to update store';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingLg),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primaryLight,
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusSm,
                              ),
                            ),
                            child: const Icon(
                              Icons.edit_location_alt_rounded,
                              color: AppColors.primaryDark,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: AppDimensions.spacingSm),
                          Flexible(
                            child: Text(
                              'Edit Store',
                              style: AppTextStyles.titleMedium.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.spacingMd),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_errorMessage != null)
                          Container(
                            padding: const EdgeInsets.all(
                              AppDimensions.spacingSm,
                            ),
                            margin: const EdgeInsets.only(
                              bottom: AppDimensions.spacingSm,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.error.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusSm,
                              ),
                              border: Border.all(
                                color: AppColors.error.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              _errorMessage!,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.error,
                              ),
                            ),
                          ),

                        // Store Name
                        AuthTextField(
                          key: const Key('edit_store_name_field'),
                          controller: _nameController,
                          label: 'Store Name',
                          prefixIcon: Icons.storefront_rounded,
                          enabled: !_isSubmitting,
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Please enter store name';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppDimensions.spacingSm),

                        // Delivery Area Dropdown (live GET /stores/areas + Saudi cities + manual entry)
                        StoreAreaDropdownField(
                          dropdownKey: const Key('edit_store_area_dropdown'),
                          manualFieldKey: const Key(
                            'edit_store_manual_area_field',
                          ),
                          areas: _areas,
                          selectedAreaId: _selectedAreaId,
                          manualAreaController: _manualAreaController,
                          isLoading: _isLoadingAreas,
                          isEnabled: !_isSubmitting,
                          errorMessage: _areasErrorMessage,
                          onRetry: _loadAreas,
                          onChanged: (val) =>
                              setState(() => _selectedAreaId = val),
                        ),
                        const SizedBox(height: AppDimensions.spacingSm),

                        // Address
                        AuthTextField(
                          key: const Key('edit_store_address_field'),
                          controller: _addressController,
                          label: 'Address',
                          prefixIcon: Icons.map_outlined,
                          enabled: !_isSubmitting,
                        ),
                        const SizedBox(height: AppDimensions.spacingSm),

                        // Phone
                        AuthTextField(
                          key: const Key('edit_store_phone_field'),
                          controller: _phoneController,
                          label: 'Phone',
                          prefixIcon: Icons.phone_outlined,
                          keyboardType: TextInputType.phone,
                          enabled: !_isSubmitting,
                          validator: SaudiPhoneHelper.validateStorePhone,
                        ),
                        const SizedBox(height: AppDimensions.spacingSm),

                        // Active Switch
                        SwitchListTile(
                          key: const Key('edit_store_active_switch'),
                          value: _isActive,
                          activeThumbColor: AppColors.primary,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Store Active Status'),
                          subtitle: Text(
                            _isActive
                                ? 'Store is open and visible to customers'
                                : 'Store is disabled and hidden from customers',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          onChanged: _isSubmitting
                              ? null
                              : (val) => setState(() => _isActive = val),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppDimensions.spacingMd),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cancelButton = TextButton(
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    );
                    final submitCallback =
                        (_isLoadingAreas || _areasErrorMessage != null)
                        ? null
                        : _handleSubmit;

                    if (constraints.maxWidth >= 340) {
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          cancelButton,
                          const SizedBox(width: AppDimensions.spacingSm),
                          AuthPrimaryButton(
                            key: const Key('submit_edit_store_button'),
                            label: 'Save Changes',
                            width: 240,
                            isLoading: _isSubmitting,
                            onPressed: submitCallback,
                          ),
                        ],
                      );
                    }

                    if (constraints.maxWidth >= 310) {
                      return Row(
                        children: [
                          cancelButton,
                          const SizedBox(width: AppDimensions.spacingSm),
                          Expanded(
                            child: AuthPrimaryButton(
                              key: const Key('submit_edit_store_button'),
                              label: 'Save Changes',
                              width: double.infinity,
                              isLoading: _isSubmitting,
                              onPressed: submitCallback,
                            ),
                          ),
                        ],
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AuthPrimaryButton(
                          key: const Key('submit_edit_store_button'),
                          label: 'Save Changes',
                          width: double.infinity,
                          isLoading: _isSubmitting,
                          onPressed: submitCallback,
                        ),
                        const SizedBox(height: AppDimensions.spacingSm),
                        cancelButton,
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
