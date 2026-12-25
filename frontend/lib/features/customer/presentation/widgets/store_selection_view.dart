import 'dart:async';

import 'package:flutter/foundation.dart';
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
  final Widget? topHeader;
  final Key? customScrollViewKey;
  final String searchQuery;
  final ValueListenable<int>? nearbyTrigger;
  final Duration nearbyTimeout;

  const StoreSelectionView({
    super.key,
    this.storeRepository,
    this.locationService,
    this.currentSelectedStore,
    required this.onStoreSelected,
    this.onCancel,
    this.topHeader,
    this.customScrollViewKey,
    this.searchQuery = '',
    this.nearbyTrigger,
    this.nearbyTimeout = const Duration(seconds: 6),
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
  int _requestToken = 0;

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
    widget.nearbyTrigger?.addListener(_onExternalNearbyTrigger);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAllStores());
  }

  @override
  void didUpdateWidget(covariant StoreSelectionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nearbyTrigger != widget.nearbyTrigger) {
      oldWidget.nearbyTrigger?.removeListener(_onExternalNearbyTrigger);
      widget.nearbyTrigger?.addListener(_onExternalNearbyTrigger);
    }
  }

  void _onExternalNearbyTrigger() {
    if (!mounted || _isLoading) return;
    unawaited(_loadNearbyStores(userInitiated: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isPermanentlyDenied) {
      unawaited(_refreshLocationAfterSettings());
    }
  }

  @override
  void dispose() {
    widget.nearbyTrigger?.removeListener(_onExternalNearbyTrigger);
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
    final token = ++_requestToken;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      if (clearNearby) _nearbyMode = false;
      _locationNotice = notice;
    });

    final result = await _repository.getStores();
    if (!mounted || token != _requestToken) return;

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
    final token = ++_requestToken;
    final stopwatch = Stopwatch()..start();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _locationNotice = null;
      _nearbyMode = true;
    });

    final status = await _locationService.requestPermission(
      userInitiated: userInitiated,
    );
    if (!mounted || token != _requestToken) return;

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

    final remainingAfterPermission =
        widget.nearbyTimeout - stopwatch.elapsed;
    final lookupTimeout = remainingAfterPermission > const Duration(milliseconds: 50)
        ? remainingAfterPermission
        : const Duration(milliseconds: 50);

    final locationLookup = await _locationService.getCurrentCoordinatesWithStatus(
      timeout: lookupTimeout,
    );
    if (!mounted || token != _requestToken) return;

    if (!locationLookup.isSuccess) {
      final notice = switch (locationLookup.status) {
        LocationLookupStatus.disabled =>
          'Device GPS / location services are disabled. Showing available supermarkets.',
        LocationLookupStatus.timedOut =>
          'Location lookup timed out. Showing available supermarkets.',
        LocationLookupStatus.permissionDenied =>
          'Location permission denied. Showing all stores.',
        _ =>
          'Unable to detect your location. Showing available supermarkets.',
      };
      await _loadAllStores(notice: notice);
      return;
    }

    final coords = locationLookup.coordinates!;
    final remainingForApi = widget.nearbyTimeout - stopwatch.elapsed;
    if (remainingForApi <= Duration.zero) {
      await _loadAllStores(
        notice: 'No nearby supermarkets found within 6 seconds. Showing available supermarkets.',
      );
      return;
    }

    Result<List<StoreModel>> result;
    try {
      result = await _repository
          .getNearbyStores(
            lat: coords.latitude,
            lng: coords.longitude,
            radiusKm: _selectedRadiusKm,
          )
          .timeout(remainingForApi);
    } on TimeoutException {
      if (!mounted || token != _requestToken) return;
      await _loadAllStores(
        notice:
            'No nearby supermarkets found within 6 seconds. Showing available supermarkets.',
      );
      return;
    }

    if (!mounted || token != _requestToken) return;

    if (result.isSuccess) {
      final nearbyList = result.dataOrNull ?? [];
      if (nearbyList.isEmpty) {
        await _loadAllStores(
          notice:
              'No nearby supermarkets found within ${_selectedRadiusKm.toInt()} km. Showing available supermarkets.',
        );
        return;
      }
      setState(() {
        _isLoading = false;
        _stores = nearbyList;
      });
    } else {
      final apiErr = result.failureOrNull?.message;
      await _loadAllStores(
        notice: apiErr != null && apiErr.trim().isNotEmpty
            ? 'Unable to search nearby stores ($apiErr). Showing available supermarkets.'
            : 'Unable to search nearby stores. Showing available supermarkets.',
      );
    }
  }

  List<StoreModel> get _visibleStores {
    final query = widget.searchQuery.trim().toLowerCase();
    if (query.isEmpty) return _stores;
    return _stores.where((store) {
      return store.name.toLowerCase().contains(query) ||
          store.area.toLowerCase().contains(query) ||
          (store.address?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.topHeader != null) {
      return RefreshIndicator(
        onRefresh: () => _nearbyMode
            ? _loadNearbyStores(userInitiated: true)
            : _loadAllStores(),
        child: CustomScrollView(
          key: widget.customScrollViewKey ??
              const Key('customer_home_scroll_view'),
          slivers: [
            SliverToBoxAdapter(child: widget.topHeader!),
            SliverToBoxAdapter(
              child: _buildHeaderAndFilters(context, compactHome: true),
            ),
            ..._buildBodySlivers(context),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderAndFilters(context, compactHome: false),
        const Divider(height: 1),
        _buildModalListBody(context),
      ],
    );
  }

  Widget _buildHeaderAndFilters(
    BuildContext context, {
    required bool compactHome,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppDimensions.spacingMd,
            compactHome ? AppDimensions.spacingSm : AppDimensions.spacingMd,
            AppDimensions.spacingMd,
            AppDimensions.spacingXs,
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
                  size: 18,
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
                    if (!compactHome)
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
      ],
    );
  }

  List<Widget> _buildBodySlivers(BuildContext context) {
    final stores = _visibleStores;
    if (_isLoading || _errorMessage != null || stores.isEmpty) {
      return [
        SliverToBoxAdapter(child: _buildStatusStateBox(stores)),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.spacingMd,
          AppDimensions.spacingXs,
          AppDimensions.spacingMd,
          AppDimensions.spacingLg,
        ),
        sliver: SliverList.separated(
          itemCount: stores.length,
          separatorBuilder: (_, __) =>
              const SizedBox(height: AppDimensions.spacingSm),
          itemBuilder: (context, index) {
            final store = stores[index];
            final isSelected = widget.currentSelectedStore?.id == store.id;
            return StoreCard(
              store: store,
              isSelected: isSelected,
              onTap: () => widget.onStoreSelected(store),
            );
          },
        ),
      ),
    ];
  }

  Widget _buildModalListBody(BuildContext context) {
    final stores = _visibleStores;
    if (_isLoading || _errorMessage != null || stores.isEmpty) {
      return _buildStatusStateBox(stores);
    }

    return Flexible(
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.all(AppDimensions.spacingMd),
        itemCount: stores.length,
        separatorBuilder: (_, __) =>
            const SizedBox(height: AppDimensions.spacingSm),
        itemBuilder: (context, index) {
          final store = stores[index];
          final isSelected = widget.currentSelectedStore?.id == store.id;
          return StoreCard(
            store: store,
            isSelected: isSelected,
            onTap: () => widget.onStoreSelected(store),
          );
        },
      ),
    );
  }

  Widget _buildStatusStateBox(List<StoreModel> visibleStores) {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppDimensions.spacing2xl),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                strokeWidth: 2.5,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),
              SizedBox(height: AppDimensions.spacingMd),
              Text(
                'Finding nearby stores...',
                style: TextStyle(color: AppColors.textTertiary, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Padding(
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
      );
    }

    final hasSearch = widget.searchQuery.trim().isNotEmpty && _stores.isNotEmpty;
    return Padding(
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
            hasSearch
                ? 'No Matching Supermarkets'
                : _nearbyMode
                ? 'No Nearby Stores Within ${_selectedRadiusKm.toInt()} km'
                : 'No Active Stores Found',
            style: AppTextStyles.titleMedium,
          ),
          const SizedBox(height: AppDimensions.spacingXs),
          Text(
            hasSearch
                ? 'No supermarkets match "${widget.searchQuery.trim()}".'
                : _nearbyMode
                ? 'Try increasing the search radius or view all stores.'
                : 'There are currently no active supermarkets serving this region.',
            style: AppTextStyles.bodySmall,
            textAlign: TextAlign.center,
          ),
          if (!hasSearch && _nearbyMode) ...[
            const SizedBox(height: AppDimensions.spacingMd),
            OutlinedButton(
              onPressed: () => _loadAllStores(),
              child: const Text('Show All Stores'),
            ),
          ],
        ],
      ),
    );
  }
}
