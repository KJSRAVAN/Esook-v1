import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/location/address_geocoding_service.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/storage/flutter_secure_storage_impl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/uuid_helper.dart';
import '../../cart/domain/cart_model.dart';
import '../../domain/models/customer_address_model.dart';
import '../../domain/models/order_item_model.dart';
import '../../domain/models/order_model.dart';
import '../../domain/repositories/customer_address_repository.dart';
import '../../domain/repositories/order_repository.dart';
import 'customer_scope.dart';

/// Interactive checkout bottom sheet allowing customers to review their cart,
/// select fulfillment, choose or save delivery addresses, and place their order.
class CheckoutBottomSheet extends StatefulWidget {
  final CartModel cart;
  final String? storeId;
  final String? storeName;
  final OrderRepository orderRepository;
  final CustomerAddressRepository? addressRepository;
  final LocationService? locationService;
  final AddressGeocodingService? geocodingService;
  final String currency;
  final ValueChanged<OrderModel>? onOrderSuccess;

  const CheckoutBottomSheet({
    super.key,
    required this.cart,
    this.storeId,
    this.storeName,
    required this.orderRepository,
    this.addressRepository,
    this.locationService,
    this.geocodingService,
    this.currency = AppConstants.defaultCurrency,
    this.onOrderSuccess,
  });

  static Future<OrderModel?> show(
    BuildContext context, {
    required CartModel cart,
    String? storeId,
    String? storeName,
    required OrderRepository orderRepository,
    CustomerAddressRepository? addressRepository,
    LocationService? locationService,
    AddressGeocodingService? geocodingService,
    String currency = AppConstants.defaultCurrency,
    ValueChanged<OrderModel>? onOrderSuccess,
  }) {
    final effectiveAddressRepo =
        addressRepository ?? CustomerScope.addressRepositoryOf(context);
    return showModalBottomSheet<OrderModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CheckoutBottomSheet(
        cart: cart,
        storeId: storeId,
        storeName: storeName,
        orderRepository: orderRepository,
        addressRepository: effectiveAddressRepo,
        locationService: locationService,
        geocodingService: geocodingService,
        currency: currency,
        onOrderSuccess: onOrderSuccess,
      ),
    );
  }

  @override
  State<CheckoutBottomSheet> createState() => _CheckoutBottomSheetState();
}

class _CheckoutBottomSheetState extends State<CheckoutBottomSheet> {
  final _formKey = GlobalKey<FormState>();
  final _buildingController = TextEditingController();
  final _addressController = TextEditingController();
  final _landmarkController = TextEditingController();
  final _notesController = TextEditingController();

  FulfillmentType _fulfillment = FulfillmentType.delivery;
  PaymentMethod _paymentMethod = PaymentMethod.cash;
  bool _isSubmitting = false;
  bool _isDetectingLocation = false;
  String? _locationStatusMessage;
  bool _isLocationPermanentlyDenied = false;
  String? _errorMessage;
  late final String _idempotencyKey;
  CustomerPointsInfo? _pointsInfo;
  bool _usePoints = false;
  final _customPointsController = TextEditingController();
  int? _customPointsToRedeem;

  CustomerAddressRepository? _resolvedAddressRepo;
  LocationService? _ownedLocationService;
  bool _addressesInitialized = false;
  bool _isLoadingAddresses = false;
  List<CustomerAddressModel> _savedAddresses = const [];
  String? _selectedSavedAddressId;
  bool _saveThisAddress = false;
  String _saveAddressLabel = 'Home';

  LocationService get _locationService =>
      widget.locationService ??
      (_ownedLocationService ??= LocationService(
        secureStorage: const FlutterSecureStorageImpl(),
      ));

  AddressGeocodingService get _geocodingService =>
      widget.geocodingService ?? const AddressGeocodingService();

  @override
  void initState() {
    super.initState();
    _idempotencyKey = UuidHelper.generateV4();
    _loadPointsInfo();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_addressesInitialized) {
      _addressesInitialized = true;
      _resolvedAddressRepo =
          widget.addressRepository ?? CustomerScope.addressRepositoryOf(context);
      if (_resolvedAddressRepo != null) {
        _loadSavedAddresses();
      }
    }
  }

  Future<void> _loadSavedAddresses() async {
    final repo = _resolvedAddressRepo;
    if (repo == null) return;

    setState(() => _isLoadingAddresses = true);
    final res = await repo.getAddresses();
    if (!mounted) return;

    final list = res.isSuccess ? (res.dataOrNull ?? const []) : const <CustomerAddressModel>[];
    setState(() {
      _isLoadingAddresses = false;
      _savedAddresses = list;
      if (_addressController.text.trim().isEmpty &&
          _buildingController.text.trim().isEmpty &&
          list.isNotEmpty) {
        final preferred = list.firstWhere(
          (a) => a.isDefault,
          orElse: () => list.first,
        );
        _selectedSavedAddressId = preferred.id;
        final parsed = DeliveryAddressParts.parse(preferred.address);
        _buildingController.text = parsed.building;
        _addressController.text = parsed.street;
        _landmarkController.text = parsed.landmark;
        _saveThisAddress = false;
      }
    });
  }

  String get _effectiveStoreId {
    if (widget.storeId != null && widget.storeId!.trim().isNotEmpty) {
      return widget.storeId!.trim();
    }
    if (widget.cart.storeId != null && widget.cart.storeId!.trim().isNotEmpty) {
      return widget.cart.storeId!.trim();
    }
    if (widget.cart.store.id.trim().isNotEmpty) {
      return widget.cart.store.id.trim();
    }
    return '';
  }

  Future<void> _loadPointsInfo() async {
    final targetStoreId = _effectiveStoreId;
    if (targetStoreId.isEmpty) {
      if (mounted) {
        setState(() {
          _pointsInfo = const CustomerPointsInfo(isEnabled: false);
        });
      }
      return;
    }
    final res = await widget.orderRepository.getStorePointsInfo(targetStoreId);
    if (mounted) {
      setState(() {
        _pointsInfo = res.dataOrNull;
      });
    }
  }

  int _discountCentsForPoints(int pts) {
    if (pts <= 0 || _pointsInfo == null) return 0;
    final rawDiscount = pts * _pointsInfo!.monetaryValueOfOnePoint;
    return (rawDiscount * 100.0).round();
  }

  int get _maxDiscountAllowedCents {
    final subtotalCents = (widget.cart.subtotal * 100.0 + 1e-6).round();
    if (_pointsInfo == null || _pointsInfo!.maxDiscountPercent >= 100.0) {
      return subtotalCents;
    }
    final pctCents =
        (widget.cart.subtotal * (_pointsInfo!.maxDiscountPercent / 100.0) * 100.0 +
                1e-6)
            .round();
    return pctCents < subtotalCents ? pctCents : subtotalCents;
  }

  int get _maxEligiblePoints {
    if (_pointsInfo == null ||
        !_pointsInfo!.isEnabled ||
        _pointsInfo!.balance <= 0) {
      return 0;
    }
    if (_pointsInfo!.balance < _pointsInfo!.minPointsToRedeem) {
      return 0;
    }

    final valueOfOnePoint = _pointsInfo!.monetaryValueOfOnePoint;
    if (valueOfOnePoint <= 0) return 0;

    var points = _pointsInfo!.balance;
    if (_pointsInfo!.maxPointsPerOrder != null &&
        points > _pointsInfo!.maxPointsPerOrder!) {
      points = _pointsInfo!.maxPointsPerOrder!;
    }

    final allowedCents = _maxDiscountAllowedCents;
    var capByValue = (allowedCents / (valueOfOnePoint * 100.0) + 1e-9).floor();
    while (capByValue < points &&
        _discountCentsForPoints(capByValue + 1) <= allowedCents) {
      capByValue++;
    }
    while (capByValue > 0 &&
        _discountCentsForPoints(capByValue) > allowedCents) {
      capByValue--;
    }

    if (points > capByValue) {
      points = capByValue;
    }
    if (points < _pointsInfo!.minPointsToRedeem) {
      return 0;
    }
    return points;
  }

  int get _pointsToRedeem {
    if (!_usePoints) return 0;
    final maxPts = _maxEligiblePoints;
    if (maxPts <= 0) return 0;
    if (_customPointsToRedeem != null) {
      return _customPointsToRedeem!.clamp(0, maxPts);
    }
    return maxPts;
  }

  String? get _pointsMinThresholdWarning {
    if (!_usePoints || _pointsInfo == null) return null;
    final minReq = _pointsInfo!.minPointsToRedeem;
    if (minReq > 0 && _pointsToRedeem > 0 && _pointsToRedeem < minReq) {
      return 'Minimum $minReq pts required to redeem';
    }
    return null;
  }

  String? get _pointsEligibilityNote {
    if (_pointsInfo == null ||
        !_pointsInfo!.isEnabled ||
        _pointsInfo!.balance <= 0) {
      return null;
    }
    final eligible = _maxEligiblePoints;
    if (eligible >= _pointsInfo!.balance) return null;
    if (_pointsInfo!.maxPointsPerOrder != null &&
        _pointsInfo!.balance > _pointsInfo!.maxPointsPerOrder! &&
        eligible == _pointsInfo!.maxPointsPerOrder) {
      return 'Limited by store max ${_pointsInfo!.maxPointsPerOrder} pts per order';
    }
    if (_pointsInfo!.maxDiscountPercent < 100.0) {
      return 'Limited to ${_pointsInfo!.maxDiscountPercent.toStringAsFixed(_pointsInfo!.maxDiscountPercent == _pointsInfo!.maxDiscountPercent.roundToDouble() ? 0 : 1)}% of order subtotal';
    }
    return 'Limited to payable order subtotal';
  }

  String get _conversionRateDisplay {
    if (_pointsInfo == null) return '';
    final val = _pointsInfo!.monetaryValueOfOnePoint;
    if (val <= 0) return '';
    final ptsPerSar = 1.0 / val;
    final ptsText = (ptsPerSar - ptsPerSar.round()).abs() < 1e-6
        ? '${ptsPerSar.round()}'
        : ptsPerSar.toStringAsFixed(2);
    return '$ptsText pts = 1 ${widget.currency}';
  }

  double get _pointsDiscountAmount {
    if (_pointsToRedeem == 0 || _pointsInfo == null) return 0.0;
    final capped = _discountCentsForPoints(_pointsToRedeem) / 100.0;
    return capped > widget.cart.subtotal ? widget.cart.subtotal : capped;
  }

  double get _payableTotal {
    final total = widget.cart.subtotal - _pointsDiscountAmount;
    return total < 0 ? 0.0 : total;
  }

  @override
  void dispose() {
    _customPointsController.dispose();
    _buildingController.dispose();
    _addressController.dispose();
    _landmarkController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _detectCurrentLocation() async {
    if (_isSubmitting || _isDetectingLocation) return;
    setState(() {
      _isDetectingLocation = true;
      _locationStatusMessage = null;
      _isLocationPermanentlyDenied = false;
    });

    final perm = await _locationService.requestPermission(userInitiated: true);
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

    final lookup = await _locationService.getCurrentCoordinatesWithStatus(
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
    final geocoded = await _geocodingService.reverseGeocode(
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
      _selectedSavedAddressId = null;
      if ((geocoded.houseOrBuilding ?? '').isNotEmpty) {
        _buildingController.text = geocoded.houseOrBuilding!;
      }
      if (geocoded.streetAndArea.isNotEmpty) {
        _addressController.text = geocoded.streetAndArea;
      }
      if ((geocoded.landmark ?? '').isNotEmpty) {
        _landmarkController.text = geocoded.landmark!;
      }
      _locationStatusMessage =
          'Address populated from your current location. Review details before placing your order.';
    });
  }

  Future<void> _placeOrder() async {
    if (_isSubmitting) return;

    if (_formKey.currentState?.validate() != true) {
      return;
    }

    final minWarning = _pointsMinThresholdWarning;
    if (minWarning != null) {
      setState(() => _errorMessage = minWarning);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final targetStoreId = _effectiveStoreId;
    if (targetStoreId.isEmpty) {
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Store information is missing. Please refresh your cart.';
      });
      return;
    }
    final itemsInput = widget.cart.items
        .map(
          (item) =>
              OrderItemInput(itemId: item.itemId, quantity: item.quantity),
        )
        .toList();

    final formattedAddress = DeliveryAddressParts.format(
      building: _buildingController.text,
      street: _addressController.text,
      landmark: _landmarkController.text,
    );
    final deliveryAddr = _fulfillment == FulfillmentType.delivery
        ? formattedAddress
        : null;

    final result = await widget.orderRepository.createOrder(
      storeId: targetStoreId,
      fulfillment: _fulfillment,
      paymentMethod: _paymentMethod,
      deliveryAddress: deliveryAddr,
      redeemPoints: _usePoints && _pointsToRedeem > 0 ? _pointsToRedeem : null,
      notes: _notesController.text.trim().isNotEmpty
          ? _notesController.text.trim()
          : null,
      items: itemsInput,
      idempotencyKey: _idempotencyKey,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      final order = result.dataOrNull!;
      CustomerScope.pointsNotifierOf(context)?.loadForStore(targetStoreId);
      final addrRepo = _resolvedAddressRepo;
      if (addrRepo != null &&
          _fulfillment == FulfillmentType.delivery &&
          _saveThisAddress &&
          _selectedSavedAddressId == null &&
          deliveryAddr != null &&
          deliveryAddr.isNotEmpty) {
        try {
          await addrRepo.createAddress(
            label: _saveAddressLabel,
            address: deliveryAddr,
          );
        } catch (_) {
          // Order already placed; do not block order completion if address save fails.
        }
      }
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
      });
      widget.onOrderSuccess?.call(order);
      Navigator.of(context).pop(order);
    } else {
      final failure = result.failureOrNull!;
      setState(() {
        _isSubmitting = false;
        _errorMessage = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final bottomInset = mediaQuery.viewInsets.bottom;
    final storeDisplayName = widget.storeName ?? widget.cart.store.name;

    return Container(
      constraints: BoxConstraints(maxHeight: mediaQuery.size.height * 0.9),
      decoration: BoxDecoration(
        color: context.surfaceBgColor,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppDimensions.radiusXl),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12.0, bottom: 8.0),
                  width: 40.0,
                  height: 4.0,
                  decoration: BoxDecoration(
                    color: AppColors.borderSubtle,
                    borderRadius: BorderRadius.circular(2.0),
                  ),
                ),
              ),

              // Sheet Header
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.spacingLg,
                  vertical: AppDimensions.spacingSm,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Checkout',
                          style: AppTextStyles.headlineSmall,
                        ),
                        if (storeDisplayName.isNotEmpty)
                          Text(
                            storeDisplayName,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1.0, color: AppColors.borderSubtle),

              // Scrollable content
              Flexible(
                child: Form(
                  key: _formKey,
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(AppDimensions.spacingLg),
                    children: [
                      if (_errorMessage != null) ...[
                        Container(
                          key: const Key('checkout_error_banner'),
                          padding: const EdgeInsets.all(
                            AppDimensions.spacingMd,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.error.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusMd,
                            ),
                            border: Border.all(
                              color: AppColors.error.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: AppColors.error,
                                size: 20.0,
                              ),
                              const SizedBox(width: AppDimensions.spacingSm),
                              Expanded(
                                child: Text(
                                  _errorMessage!,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppDimensions.spacingMd),
                      ],

                      // Fulfillment Selector
                      Text(
                        'Fulfillment Method',
                        style: AppTextStyles.titleMedium.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacingSm),
                      Row(
                        children: [
                          Expanded(
                            child: _FulfillmentOptionCard(
                              key: const Key('fulfillment_delivery_option'),
                              title: 'Delivery',
                              subtitle: 'To your doorstep',
                              icon: Icons.delivery_dining_outlined,
                              isSelected:
                                  _fulfillment == FulfillmentType.delivery,
                              onTap: _isSubmitting
                                  ? null
                                  : () {
                                      setState(() {
                                        _fulfillment = FulfillmentType.delivery;
                                      });
                                    },
                            ),
                          ),
                          const SizedBox(width: AppDimensions.spacingMd),
                          Expanded(
                            child: _FulfillmentOptionCard(
                              key: const Key('fulfillment_pickup_option'),
                              title: 'Pickup',
                              subtitle: 'At the store',
                              icon: Icons.storefront_outlined,
                              isSelected:
                                  _fulfillment == FulfillmentType.pickup,
                              onTap: _isSubmitting
                                  ? null
                                  : () {
                                      setState(() {
                                        _fulfillment = FulfillmentType.pickup;
                                      });
                                    },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppDimensions.spacingLg),

                      // Payment Method Selector
                      Text(
                        'Payment Method',
                        style: AppTextStyles.titleMedium.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacingSm),
                      Row(
                        children: [
                          Expanded(
                            child: _FulfillmentOptionCard(
                              key: const Key('payment_method_cash_option'),
                              title: 'Cash',
                              subtitle: 'Pay on delivery/pickup',
                              icon: Icons.payments_outlined,
                              isSelected: _paymentMethod == PaymentMethod.cash,
                              onTap: _isSubmitting
                                  ? null
                                  : () {
                                      setState(() {
                                        _paymentMethod = PaymentMethod.cash;
                                      });
                                    },
                            ),
                          ),
                          const SizedBox(width: AppDimensions.spacingMd),
                          Expanded(
                            child: _FulfillmentOptionCard(
                              key: const Key('payment_method_card_option'),
                              title: 'Card',
                              subtitle: 'Pay with card',
                              icon: Icons.credit_card_outlined,
                              isSelected: _paymentMethod == PaymentMethod.card,
                              onTap: _isSubmitting
                                  ? null
                                  : () {
                                      setState(() {
                                        _paymentMethod = PaymentMethod.card;
                                      });
                                    },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppDimensions.spacingLg),

                      // Delivery Address Field (Required for delivery)
                      if (_fulfillment == FulfillmentType.delivery) ...[
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Text(
                              'Delivery Address',
                              style: AppTextStyles.titleMedium.copyWith(
                                fontWeight: FontWeight.w700,
                                color: context.textPrimaryColor,
                              ),
                            ),
                            TextButton.icon(
                              key: const Key('checkout_detect_location_button'),
                              onPressed:
                                  (_isSubmitting || _isDetectingLocation)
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
                                  : const Icon(
                                      Icons.my_location_rounded,
                                      size: 16,
                                    ),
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
                            key: const Key('checkout_location_status_banner'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryLight.withValues(
                                alpha: 0.6,
                              ),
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
                                    onPressed: _locationService.openAppSettings,
                                    child: const Text('Settings'),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: AppDimensions.spacingXs),
                        if (_isLoadingAddresses)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8.0),
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Loading saved addresses...',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: context.textSecondaryColor,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (_savedAddresses.isNotEmpty) ...[
                          Wrap(
                            spacing: AppDimensions.spacingSm,
                            runSpacing: AppDimensions.spacingXs,
                            children: [
                              ..._savedAddresses.map((addr) {
                                final selected = _selectedSavedAddressId == addr.id;
                                return ChoiceChip(
                                  key: Key('checkout_saved_address_chip_${addr.id}'),
                                  avatar: Icon(
                                    CustomerAddressModel.iconForLabel(addr.label),
                                    size: 16,
                                    color: selected
                                        ? Colors.white
                                        : context.primaryAccentTextColor,
                                  ),
                                  label: Text(
                                    addr.isDefault
                                        ? '${addr.label} (Default)'
                                        : addr.label,
                                  ),
                                  selected: selected,
                                  selectedColor: AppColors.primary,
                                  labelStyle: TextStyle(
                                    color: selected
                                        ? Colors.white
                                        : context.textPrimaryColor,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                  onSelected: _isSubmitting
                                      ? null
                                      : (_) {
                                          final parsed =
                                              DeliveryAddressParts.parse(
                                                addr.address,
                                              );
                                          setState(() {
                                            _selectedSavedAddressId = addr.id;
                                            _buildingController.text =
                                                parsed.building;
                                            _addressController.text =
                                                parsed.street;
                                            _landmarkController.text =
                                                parsed.landmark;
                                            _locationStatusMessage = null;
                                            _saveThisAddress = false;
                                          });
                                        },
                                );
                              }),
                              ChoiceChip(
                                key: const Key('checkout_new_address_chip'),
                                avatar: Icon(
                                  Icons.add_location_alt_outlined,
                                  size: 16,
                                  color: _selectedSavedAddressId == null
                                      ? Colors.white
                                      : context.primaryAccentTextColor,
                                ),
                                label: const Text('New address'),
                                selected: _selectedSavedAddressId == null,
                                selectedColor: AppColors.primary,
                                labelStyle: TextStyle(
                                  color: _selectedSavedAddressId == null
                                      ? Colors.white
                                      : context.textPrimaryColor,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                                onSelected: _isSubmitting
                                    ? null
                                    : (_) {
                                        setState(() {
                                          _selectedSavedAddressId = null;
                                          _buildingController.clear();
                                          _addressController.clear();
                                          _landmarkController.clear();
                                          _locationStatusMessage = null;
                                        });
                                      },
                              ),
                            ],
                          ),
                          const SizedBox(height: AppDimensions.spacingSm),
                        ],
                        TextFormField(
                          key: const Key('checkout_address_building_input'),
                          controller: _buildingController,
                          enabled: !_isSubmitting,
                          onChanged: (_) {
                            if (_selectedSavedAddressId != null) {
                              setState(() => _selectedSavedAddressId = null);
                            }
                          },
                          decoration: const InputDecoration(
                            labelText: 'House / Flat & Building (Optional)',
                            hintText: 'e.g. Apt 12, Building 4B',
                            prefixIcon: Icon(
                              Icons.apartment_outlined,
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppDimensions.spacingSm),
                        TextFormField(
                          key: const Key('checkout_delivery_address_input'),
                          controller: _addressController,
                          enabled: !_isSubmitting,
                          onChanged: (value) {
                            if (_selectedSavedAddressId != null) {
                              final matched = _savedAddresses.where(
                                (a) => a.id == _selectedSavedAddressId,
                              );
                              final formattedNow = DeliveryAddressParts.format(
                                building: _buildingController.text,
                                street: value,
                                landmark: _landmarkController.text,
                              );
                              if (matched.isEmpty ||
                                  matched.first.address.trim() !=
                                      formattedNow.trim()) {
                                setState(() => _selectedSavedAddressId = null);
                              }
                            }
                          },
                          decoration: const InputDecoration(
                            labelText: 'Street / Area / Delivery Address',
                            hintText: 'e.g. Building 4B, King Fahd Rd, Riyadh',
                            prefixIcon: Icon(
                              Icons.location_on_outlined,
                              color: AppColors.textTertiary,
                            ),
                          ),
                          validator: (value) {
                            if (_fulfillment == FulfillmentType.delivery) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Delivery address is required for delivery orders';
                              }
                              if (DeliveryAddressParts.format(
                                    building: _buildingController.text,
                                    street: value,
                                    landmark: _landmarkController.text,
                                  ).length >
                                  500) {
                                return 'Address cannot exceed 500 characters';
                              }
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppDimensions.spacingSm),
                        TextFormField(
                          key: const Key('checkout_address_landmark_input'),
                          controller: _landmarkController,
                          enabled: !_isSubmitting,
                          onChanged: (_) {
                            if (_selectedSavedAddressId != null) {
                              setState(() => _selectedSavedAddressId = null);
                            }
                          },
                          decoration: const InputDecoration(
                            labelText: 'Landmark (Optional)',
                            hintText: 'e.g. Near Kingdom Tower',
                            prefixIcon: Icon(
                              Icons.place_outlined,
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ),
                        if (_resolvedAddressRepo != null &&
                            _selectedSavedAddressId == null) ...[
                          const SizedBox(height: AppDimensions.spacingXs),
                          Material(
                            type: MaterialType.transparency,
                            child: CheckboxListTile(
                              key: const Key('checkout_save_address_checkbox'),
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              activeColor: AppColors.primary,
                              title: Text(
                                'Save this address',
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: context.textPrimaryColor,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              value: _saveThisAddress,
                              onChanged: _isSubmitting
                                  ? null
                                  : (val) => setState(
                                      () => _saveThisAddress = val ?? false,
                                    ),
                            ),
                          ),
                          if (_saveThisAddress)
                            Wrap(
                              spacing: AppDimensions.spacingSm,
                              runSpacing: AppDimensions.spacingXs,
                              children: kAddressLabels.map((label) {
                                final selected = _saveAddressLabel == label;
                                return ChoiceChip(
                                  key: Key('checkout_save_label_$label'),
                                  label: Text(label),
                                  selected: selected,
                                  selectedColor: AppColors.primary,
                                  labelStyle: TextStyle(
                                    color: selected
                                        ? Colors.white
                                        : context.textPrimaryColor,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                  onSelected: _isSubmitting
                                      ? null
                                      : (_) => setState(
                                          () => _saveAddressLabel = label,
                                        ),
                                );
                              }).toList(),
                            ),
                        ],
                        const SizedBox(height: AppDimensions.spacingLg),
                      ],

                      // Optional Notes
                      Text(
                        'Order Notes (Optional)',
                        style: AppTextStyles.titleMedium.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacingXs),
                      TextFormField(
                        key: const Key('checkout_notes_input'),
                        controller: _notesController,
                        enabled: !_isSubmitting,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          hintText: 'e.g. Please leave package at front door',
                          prefixIcon: Icon(
                            Icons.notes_outlined,
                            color: AppColors.textTertiary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacingLg),

                      // Loyalty Points Redemption Card
                      if (_pointsInfo != null) ...[
                        Container(
                          key: const Key('checkout_loyalty_points_card'),
                          padding: const EdgeInsets.all(
                            AppDimensions.spacingMd,
                          ),
                          decoration: BoxDecoration(
                            color: _usePoints && _pointsInfo!.isEnabled && _pointsInfo!.balance > 0
                                ? const Color(0xFFF0FDF4)
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusMd,
                            ),
                            border: Border.all(
                              color: _usePoints && _pointsInfo!.isEnabled && _pointsInfo!.balance > 0
                                  ? AppColors.success
                                  : AppColors.borderSubtle,
                              width: _usePoints && _pointsInfo!.isEnabled && _pointsInfo!.balance > 0 ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(
                                    AppDimensions.radiusSm,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.stars_rounded,
                                  color: Color(0xFFD97706),
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: AppDimensions.spacingMd),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Redeem Loyalty Points',
                                      style: AppTextStyles.titleMedium.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    if (!_pointsInfo!.isEnabled)
                                      Text(
                                        'Loyalty points redemption is disabled for this store.',
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                      )
                                    else if (_pointsInfo!.balance <= 0)
                                      Text(
                                        '0 loyalty points available. Earn points on orders.',
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                      )
                                    else if (_pointsInfo!.balance < _pointsInfo!.minPointsToRedeem)
                                      Text(
                                        '${_pointsInfo!.balance} pts available (Min ${_pointsInfo!.minPointsToRedeem} required to redeem)',
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                      )
                                    else if (_maxEligiblePoints <= 0)
                                      Text(
                                        'Available: ${_pointsInfo!.balance} pts — order total is too low to apply points.',
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                      )
                                    else ...[
                                      Text(
                                        'Available: ${_pointsInfo!.balance} pts (worth ${_pointsInfo!.monetaryValue.toStringAsFixed(2)} ${widget.currency})',
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Eligible for this order: $_maxEligiblePoints pts',
                                        key: const Key(
                                          'checkout_eligible_points_text',
                                        ),
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 11,
                                        ),
                                      ),
                                      if (_pointsEligibilityNote != null)
                                        Text(
                                          _pointsEligibilityNote!,
                                          style: AppTextStyles.bodySmall.copyWith(
                                            color: AppColors.textTertiary,
                                            fontSize: 10.5,
                                          ),
                                        ),
                                      if (_conversionRateDisplay.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Rate: $_conversionRateDisplay (${_pointsInfo!.monetaryValueOfOnePoint.toStringAsFixed(2)} ${widget.currency}/pt)',
                                          style: AppTextStyles.bodySmall.copyWith(
                                            color: const Color(0xFFD97706),
                                            fontWeight: FontWeight.w600,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                      if (_usePoints &&
                                          _pointsDiscountAmount > 0) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          'Redeeming $_pointsToRedeem pts (-${_pointsDiscountAmount.toStringAsFixed(2)} ${widget.currency})',
                                          style: AppTextStyles.bodySmall.copyWith(
                                            color: AppColors.success,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          _pointsToRedeem == _maxEligiblePoints &&
                                                  _pointsInfo!.balance >
                                                      _maxEligiblePoints
                                              ? 'Remaining after order: ${_pointsInfo!.balance - _pointsToRedeem} pts (not eligible on this order)'
                                              : 'Remaining after order: ${_pointsInfo!.balance - _pointsToRedeem} pts',
                                          key: const Key(
                                            'checkout_remaining_points_text',
                                          ),
                                          style: AppTextStyles.bodySmall.copyWith(
                                            color: AppColors.textSecondary,
                                            fontSize: 11,
                                          ),
                                        ),
                                        if (_pointsMinThresholdWarning != null)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 2),
                                            child: Text(
                                              _pointsMinThresholdWarning!,
                                              style: AppTextStyles.bodySmall
                                                  .copyWith(
                                                    color: AppColors.error,
                                                    fontSize: 11,
                                                  ),
                                            ),
                                          ),
                                        const SizedBox(height: 6),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Points:',
                                              style: AppTextStyles.bodySmall.copyWith(
                                                fontWeight: FontWeight.w500,
                                                fontSize: 12,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            SizedBox(
                                              width: 75,
                                              height: 30,
                                              child: TextFormField(
                                                key: const Key('checkout_points_input'),
                                                controller: _customPointsController,
                                                keyboardType: TextInputType.number,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                decoration: InputDecoration(
                                                  isDense: true,
                                                  contentPadding: const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 6,
                                                  ),
                                                  border: OutlineInputBorder(
                                                    borderRadius: BorderRadius.circular(
                                                      AppDimensions.radiusSm,
                                                    ),
                                                  ),
                                                ),
                                                onChanged: (val) {
                                                  final parsed = int.tryParse(val.trim());
                                                  setState(() {
                                                    _customPointsToRedeem = parsed != null
                                                        ? parsed.clamp(0, _maxEligiblePoints)
                                                        : 0;
                                                  });
                                                },
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              '/ $_maxEligiblePoints max',
                                              style: AppTextStyles.bodySmall.copyWith(
                                                color: AppColors.textTertiary,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ],
                                ),
                              ),
                              Switch.adaptive(
                                key: const Key('checkout_use_points_switch'),
                                value: _usePoints && _maxEligiblePoints > 0,
                                activeTrackColor: AppColors.success,
                                onChanged: (_isSubmitting || _maxEligiblePoints <= 0)
                                    ? null
                                    : (val) {
                                        setState(() {
                                          _usePoints = val;
                                          if (val) {
                                            _customPointsToRedeem = _maxEligiblePoints;
                                            _customPointsController.text =
                                                _maxEligiblePoints.toString();
                                          } else {
                                            _customPointsToRedeem = null;
                                            _customPointsController.clear();
                                          }
                                        });
                                      },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppDimensions.spacingLg),
                      ],

                      // Order Items Summary
                      Text(
                        'Order Summary (${widget.cart.itemCount} ${widget.cart.itemCount == 1 ? 'item' : 'items'})',
                        style: AppTextStyles.titleMedium.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacingSm),
                      Container(
                        padding: const EdgeInsets.all(AppDimensions.spacingMd),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(
                            AppDimensions.radiusMd,
                          ),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Column(
                          children: [
                            ...widget.cart.items.map(
                              (item) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4.0,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${item.quantity}x ${item.name}',
                                        style: AppTextStyles.bodyMedium,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      '${item.itemSubtotal.toStringAsFixed(2)} ${widget.currency}',
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Divider(
                              height: 16.0,
                              color: AppColors.borderSubtle,
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Subtotal',
                                  style: AppTextStyles.bodyMedium,
                                ),
                                Text(
                                  '${widget.cart.subtotal.toStringAsFixed(2)} ${widget.currency}',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4.0),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Delivery Fee',
                                  style: AppTextStyles.bodyMedium,
                                ),
                                Text(
                                  _fulfillment == FulfillmentType.delivery
                                      ? 'Free'
                                      : '0.00 ${widget.currency}',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color:
                                        _fulfillment == FulfillmentType.delivery
                                        ? AppColors.success
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            if (_usePoints && _pointsDiscountAmount > 0) ...[
                              const SizedBox(height: 4.0),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Points Discount',
                                    style: TextStyle(
                                      color: AppColors.success,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '-${_pointsDiscountAmount.toStringAsFixed(2)} ${widget.currency}',
                                    style: const TextStyle(
                                      color: AppColors.success,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const Divider(
                              height: 16.0,
                              color: AppColors.borderSubtle,
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Total',
                                  style: AppTextStyles.titleMedium,
                                ),
                                Text(
                                  '${_payableTotal.toStringAsFixed(2)} ${widget.currency}',
                                  style: AppTextStyles.titleMedium.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Bottom Place Order CTA
              Padding(
                padding: const EdgeInsets.all(AppDimensions.spacingLg),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    key: const Key('checkout_place_order_button'),
                    onPressed: _isSubmitting ? null : _placeOrder,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.borderSubtle,
                      padding: const EdgeInsets.symmetric(vertical: 14.0),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusMd,
                        ),
                      ),
                      elevation: 0,
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            height: 20.0,
                            width: 20.0,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.0,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          )
                        : Text(
                            'Place Order • ${_payableTotal.toStringAsFixed(2)} ${widget.currency}',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FulfillmentOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final VoidCallback? onTap;

  const _FulfillmentOptionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
      child: Container(
        padding: const EdgeInsets.all(AppDimensions.spacingMd),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryLight : AppColors.background,
          borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.borderSubtle,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              color: isSelected
                  ? AppColors.primaryDark
                  : AppColors.textSecondary,
              size: 24.0,
            ),
            const SizedBox(height: AppDimensions.spacingSm),
            Text(
              title,
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected
                    ? AppColors.primaryDark
                    : AppColors.textPrimary,
              ),
            ),
            Text(
              subtitle,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textTertiary,
                fontSize: 11.0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
