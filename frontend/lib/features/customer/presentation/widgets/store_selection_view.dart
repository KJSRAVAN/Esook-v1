import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/location/location_service.dart';
import '../../../../core/storage/flutter_secure_storage_impl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../domain/models/store_model.dart';
import '../../domain/repositories/store_repository.dart';
import 'customer_scope.dart';
import 'store_card.dart';

/// Reusable view presenting the Shop Selection experience with contextual Nearby Stores.
///
/// Loads `GET /stores` immediately without requesting startup location permissions.
/// When the user taps "Nearby", contextually requests foreground location permission,
/// fetches coordinates, and calls `GET /stores/nearby` with optional radius filter.
/// Falls back cleanly to `GET /stores` if permission is denied or location fails.
class StoreSelectionView extends StatefulWidget {
  final StoreRepository? storeRepository;
  final LocationService? locationService;
  final StoreModel? currentSelectedStore;
  final ValueChanged<StoreModel> onStoreSelected;
  final VoidCallback? onCancel;

  const StoreSelectionView({
    super.key,
    this.storeRepository,
    this.locationService,
    this.currentSelectedStore,
    required this.onStoreSelected,
    this.onCancel,
  });

  @override
  State<StoreSelectionView> createState() => _StoreSelectionViewState();
}

class _StoreSelectionViewState extends State<StoreSelectionView>
    with WidgetsBindingObserver {
  static const List<double> _radiusOptions = [5, 10, 25, 50];

  bool _isLoading = true;
  bool _nearbyMode = false;
  bool _isPermanentlyDenied = false;
  double _selectedRadiusKm = 10;
  String? _errorMessage;
  String? _locationNotice;
  List<StoreModel> _stores = [];
  LocationService? _ownedLocationService;

  StoreRepository get _repository =>
      widget.storeRepository ?? CustomerScope.storeRepositoryOf(context);

  LocationService get _locationService =>
      widget.locationService ??
      (_ownedLocationService ??= LocationService(
        secureStorage: const FlutterSecureStorageImpl(),
      ));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAllStores());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isPermanentlyDenied) {
      unawaited(_refreshLocationAfterSettings());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refreshLocationAfterSettings() async {
    final status = await _locationService.getPermissionStatus();
    if (!mounted) return;
    if (status == LocationPermissionState.granted) {
      setState(() {
        _isPermanentlyDenied = false;
        _locationNotice = null;
      });
      await _loadNearbyStores(userInitiated: false);
    }
  }

  Future<void> _loadAllStores({String? notice, bool clearNearby = true}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      if (clearNearby) _nearbyMode = false;
      _locationNotice = notice;
    });

    final result = await _repository.getStores();
    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _isLoading = false;
        _stores = result.dataOrNull ?? [];
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage =
            result.failureOrNull?.message ?? 'Failed to load stores';
      });
    }
  }

  Future<void> _loadNearbyStores({bool userInitiated = true}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _locationNotice = null;
      _nearbyMode = true;
    });

    final status = await _locationService.requestPermission(
      userInitiated: userInitiated,
    );
    if (!mounted) return;

    if (status == LocationPermissionState.permanentlyDenied) {
      setState(() => _isPermanentlyDenied = true);
      await _loadAllStores(
        notice:
            'Location access is blocked in settings. Showing all stores.',
      );
      return;
    }

    if (status != LocationPermissionState.granted) {
      setState(() => _isPermanentlyDenied = false);
      await _loadAllStores(
        notice: 'Location permission denied. Showing all stores.',
      );
      return;
    }

    setState(() => _isPermanentlyDenied = false);
    final coords = await _locationService.getCurrentCoordinates();
    if (!mounted) return;

    if (coords == null) {
      await _loadAllStores(
        notice: 'Unable to determine your location. Showing all stores.',
      );
      return;
    }

    final result = await _repository.getNearbyStores(
      lat: coords.latitude,
      lng: coords.longitude,
      radiusKm: _selectedRadiusKm,
    );
    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _isLoading = false;
        _stores = result.dataOrNull ?? [];
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage =
            result.failureOrNull?.message ?? 'Failed to load nearby stores';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.spacingMd,
            AppDimensions.spacingMd,
            AppDimensions.spacingMd,
            AppDimensions.spacingSm,
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppDimensions.spacingXs),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  color: AppColors.primaryDark,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppDimensions.spacingSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Select Supermarket',
                      style: AppTextStyles.titleMedium.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Choose a local store to browse fresh items',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onCancel != null)
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: widget.onCancel,
                  tooltip: 'Close',
                ),
            ],
          ),
        ),

        // Contextual Nearby Filter & Radius Selector
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.spacingMd,
            0,
            AppDimensions.spacingMd,
            AppDimensions.spacingSm,
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                key: const Key('all_stores_chip'),
                label: const Text('All Stores'),
                selected: !_nearbyMode,
                onSelected: _isLoading
                    ? null
                    : (selected) {
                        if (selected) {
                          _loadAllStores();
                        }
                      },
              ),
              ChoiceChip(
                key: const Key('nearby_stores_button'),
                avatar: const Icon(Icons.my_location_rounded, size: 16),
                label: const Text('Nearby'),
                selected: _nearbyMode,
                onSelected: _isLoading
                    ? null
                    : (_) => _loadNearbyStores(userInitiated: true),
              ),
              if (_nearbyMode)
                DropdownButton<double>(
                  key: const Key('nearby_radius_dropdown'),
                  value: _selectedRadiusKm,
                  underline: const SizedBox.shrink(),
                  isDense: true,
                  items: _radiusOptions
                      .map(
                        (r) => DropdownMenuItem<double>(
                          value: r,
                          child: Text('Within ${r.toInt()} km'),
                        ),
                      )
                      .toList(),
                  onChanged: _isLoading
                      ? null
                      : (val) {
                          if (val != null) {
                            setState(() => _selectedRadiusKm = val);
                            _loadNearbyStores(userInitiated: true);
                          }
                        },
                ),
            ],
          ),
        ),

        if (_locationNotice != null)
          Container(
            key: const Key('nearby_location_notice'),
            margin: const EdgeInsets.fromLTRB(
              AppDimensions.spacingMd,
              0,
              AppDimensions.spacingMd,
              AppDimensions.spacingSm,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.location_off_outlined,
                  size: 16,
                  color: Color(0xFFB45309),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _locationNotice!,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: const Color(0xFF92400E),
                      fontSize: 12,
                    ),
                  ),
                ),
                if (_isPermanentlyDenied)
                  TextButton(
                    key: const Key('open_location_settings_button'),
                    onPressed: _locationService.openAppSettings,
                    child: const Text('Open Settings'),
                  ),
              ],
            ),
          ),

        const Divider(height: 1),

        // Body Content
        if (_isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppDimensions.spacing2xl),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      AppColors.primary,
                    ),
                  ),
                  SizedBox(height: AppDimensions.spacingMd),
                  Text(
                    'Finding nearby stores...',
                    style: TextStyle(
                      color: AppColors.textTertiary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (_errorMessage != null)
          Padding(
            padding: const EdgeInsets.all(AppDimensions.spacingLg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.store_mall_directory_outlined,
                  size: 48,
                  color: AppColors.error,
                ),
                const SizedBox(height: AppDimensions.spacingSm),
                Text('Could Not Load Stores', style: AppTextStyles.titleMedium),
                const SizedBox(height: AppDimensions.spacingXs),
                Text(
                  _errorMessage!,
                  style: AppTextStyles.bodySmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppDimensions.spacingMd),
                ElevatedButton.icon(
                  onPressed: _nearbyMode
                      ? () => _loadNearbyStores(userInitiated: true)
                      : () => _loadAllStores(),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Try Again'),
                ),
              ],
            ),
          )
        else if (_stores.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppDimensions.spacing2xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.storefront_outlined,
                  size: 48,
                  color: AppColors.textTertiary,
                ),
                const SizedBox(height: AppDimensions.spacingSm),
                Text(
                  _nearbyMode
                      ? 'No Nearby Stores Within ${_selectedRadiusKm.toInt()} km'
                      : 'No Active Stores Found',
                  style: AppTextStyles.titleMedium,
                ),
                const SizedBox(height: AppDimensions.spacingXs),
                Text(
                  _nearbyMode
                      ? 'Try increasing the search radius or view all stores.'
                      : 'There are currently no active supermarkets serving this region.',
                  style: AppTextStyles.bodySmall,
                  textAlign: TextAlign.center,
                ),
                if (_nearbyMode) ...[
                  const SizedBox(height: AppDimensions.spacingMd),
                  OutlinedButton(
                    onPressed: () => _loadAllStores(),
                    child: const Text('Show All Stores'),
                  ),
                ],
              ],
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.all(AppDimensions.spacingMd),
              itemCount: _stores.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: AppDimensions.spacingSm),
              itemBuilder: (context, index) {
                final store = _stores[index];
                final isSelected = widget.currentSelectedStore?.id == store.id;
                return StoreCard(
                  store: store,
                  isSelected: isSelected,
                  onTap: () => widget.onStoreSelected(store),
                );
              },
            ),
          ),
      ],
    );
  }
}
