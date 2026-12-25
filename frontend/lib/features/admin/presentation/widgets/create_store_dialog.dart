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

/// Modal dialog for Super Admin to create a new Store.
class CreateStoreDialog extends StatefulWidget {
  final AdminStoresRepository storesRepository;

  const CreateStoreDialog({super.key, required this.storesRepository});

  static Future<AdminStoreModel?> show(
    BuildContext context, {
    required AdminStoresRepository storesRepository,
  }) {
    return showDialog<AdminStoreModel>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => CreateStoreDialog(storesRepository: storesRepository),
    );
  }

  @override
  State<CreateStoreDialog> createState() => _CreateStoreDialogState();
}

class _CreateStoreDialogState extends State<CreateStoreDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  final _manualAreaController = TextEditingController();

  List<AdminAreaModel> _areas = const [];
  bool _isLoadingAreas = true;
  String? _areasErrorMessage;
  String? _selectedAreaId;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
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
      final options = StoreAreaDropdownField.buildDropdownOptions(fetched);
      setState(() {
        _areas = fetched;
        _isLoadingAreas = false;
        _areasErrorMessage = null;
        if (!options.any((option) => option.value == _selectedAreaId)) {
          _selectedAreaId = null;
        }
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

    final result = await widget.storesRepository.createStore(
      name: name,
      areaId: resolvedAreaId,
      address: address.isNotEmpty ? address : null,
      phone: normalizedPhone,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() => _isSubmitting = false);
      Navigator.of(context).pop(result.dataOrNull);
    } else {
      setState(() {
        _isSubmitting = false;
        _errorMessage =
            result.failureOrNull?.message ?? 'Failed to create store';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCompactScreen = MediaQuery.sizeOf(context).width < 600;
    final dialogPadding = isCompactScreen
        ? AppDimensions.spacingMd
        : AppDimensions.spacingLg;

    return Dialog(
      insetPadding: isCompactScreen
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
          : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: EdgeInsets.all(dialogPadding),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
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
                                Icons.add_business_rounded,
                                color: AppColors.primaryDark,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: AppDimensions.spacingSm),
                            Flexible(
                              child: Text(
                                'Add New Store',
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.titleMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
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

                  if (_errorMessage != null)
                    Container(
                      padding: const EdgeInsets.all(AppDimensions.spacingSm),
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
                    key: const Key('store_name_field'),
                    controller: _nameController,
                    label: 'Store Name',
                    hintText: 'e.g. Fresh Mart Riyadh North',
                    prefixIcon: Icons.storefront_rounded,
                    enabled: !_isSubmitting,
                    validator: (val) {
                      if (val == null || val.trim().isEmpty) {
                        return 'Please enter store name';
                      }
                      if (val.trim().length < 2) {
                        return 'Store name must be at least 2 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppDimensions.spacingMd),

                  // Delivery Area Dropdown (live GET /stores/areas + Saudi cities + manual entry)
                  StoreAreaDropdownField(
                    dropdownKey: const Key('store_area_dropdown'),
                    manualFieldKey: const Key('store_manual_area_field'),
                    areas: _areas,
                    selectedAreaId: _selectedAreaId,
                    manualAreaController: _manualAreaController,
                    isLoading: _isLoadingAreas,
                    isEnabled: !_isSubmitting,
                    errorMessage: _areasErrorMessage,
                    onRetry: _loadAreas,
                    onChanged: (val) => setState(() => _selectedAreaId = val),
                  ),
                  const SizedBox(height: AppDimensions.spacingMd),

                  // Address
                  AuthTextField(
                    key: const Key('store_address_field'),
                    controller: _addressController,
                    label: 'Physical Address',
                    hintText: 'King Fahd Road, Al-Olaya',
                    prefixIcon: Icons.map_outlined,
                    enabled: !_isSubmitting,
                  ),
                  const SizedBox(height: AppDimensions.spacingMd),

                  // Phone
                  AuthTextField(
                    key: const Key('store_phone_field'),
                    controller: _phoneController,
                    label: 'Contact Phone',
                    hintText: '+966 11 234 5678',
                    prefixIcon: Icons.phone_outlined,
                    keyboardType: TextInputType.phone,
                    enabled: !_isSubmitting,
                    validator: SaudiPhoneHelper.validateStorePhone,
                  ),
                  const SizedBox(height: AppDimensions.spacingLg),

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
                              key: const Key('submit_store_button'),
                              label: 'Create Store',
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
                                key: const Key('submit_store_button'),
                                label: 'Create Store',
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
                            key: const Key('submit_store_button'),
                            label: 'Create Store',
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
      ),
    );
  }
}
