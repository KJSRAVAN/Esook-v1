import 'package:flutter/material.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/constants/storage_keys.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/storage/flutter_secure_storage_impl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../banners/data/repositories/banner_repository_impl.dart';
import '../../../banners/domain/repositories/banner_repository.dart';
import '../../../banners/presentation/screens/banner_management_screen.dart';
import '../../domain/models/admin_store_model.dart';
import '../../domain/models/admin_user_model.dart';
import '../../domain/repositories/admin_stores_repository.dart';
import '../../domain/repositories/admin_users_repository.dart';
import '../widgets/admin_scope.dart';
import '../widgets/admin_stat_card.dart';

/// Super Admin console overview dashboard showing real system statistics.
class AdminDashboardScreen extends StatefulWidget {
  final AdminUsersRepository? usersRepository;
  final AdminStoresRepository? storesRepository;
  final BannerRepository? bannerRepository;
  final ValueChanged<int>? onNavigateTab;

  const AdminDashboardScreen({
    super.key,
    this.usersRepository,
    this.storesRepository,
    this.bannerRepository,
    this.onNavigateTab,
  });

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  bool _isLoading = true;
  bool _hasLoadedInitial = false;
  String? _errorMessage;
  String? _warningMessage;

  List<AdminUserModel> _users = const [];
  List<AdminStoreModel> _stores = const [];
  int _totalUsersCount = 0;

  AdminUsersRepository get _usersRepo =>
      widget.usersRepository ?? AdminScope.usersRepositoryOf(context);

  AdminStoresRepository get _storesRepo =>
      widget.storesRepository ?? AdminScope.storesRepositoryOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasLoadedInitial) {
      _hasLoadedInitial = true;
      _loadDashboardData();
    }
  }

  Future<void> _loadDashboardData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _warningMessage = null;
    });

    final results = await Future.wait<dynamic>([
      _usersRepo.getUsers(page: 1, limit: 100),
      _storesRepo.getStores(),
    ]);
    final usersResult = results[0];
    final storesResult = results[1];

    if (!mounted) return;

    // Both succeeded
    if (usersResult.isSuccess && storesResult.isSuccess) {
      final userPage = usersResult.dataOrNull!;
      setState(() {
        _users = userPage.users;
        _totalUsersCount = userPage.total;
        _stores = storesResult.dataOrNull ?? [];
        _isLoading = false;
        _errorMessage = null;
        _warningMessage = null;
      });
      return;
    }

    // Partial success: Users succeeded, Stores failed
    if (usersResult.isSuccess && !storesResult.isSuccess) {
      final userPage = usersResult.dataOrNull!;
      setState(() {
        _users = userPage.users;
        _totalUsersCount = userPage.total;
        _stores = const [];
        _isLoading = false;
        _errorMessage = null;
        _warningMessage =
            'Store statistics unavailable: ${storesResult.failureOrNull?.message ?? "Database schema mismatch"}. User metrics are live.';
      });
      return;
    }

    // Partial success: Stores succeeded, Users failed
    if (!usersResult.isSuccess && storesResult.isSuccess) {
      setState(() {
        _users = const [];
        _totalUsersCount = 0;
        _stores = storesResult.dataOrNull ?? [];
        _isLoading = false;
        _errorMessage = null;
        _warningMessage =
            'User statistics unavailable: ${usersResult.failureOrNull?.message ?? "Failed to load users"}. Store data is live.';
      });
      return;
    }

    // Total failure: Both failed
    final error =
        usersResult.failureOrNull?.message ??
        storesResult.failureOrNull?.message ??
        'Failed to load dashboard metrics';
    setState(() {
      _isLoading = false;
      _errorMessage = error;
      _warningMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Admin Dashboard'),
        actions: [
          IconButton(
            key: const Key('dashboard_refresh_button'),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadDashboardData,
          ),
        ],
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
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
                key: const Key('dashboard_retry_button'),
                onPressed: _loadDashboardData,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    final customerCount = _users.where((u) => u.role.isCustomer).length;
    final staffCount = _users.where((u) => u.role.isStoreStaff).length;
    final driverCount = _users
        .where(
          (u) => u.role.isDeliveryRider || u.rawRole?.toUpperCase() == 'DRIVER',
        )
        .length;
    final activeStoreCount = _stores.where((s) => s.isActive).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppDimensions.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'System Overview',
            style: AppTextStyles.headlineSmall.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppDimensions.spacingXs),
          Text(
            'Live platform state and core entities',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppDimensions.spacingMd),

          if (_warningMessage != null) ...[
            Container(
              key: const Key('dashboard_warning_banner'),
              margin: const EdgeInsets.only(bottom: AppDimensions.spacingMd),
              padding: const EdgeInsets.all(AppDimensions.spacingSm + 4),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.warning,
                    size: 20,
                  ),
                  const SizedBox(width: AppDimensions.spacingSm),
                  Expanded(
                    child: Text(
                      _warningMessage!,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Stat Grid
          LayoutBuilder(
            builder: (context, constraints) {
              final crossAxisCount = constraints.maxWidth > 800
                  ? 4
                  : constraints.maxWidth > 500
                  ? 2
                  : 2;

              final isStoresUnavailable = _stores.isEmpty &&
                  _warningMessage != null &&
                  _warningMessage!.contains('Store');

              return GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: AppDimensions.spacingMd,
                mainAxisSpacing: AppDimensions.spacingMd,
                childAspectRatio: 1.3,
                children: [
                  AdminStatCard(
                    title: 'Stores',
                    value: isStoresUnavailable ? '--' : '${_stores.length}',
                    subtitle: isStoresUnavailable
                        ? 'Unavailable'
                        : '$activeStoreCount Active',
                    icon: Icons.storefront_rounded,
                    iconColor: AppColors.primary,
                    iconBgColor: AppColors.primaryLight,
                    onTap: () => widget.onNavigateTab?.call(1),
                  ),
                  AdminStatCard(
                    title: 'Total Users',
                    value: '$_totalUsersCount',
                    subtitle: '$customerCount Customers',
                    icon: Icons.people_alt_rounded,
                    iconColor: const Color(0xFF2563EB),
                    iconBgColor: const Color(0xFFEFF6FF),
                    onTap: () => widget.onNavigateTab?.call(2),
                  ),
                  AdminStatCard(
                    title: 'Drivers',
                    value: '$driverCount',
                    subtitle: 'Delivery Fleet',
                    icon: Icons.delivery_dining_rounded,
                    iconColor: const Color(0xFFEA580C),
                    iconBgColor: const Color(0xFFFFF7ED),
                    onTap: () => widget.onNavigateTab?.call(3),
                  ),
                  AdminStatCard(
                    title: 'Staff / Mgrs',
                    value: '$staffCount',
                    subtitle: 'Store Operations',
                    icon: Icons.badge_outlined,
                    iconColor: const Color(0xFF7C3AED),
                    iconBgColor: const Color(0xFFF5F3FF),
                    onTap: () => widget.onNavigateTab?.call(2),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppDimensions.spacingLg),

          // Quick Navigation Links
          Text(
            'Management Portals',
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
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                    ),
                    child: const Icon(
                      Icons.storefront_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'Store Management',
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
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                    ),
                    child: const Icon(
                      Icons.people_alt_rounded,
                      color: Color(0xFF2563EB),
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'User Directory',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => widget.onNavigateTab?.call(2),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                    ),
                    child: const Icon(
                      Icons.delivery_dining_rounded,
                      color: Color(0xFFEA580C),
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'Rider / Driver Management',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => widget.onNavigateTab?.call(3),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                    ),
                    child: const Icon(
                      Icons.receipt_long_outlined,
                      color: Color(0xFF334155),
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'Orders Oversight',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => widget.onNavigateTab?.call(4),
                ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('admin_global_banners_tile'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                    ),
                    child: const Icon(
                      Icons.view_carousel_outlined,
                      color: Color(0xFFD97706),
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'Global Banners',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    final apiClient = AdminScope.apiClientOf(context);
                    final repo = widget.bannerRepository ??
                        BannerRepositoryImpl(
                          apiClient:
                              apiClient ??
                              DefaultApiClient(
                                baseUrl: AppConfig.fromEnvironment().apiBaseUrl,
                                tokenProvider: () =>
                                    const FlutterSecureStorageImpl().read(
                                      key: StorageKeys.authToken,
                                    ),
                              ),
                        );
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => BannerManagementScreen(
                          storeId: null,
                          title: 'Global Banners',
                          bannerRepository: repo,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
