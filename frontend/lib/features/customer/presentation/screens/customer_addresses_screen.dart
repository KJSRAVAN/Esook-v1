import 'package:flutter/material.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/constants/storage_keys.dart';
import '../../../../core/location/address_geocoding_service.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/storage/flutter_secure_storage_impl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/repositories/customer_address_repository_impl.dart';
import '../../domain/models/customer_address_model.dart';
import '../../domain/repositories/customer_address_repository.dart';
import '../widgets/customer_scope.dart';

/// Profile management screen allowing customers to add, edit, default, and delete
/// their persisted delivery addresses (`/users/me/addresses`).
class CustomerAddressesScreen extends StatefulWidget {
  final CustomerAddressRepository? addressRepository;
  final LocationService? locationService;
  final AddressGeocodingService? geocodingService;

  const CustomerAddressesScreen({
    super.key,
    this.addressRepository,
    this.locationService,
    this.geocodingService,
  });

  @override
  State<CustomerAddressesScreen> createState() =>
      _CustomerAddressesScreenState();
}

class _CustomerAddressesScreenState extends State<CustomerAddressesScreen> {
  CustomerAddressRepository? _resolvedRepo;
  bool _initialized = false;
  bool _isLoading = true;
  String? _errorMessage;
  List<CustomerAddressModel> _addresses = const [];

  CustomerAddressRepository _resolveRepository(BuildContext context) {
    if (widget.addressRepository != null) return widget.addressRepository!;
    final fromScope = CustomerScope.addressRepositoryOf(context);
    if (fromScope != null) return fromScope;
    final config = AppConfig.fromEnvironment();
    const secureStorage = FlutterSecureStorageImpl();
    return CustomerAddressRepositoryImpl(
      apiClient: DefaultApiClient(
        baseUrl: config.apiBaseUrl,
        tokenProvider: () => secureStorage.read(key: StorageKeys.authToken),
        secureStorage: secureStorage,
        timeout: config.connectTimeout,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _resolvedRepo = _resolveRepository(context);
      _loadAddresses();
    }
  }

  Future<void> _loadAddresses() async {
    final repo = _resolvedRepo;
    if (repo == null) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await repo.getAddresses();
    if (!mounted) return;

    result.fold(
      onSuccess: (items) {
        setState(() {
          _addresses = items;
          _isLoading = false;
        });
      },
      onFailure: (failure) {
        setState(() {
          _errorMessage = failure.message;
          _isLoading = false;
        });
      },
    );
  }

  Future<void> _openAddressForm({CustomerAddressModel? existing}) async {
    final repo = _resolvedRepo;
    if (repo == null) return;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddressFormDialog(
        repository: repo,
        existing: existing,
        locationService:
            widget.locationService ??
            LocationService(secureStorage: const FlutterSecureStorageImpl()),
        geocodingService:
            widget.geocodingService ?? const AddressGeocodingService(),
      ),
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing != null
                ? 'Address updated successfully'
                : 'Address saved successfully',
          ),
          backgroundColor: AppColors.success,
        ),
      );
      await _loadAddresses();
    }
  }

  Future<void> _setDefaultAddress(CustomerAddressModel item) async {
    final repo = _resolvedRepo;
    if (repo == null || item.isDefault) return;

    final res = await repo.updateAddress(
      addressId: item.id,
      isDefault: true,
    );
    if (!mounted) return;

    if (res.isSuccess) {
      await _loadAddresses();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.failureOrNull?.message ?? 'Failed to set default address',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _deleteAddress(CustomerAddressModel item) async {
    final repo = _resolvedRepo;
    if (repo == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Address?'),
        content: Text(
          'Remove "${item.label}" (${item.address}) from your saved addresses?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const Key('confirm_delete_address_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 40),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final res = await repo.deleteAddress(item.id);
    if (!mounted) return;

    if (res.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Address deleted'),
          backgroundColor: AppColors.success,
        ),
      );
      await _loadAddresses();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.failureOrNull?.message ?? 'Failed to delete address',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scaffoldBgColor,
      appBar: AppBar(
        title: const Text(
          'My Addresses',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        backgroundColor: context.surfaceBgColor,
        foregroundColor: context.textPrimaryColor,
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('add_address_fab'),
        heroTag: 'customer_add_address_fab',
        onPressed: () => _openAddressForm(),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Add Address'),
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _addresses.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
        ),
      );
    }

    if (_errorMessage != null && _addresses.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: AppColors.error, size: 42),
              const SizedBox(height: AppDimensions.spacingSm),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.textSecondaryColor),
              ),
              const SizedBox(height: AppDimensions.spacingMd),
              ElevatedButton.icon(
                onPressed: _loadAddresses,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_addresses.isEmpty) {
      return Center(
        key: const Key('addresses_empty_state'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppDimensions.spacingLg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Container(
              padding: const EdgeInsets.all(AppDimensions.spacingXl),
              decoration: BoxDecoration(
                color: context.surfaceBgColor,
                borderRadius: BorderRadius.circular(AppDimensions.radiusXl),
                border: Border.all(color: context.borderSubtleColor),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: context.primarySoftBgColor,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.location_on_outlined,
                      size: 34,
                      color: context.primaryAccentTextColor,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacingMd),
                  Text(
                    'No Saved Addresses',
                    style: AppTextStyles.headlineSmall.copyWith(
                      color: context.textPrimaryColor,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),
                  Text(
                    'Save your Home, Work, or other delivery addresses for faster checkout.',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: context.textSecondaryColor,
                      height: 1.45,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppDimensions.spacingLg),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const Key('empty_add_address_button'),
                      onPressed: () => _openAddressForm(),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Address'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAddresses,
      color: AppColors.primary,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
        itemCount: _addresses.length,
        separatorBuilder: (_, __) =>
            const SizedBox(height: AppDimensions.spacingSm),
        itemBuilder: (context, index) {
          final item = _addresses[index];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Card(
                key: Key('saved_address_card_${item.id}'),
                color: context.surfaceBgColor,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                  side: BorderSide(
                    color: item.isDefault
                        ? AppColors.primary
                        : context.borderSubtleColor,
                    width: item.isDefault ? 1.5 : 1.0,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppDimensions.spacingMd),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: context.primarySoftBgColor,
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusSm,
                              ),
                            ),
                            child: Icon(
                              CustomerAddressModel.iconForLabel(item.label),
                              size: 18,
                              color: context.primaryAccentTextColor,
                            ),
                          ),
                          const SizedBox(width: AppDimensions.spacingSm),
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    item.label,
                                    style: AppTextStyles.titleMedium.copyWith(
                                      color: context.textPrimaryColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (item.isDefault) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: context.primarySoftBgColor,
                                      borderRadius: BorderRadius.circular(
                                        AppDimensions.radiusFull,
                                      ),
                                    ),
                                    child: Text(
                                      'Default',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: context.primaryAccentTextColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (!item.isDefault)
                            TextButton(
                              key: Key('set_default_address_${item.id}'),
                              onPressed: () => _setDefaultAddress(item),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Set Default'),
                            ),
                          IconButton(
                            key: Key('edit_address_${item.id}'),
                            icon: Icon(
                              Icons.edit_outlined,
                              size: 19,
                              color: context.textSecondaryColor,
                            ),
                            tooltip: 'Edit address',
                            onPressed: () => _openAddressForm(existing: item),
                          ),
                          IconButton(
                            key: Key('delete_address_${item.id}'),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: AppColors.error,
                            ),
                            tooltip: 'Delete address',
                            onPressed: () => _deleteAddress(item),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppDimensions.spacingXs),
                      Text(
                        item.address,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: context.textSecondaryColor,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AddressFormDialog extends StatefulWidget {
  final CustomerAddressRepository repository;
  final CustomerAddressModel? existing;
  final LocationService locationService;
  final AddressGeocodingService geocodingService;

  const _AddressFormDialog({
    required this.repository,
    this.existing,
    required this.locationService,
    required this.geocodingService,
  });

  @override
  State<_AddressFormDialog> createState() => _AddressFormDialogState();
}

class _AddressFormDialogState extends State<_AddressFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late String _selectedLabel;
  late final TextEditingController _buildingController;
  late final TextEditingController _addressController;
  late final TextEditingController _landmarkController;
  late bool _isDefault;
  bool _isSaving = false;
  bool _isDetectingLocation = false;
  String? _locationStatusMessage;
  bool _isLocationPermanentlyDenied = false;
  String? _errorMessage;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existingLabel = widget.existing?.label.trim() ?? 'Home';
    _selectedLabel = kAddressLabels.firstWhere(
      (l) => l.toLowerCase() == existingLabel.toLowerCase(),
      orElse: () => 'Other',
    );
    final parsed = DeliveryAddressParts.parse(widget.existing?.address ?? '');
    _buildingController = TextEditingController(text: parsed.building);
    _addressController = TextEditingController(text: parsed.street);
    _landmarkController = TextEditingController(text: parsed.landmark);
    _isDefault = widget.existing?.isDefault ?? false;
  }

  @override
  void dispose() {
    _buildingController.dispose();
    _addressController.dispose();
    _landmarkController.dispose();
    super.dispose();
  }

  Future<void> _detectCurrentLocation() async {
    if (_isSaving || _isDetectingLocation) return;
    setState(() {
      _isDetectingLocation = true;
      _locationStatusMessage = null;
      _isLocationPermanentlyDenied = false;
    });

    final perm = await widget.locationService.requestPermission(
      userInitiated: true,
    );
    if (!mounted) return;

    if (perm == LocationPermissionState.permanentlyDenied) {
      setState(() {
        _isDetectingLocation = false;
        _isLocationPermanentlyDenied = true;
        _locationStatusMessage =
            'Location access is blocked in settings. Please enter your address manually.';
      });
      return;
    }

    if (perm != LocationPermissionState.granted) {
      setState(() {
        _isDetectingLocation = false;
        _locationStatusMessage =
            'Location permission denied. Please enter your address manually.';
      });
      return;
    }

    final lookup = await widget.locationService.getCurrentCoordinatesWithStatus(
      timeout: const Duration(seconds: 6),
    );
    if (!mounted) return;

    if (!lookup.isSuccess) {
      setState(() {
        _isDetectingLocation = false;
        _locationStatusMessage =
            lookup.message ??
            'Could not detect location. Please enter your address manually.';
      });
      return;
    }

    final coords = lookup.coordinates!;
    final geocoded = await widget.geocodingService.reverseGeocode(
      coords.latitude,
      coords.longitude,
    );
    if (!mounted) return;

    if (geocoded == null || !geocoded.hasUsableText) {
      setState(() {
        _isDetectingLocation = false;
        _locationStatusMessage =
            'Location found, but street details could not be resolved. Please enter your address manually.';
      });
      return;
    }

    setState(() {
      _isDetectingLocation = false;
      if ((geocoded.houseOrBuilding ?? '').isNotEmpty &&
          _buildingController.text.trim().isEmpty) {
        _buildingController.text = geocoded.houseOrBuilding!;
      }
      if (geocoded.streetAndArea.isNotEmpty) {
        _addressController.text = geocoded.streetAndArea;
      }
      if ((geocoded.landmark ?? '').isNotEmpty &&
          _landmarkController.text.trim().isEmpty) {
        _landmarkController.text = geocoded.landmark!;
      }
      _locationStatusMessage =
          'Address details populated from your current location. Review and edit before saving.';
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    setState(() => _errorMessage = null);

    if (_formKey.currentState?.validate() != true) return;

    setState(() => _isSaving = true);
    final addressText = DeliveryAddressParts.format(
      building: _buildingController.text,
      street: _addressController.text,
      landmark: _landmarkController.text,
    );

    final result = _isEdit
        ? await widget.repository.updateAddress(
            addressId: widget.existing!.id,
            label: _selectedLabel,
            address: addressText,
            isDefault: _isDefault,
          )
        : await widget.repository.createAddress(
            label: _selectedLabel,
            address: addressText,
            isDefault: _isDefault,
          );

    if (!mounted) return;
    if (result.isSuccess) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _isSaving = false;
        _errorMessage =
            result.failureOrNull?.message ?? 'Failed to save address';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: context.surfaceBgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingLg),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isEdit ? 'Edit Address' : 'Add Address',
                        style: AppTextStyles.titleMedium.copyWith(
                          color: context.textPrimaryColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.of(context).pop(false),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.spacingXs),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [

                  if (_errorMessage != null) ...[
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
                      ),
                      child: Text(
                        _errorMessage!,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                    ),
                  ],

                  Text(
                    'Label',
                    style: AppTextStyles.labelLarge.copyWith(
                      color: context.textPrimaryColor,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacingXs),
                  Wrap(
                    spacing: AppDimensions.spacingSm,
                    runSpacing: AppDimensions.spacingXs,
                    children: kAddressLabels.map((label) {
                      final selected = _selectedLabel == label;
                      return ChoiceChip(
                        key: Key('address_label_chip_$label'),
                        avatar: Icon(
                          CustomerAddressModel.iconForLabel(label),
                          size: 16,
                          color: selected
                              ? Colors.white
                              : context.primaryAccentTextColor,
                        ),
                        label: Text(label),
                        selected: selected,
                        selectedColor: AppColors.primary,
                        labelStyle: TextStyle(
                          color: selected
                              ? Colors.white
                              : context.textPrimaryColor,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: _isSaving
                            ? null
                            : (_) => setState(() => _selectedLabel = label),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: AppDimensions.spacingMd),

                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Address Details',
                        style: AppTextStyles.labelLarge.copyWith(
                          color: context.textPrimaryColor,
                        ),
                      ),
                      TextButton.icon(
                        key: const Key('detect_location_address_button'),
                        onPressed: (_isSaving || _isDetectingLocation)
                            ? null
                            : _detectCurrentLocation,
                        icon: _isDetectingLocation
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.my_location_rounded, size: 16),
                        label: Text(
                          _isDetectingLocation
                              ? 'Detecting...'
                              : 'Use Current Location',
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primaryDark,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ),
                  if (_locationStatusMessage != null) ...[
                    const SizedBox(height: 4),
                    Container(
                      key: const Key('address_location_status_banner'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusSm,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _locationStatusMessage!,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: context.textPrimaryColor,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          if (_isLocationPermanentlyDenied)
                            TextButton(
                              onPressed: widget.locationService.openAppSettings,
                              child: const Text('Settings'),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppDimensions.spacingXs),

                  TextFormField(
                    key: const Key('address_building_input'),
                    controller: _buildingController,
                    enabled: !_isSaving,
                    decoration: const InputDecoration(
                      labelText: 'House / Flat & Building (Optional)',
                      hintText: 'e.g. Apt 12, Building 4B',
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),

                  TextFormField(
                    key: const Key('address_text_input'),
                    controller: _addressController,
                    enabled: !_isSaving,
                    maxLines: 2,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Street / Area / Delivery Address',
                      hintText: 'e.g. King Fahd Rd, Al Olaya, Riyadh',
                      alignLabelWithHint: true,
                    ),
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty) {
                        return 'Please enter the delivery address';
                      }
                      if (DeliveryAddressParts.format(
                            building: _buildingController.text,
                            street: trimmed,
                            landmark: _landmarkController.text,
                          ).length >
                          500) {
                        return 'Address cannot exceed 500 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppDimensions.spacingXs),

                  TextFormField(
                    key: const Key('address_landmark_input'),
                    controller: _landmarkController,
                    enabled: !_isSaving,
                    decoration: const InputDecoration(
                      labelText: 'Landmark (Optional)',
                      hintText: 'e.g. Near Kingdom Tower',
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacingXs),

                  CheckboxListTile(
                    key: const Key('address_default_checkbox'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: AppColors.primary,
                    title: Text(
                      'Set as default delivery address',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: context.textPrimaryColor,
                      ),
                    ),
                    value: _isDefault,
                    onChanged: _isSaving
                        ? null
                        : (v) => setState(() => _isDefault = v ?? false),
                  ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppDimensions.spacingSm),

                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppDimensions.spacingSm,
                  runSpacing: AppDimensions.spacingSm,
                  children: [
                    TextButton(
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      key: const Key('address_save_button'),
                      onPressed: _isSaving ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                      ),
                      child: Text(
                        _isSaving
                            ? 'Saving...'
                            : (_isEdit ? 'Save Changes' : 'Save Address'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
