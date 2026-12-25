import 'package:flutter/material.dart';

import '../../../../core/cache/banner_image_cache.dart';
import '../../../../core/cache/cached_banner_image.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/constants/storage_keys.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/storage/flutter_secure_storage_impl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/file_picker/image_file_picker.dart';
import '../../../../core/utils/file_picker/image_upload_helper.dart';
import '../../../banners/data/repositories/banner_repository_impl.dart';
import '../../../banners/domain/repositories/banner_repository.dart';
import '../../../banners/presentation/screens/banner_management_screen.dart';
import '../../../banners/presentation/widgets/banner_carousel.dart';
import '../../../customer/data/repositories/store_repository_impl.dart';
import '../../../customer/domain/models/order_model.dart';
import '../../../customer/domain/models/product_model.dart';
import '../../../customer/domain/models/store_model.dart';
import '../../domain/repositories/store_orders_repository.dart';
import '../../domain/repositories/store_products_repository.dart';
import '../widgets/store_scope.dart';

/// Store operations overview dashboard for Staff and Managers.
class StoreDashboardScreen extends StatefulWidget {
  final String? storeId;
  final StoreOrdersRepository? ordersRepository;
  final StoreProductsRepository? productsRepository;
  final BannerRepository? bannerRepository;
  final Future<SelectedImageFile?> Function()? onPickIconFile;
  final ValueChanged<int>? onNavigateTab;

  const StoreDashboardScreen({
    super.key,
    this.storeId,
    this.ordersRepository,
    this.productsRepository,
    this.bannerRepository,
    this.onPickIconFile,
    this.onNavigateTab,
  });

  @override
  State<StoreDashboardScreen> createState() => _StoreDashboardScreenState();
}

class _StoreDashboardScreenState extends State<StoreDashboardScreen> {
  bool _isLoading = true;
  bool _hasLoadedInitial = false;
  bool _isUploadingIcon = false;
  int _bannerRefreshVersion = 0;
  String? _errorMessage;

  StoreModel? _storeInfo;
  List<OrderModel> _orders = const [];
  List<ProductModel> _products = const [];

  String? get _effectiveStoreId =>
      widget.storeId ?? StoreScope.storeIdOf(context);

  StoreOrdersRepository get _ordersRepo =>
      widget.ordersRepository ?? StoreScope.ordersRepositoryOf(context);

  StoreProductsRepository get _productsRepo =>
      widget.productsRepository ?? StoreScope.productsRepositoryOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasLoadedInitial) {
      _hasLoadedInitial = true;
      _loadDashboardData();
    }
  }

  Future<void> _loadDashboardData() async {
    final storeId = _effectiveStoreId;
    if (storeId == null || storeId.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Store ID is not available';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final apiClient = StoreScope.apiClientOf(context);
    final ordersFuture = _ordersRepo.getStoreOrders(
      storeId: storeId,
      limit: 100,
    );
    final productsFuture = _productsRepo.getStoreProducts(storeId);
    final storeFuture = apiClient != null
        ? StoreRepositoryImpl(apiClient: apiClient).getStoreById(storeId)
        : Future.value(null);

    final results = await Future.wait<dynamic>([
      ordersFuture,
      productsFuture,
      storeFuture,
    ]);
    final ordersRes = results[0];
    final productsRes = results[1];
    final storeResult = results[2];

    if (!mounted) return;

    if (ordersRes.isSuccess && productsRes.isSuccess) {
      setState(() {
        _orders = ordersRes.dataOrNull ?? [];
        _products = productsRes.dataOrNull ?? [];
        if (storeResult != null && storeResult.isSuccess) {
          _storeInfo = storeResult.dataOrNull;
        }
        _bannerRefreshVersion++;
        _isLoading = false;
      });
    } else {
      final error =
          ordersRes.failureOrNull?.message ??
          productsRes.failureOrNull?.message ??
          'Failed to load store metrics';
      setState(() {
        _isLoading = false;
        _errorMessage = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = StoreScope.currentUserOf(context);
    final isManager = currentUser?.role.isStoreManager ?? false;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Store Operations'),
        actions: [
          IconButton(
            key: const Key('store_dashboard_refresh_btn'),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadDashboardData,
          ),
        ],
      ),
      body: SafeArea(child: _buildBody(isManager)),
    );
  }

  Widget _buildBody(bool isManager) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AppColors.error,
                size: 48,
              ),
              const SizedBox(height: AppDimensions.spacingSm),
              Text(
                'Dashboard Error',
                style: AppTextStyles.titleMedium.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppDimensions.spacingXs),
              Text(
                _errorMessage!,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppDimensions.spacingMd),
              ElevatedButton.icon(
                key: const Key('store_dashboard_retry_btn'),
                onPressed: _loadDashboardData,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    final pendingCount = _orders
        .where((o) => o.status == OrderStatus.pending)
        .length;
    final preparingCount = _orders
        .where(
          (o) =>
              o.status == OrderStatus.preparing ||
              o.status == OrderStatus.accepted,
        )
        .length;
    final readyCount = _orders
        .where(
          (o) =>
              o.status == OrderStatus.ready ||
              o.status == OrderStatus.outForDelivery,
        )
        .length;
    final completedCount = _orders
        .where((o) => o.status == OrderStatus.delivered)
        .length;
    final availableProductsCount = _products.where((p) => p.isAvailable).length;

    final effectiveClient = _resolveApiClient();
    final storeId = _effectiveStoreId;

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppDimensions.spacingMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (storeId != null && storeId.isNotEmpty)
              BannerCarousel(
                key: Key('store_dashboard_banners_$storeId'),
                storeId: storeId,
                bannerRepository:
                    widget.bannerRepository ??
                    StoreScope.bannerRepositoryOf(context),
                refreshVersion: _bannerRefreshVersion,
                height: 120,
                padding: const EdgeInsets.only(bottom: AppDimensions.spacingMd),
              ),

            // Store Status Banner
            Card(
              color: AppColors.surface,
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.spacingMd),
                child: Row(
                  children: [
                    StoreIconAvatar(
                      iconUrl: _storeInfo?.iconUrl,
                      cacheVersion: _storeInfo?.updatedAt?.millisecondsSinceEpoch
                          .toString(),
                      size: 44,
                    ),
                    const SizedBox(width: AppDimensions.spacingMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _storeInfo?.name.isNotEmpty == true
                                ? _storeInfo!.name
                                : (_orders.isNotEmpty &&
                                          _orders.first.storeName != null
                                      ? _orders.first.storeName!
                                      : 'Assigned Store'),
                            style: AppTextStyles.titleMedium.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isManager
                                ? 'Store Manager Console'
                                : 'Store Staff Operations',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusFull,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AppColors.success,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Active',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: const Color(0xFF15803D),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppDimensions.spacingMd),

            // Operational Metrics Grid
            Text(
              'Order Pipeline',
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppDimensions.spacingSm),

            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              crossAxisSpacing: AppDimensions.spacingSm,
              mainAxisSpacing: AppDimensions.spacingSm,
              childAspectRatio: 1.5,
              children: [
                _buildStatCard(
                  title: 'Pending Action',
                  count: '$pendingCount',
                  subtitle: 'Awaiting acceptance',
                  icon: Icons.pending_actions_rounded,
                  color: const Color(0xFFD97706),
                  bgColor: const Color(0xFFFEF3C7),
                  onTap: () => widget.onNavigateTab?.call(1),
                ),
                _buildStatCard(
                  title: 'In Preparation',
                  count: '$preparingCount',
                  subtitle: 'Cooking / Packing',
                  icon: Icons.outdoor_grill_outlined,
                  color: const Color(0xFF6D28D9),
                  bgColor: const Color(0xFFF5F3FF),
                  onTap: () => widget.onNavigateTab?.call(1),
                ),
                _buildStatCard(
                  title: 'Ready / Out',
                  count: '$readyCount',
                  subtitle: 'Pickup / Transit',
                  icon: Icons.delivery_dining_rounded,
                  color: const Color(0xFFEA580C),
                  bgColor: const Color(0xFFFFF7ED),
                  onTap: () => widget.onNavigateTab?.call(1),
                ),
                _buildStatCard(
                  title: 'Completed',
                  count: '$completedCount',
                  subtitle: 'Delivered orders',
                  icon: Icons.check_circle_outline_rounded,
                  color: const Color(0xFF15803D),
                  bgColor: const Color(0xFFDCFCE7),
                  onTap: () => widget.onNavigateTab?.call(1),
                ),
              ],
            ),
            const SizedBox(height: AppDimensions.spacingLg),

            // Catalog Overview
            Text(
              'Catalog Status',
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppDimensions.spacingSm),

            Card(
              child: ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                  ),
                  child: const Icon(
                    Icons.inventory_2_outlined,
                    color: Color(0xFF2563EB),
                    size: 22,
                  ),
                ),
                title: const Text(
                  'Store Products',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '$availableProductsCount of ${_products.length} items currently available',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => widget.onNavigateTab?.call(2),
              ),
            ),
            const SizedBox(height: AppDimensions.spacingLg),

            // Quick Actions
            Text(
              'Quick Actions',
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppDimensions.spacingSm),

            Card(
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: const Icon(
                      Icons.receipt_long_outlined,
                      color: AppColors.primary,
                    ),
                    title: const Text(
                      'Store Orders Stream',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => widget.onNavigateTab?.call(1),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: const Icon(
                      Icons.category_outlined,
                      color: Color(0xFF7C3AED),
                    ),
                    title: const Text(
                      'Categories & Sections',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => widget.onNavigateTab?.call(3),
                  ),
                  if (isManager && storeId != null && storeId.isNotEmpty) ...[
                    const Divider(height: 1),
                    ListTile(
                      key: const Key('store_upload_icon_tile'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      leading: _isUploadingIcon
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.add_a_photo_outlined,
                              color: AppColors.primaryDark,
                            ),
                      title: Text(
                        _isUploadingIcon
                            ? 'Uploading Store Icon...'
                            : 'Store Brand Icon',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _isUploadingIcon
                          ? null
                          : () => _handleUploadStoreIcon(storeId),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      key: const Key('store_manage_banners_tile'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      leading: const Icon(
                        Icons.view_carousel_outlined,
                        color: Color(0xFFD97706),
                      ),
                      title: const Text(
                        'Store Banners',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => BannerManagementScreen(
                              storeId: storeId,
                              title: 'Store Banners',
                              bannerRepository:
                                  widget.bannerRepository ??
                                  BannerRepositoryImpl(
                                    apiClient: effectiveClient,
                                  ),
                            ),
                          ),
                        );
                        if (mounted) {
                          setState(() => _bannerRefreshVersion++);
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  ApiClient _resolveApiClient() {
    final scoped = StoreScope.apiClientOf(context);
    if (scoped != null) return scoped;
    final config = AppConfig.fromEnvironment();
    const storage = FlutterSecureStorageImpl();
    return DefaultApiClient(
      baseUrl: config.apiBaseUrl,
      tokenProvider: () => storage.read(key: StorageKeys.authToken),
      secureStorage: storage,
      timeout: config.connectTimeout,
    );
  }

  Future<void> _handleUploadStoreIcon(String storeId) async {
    SelectedImageFile? picked;
    try {
      picked = widget.onPickIconFile != null
          ? await widget.onPickIconFile!()
          : await pickImageFile();
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
      return;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to pick icon: $e'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (picked == null || !mounted) return;

    setState(() => _isUploadingIcon = true);
    final result = await ImageUploadHelper.uploadImage(
      apiClient: _resolveApiClient(),
      endpoint: '/stores/$storeId/upload-icon',
      fileBytes: picked.bytes,
      fileName: picked.name,
      responseKeys: const ['iconUrl', 'icon_url', 'imageUrl', 'url'],
    );
    if (!mounted) return;

    setState(() => _isUploadingIcon = false);
    if (result.isSuccess) {
      if (_storeInfo?.iconUrl != null) {
        await BannerImageCache.instance.invalidate(_storeInfo!.iconUrl!);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Store icon updated successfully.'),
          backgroundColor: AppColors.success,
        ),
      );
      _loadDashboardData();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.failureOrNull?.message ?? 'Failed to upload store icon',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Widget _buildStatCard({
    required String title,
    required String count,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: const BorderSide(color: AppColors.borderSubtle, width: 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Icon(icon, size: 16, color: color),
                  ),
                ],
              ),
              Text(
                count,
                style: AppTextStyles.headlineSmall.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                subtitle,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textTertiary,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
