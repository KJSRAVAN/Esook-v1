import 'package:flutter/material.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/storage_keys.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/notifications/fcm_push_service.dart';
import '../../../../core/routing/app_routes.dart';
import '../../../../core/storage/flutter_secure_storage_impl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/theme_controller.dart';
import '../../../../core/utils/external_url_helper.dart';
import '../../../auth/data/repositories/auth_repository_impl.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../../../auth/presentation/widgets/account_deletion_helper.dart';
import '../../../auth/presentation/widgets/auth_scope.dart';
import '../../application/points_notifier.dart';
import '../../application/wishlist_notifier.dart';
import '../../domain/repositories/customer_address_repository.dart';
import '../widgets/customer_scope.dart';
import '../widgets/notification_settings_card.dart';
import 'customer_addresses_screen.dart';
import 'customer_edit_profile_screen.dart';
import 'wishlist_screen.dart';

/// Customer Account screen displaying the authenticated user profile and settings.
///
/// Features:
/// - Real authenticated profile display (name, phone, verified email, customer role badge, active status).
/// - "Edit Profile" action navigating to [CustomerEditProfileScreen].
/// - "Wishlist" entry navigating to [WishlistScreen] with live saved count.
/// - "Sign Out" action delegating to [AuthRepository.logout].
class CustomerAccountScreen extends StatefulWidget {
  final AuthRepository? authRepository;
  final FcmPushService? pushService;
  final UserModel? initialUser;
  final PointsNotifier? pointsNotifier;
  final WishlistNotifier? wishlistNotifier;
  final CustomerAddressRepository? addressRepository;
  final ThemeController? themeController;
  final String currency;

  const CustomerAccountScreen({
    super.key,
    this.authRepository,
    this.pushService,
    this.initialUser,
    this.pointsNotifier,
    this.wishlistNotifier,
    this.addressRepository,
    this.themeController,
    this.currency = AppConstants.defaultCurrency,
  });

  @override
  State<CustomerAccountScreen> createState() => _CustomerAccountScreenState();
}

class _CustomerAccountScreenState extends State<CustomerAccountScreen> {
  UserModel? _currentUser;
  bool _isLoading = false;
  bool _isLoggingOut = false;
  bool _isDeletingAccount = false;

  AuthRepository get _repository {
    if (widget.authRepository != null) return widget.authRepository!;
    final fromScope = AuthScope.maybeOf(context);
    if (fromScope != null) return fromScope;
    final config = AppConfig.fromEnvironment();
    final secureStorage = const FlutterSecureStorageImpl();
    final apiClient = DefaultApiClient(
      baseUrl: config.apiBaseUrl,
      tokenProvider: () => secureStorage.read(key: StorageKeys.authToken),
      timeout: config.connectTimeout,
    );
    return AuthRepositoryImpl(
      apiClient: apiClient,
      secureStorage: secureStorage,
    );
  }

  PointsNotifier? get _pointsNotifier =>
      widget.pointsNotifier ?? CustomerScope.pointsNotifierOf(context);

  WishlistNotifier? get _wishlistNotifier =>
      widget.wishlistNotifier ?? CustomerScope.wishlistNotifierOf(context);

  CustomerAddressRepository? get _addressRepository =>
      widget.addressRepository ?? CustomerScope.addressRepositoryOf(context);

  FcmPushService? get _pushService =>
      widget.pushService ?? AuthScope.pushServiceOf(context);

  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialUser != null) {
      _currentUser = widget.initialUser;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isInitialized) {
      _isInitialized = true;
      if (_currentUser == null) {
        _loadUser();
      }
    }
  }

  Future<void> _loadUser() async {
    setState(() => _isLoading = true);

    final result = await _repository.getCurrentUser();
    _pointsNotifier?.refresh();

    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (result.isSuccess) {
        _currentUser = result.dataOrNull;
      }
    });
  }

  Future<void> _handleLogout(BuildContext context) async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);

    CustomerScope.maybeOf(context)?.cartNotifier.reset();
    _wishlistNotifier?.reset();
    await _repository.logout();
    if (context.mounted) {
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
    }
  }

  Future<void> _navigateToEditProfile() async {
    if (_currentUser == null) return;

    final updated = await Navigator.of(context).push<UserModel>(
      MaterialPageRoute(
        builder: (_) => CustomerEditProfileScreen(
          authRepository: _repository,
          currentUser: _currentUser!,
        ),
      ),
    );

    if (updated != null && mounted) {
      setState(() {
        _currentUser = updated;
      });
    }
  }

  Future<void> _navigateToWishlist() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WishlistScreen(
          wishlistNotifier: _wishlistNotifier,
          cartNotifier: CustomerScope.maybeOf(context)?.cartNotifier,
          currency: widget.currency,
        ),
      ),
    );
  }

  Future<void> _navigateToAddresses() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CustomerAddressesScreen(
          addressRepository: _addressRepository,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wishlist = _wishlistNotifier;

    return Scaffold(
      backgroundColor: context.scaffoldBgColor,
      appBar: AppBar(
        title: const Text('Account'),
        backgroundColor: context.surfaceBgColor,
        foregroundColor: context.textPrimaryColor,
        elevation: 0,
        actions: [
          IconButton(
            key: const Key('account_refresh_button'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadUser,
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading && _currentUser == null
            ? const Center(
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                ),
              )
            : RefreshIndicator(
                onRefresh: _loadUser,
                color: AppColors.primary,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.spacingMd,
                    vertical: AppDimensions.spacingSm,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 500),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Main Profile Card
                          Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusMd,
                              ),
                              side: BorderSide(
                                color: context.borderSubtleColor,
                              ),
                            ),
                            color: context.surfaceBgColor,
                            child: Padding(
                              padding: const EdgeInsets.all(
                                AppDimensions.spacingMd,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Section Heading
                                  Row(
                                    children: [
                                      Container(
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryLight,
                                          borderRadius: BorderRadius.circular(
                                            AppDimensions.radiusMd,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.person_outline_rounded,
                                          size: 26,
                                          color: AppColors.primaryDark,
                                        ),
                                      ),
                                      const SizedBox(
                                        width: AppDimensions.spacingSm,
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Customer Account',
                                              style: AppTextStyles.titleMedium
                                                  .copyWith(
                                                    color: context
                                                        .textPrimaryColor,
                                                  ),
                                            ),
                                            Text(
                                              _currentUser
                                                          ?.fullName
                                                          .isNotEmpty ==
                                                      true
                                                  ? _currentUser!.fullName
                                                  : 'ESOUQ Customer',
                                              key: const Key(
                                                'account_user_name',
                                              ),
                                              style: theme.textTheme.bodyMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                    color: context
                                                        .textPrimaryColor,
                                                  ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            if (_currentUser
                                                    ?.phoneNumber
                                                    .isNotEmpty ==
                                                true)
                                              Text(
                                                _currentUser!.phoneNumber,
                                                key: const Key(
                                                  'account_user_phone',
                                                ),
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(
                                                      color: context
                                                          .textSecondaryColor,
                                                    ),
                                              ),
                                            if (_currentUser
                                                    ?.hasVerifiedEmail ==
                                                true) ...[
                                              const SizedBox(height: 4),
                                              Container(
                                                key: const Key(
                                                  'account_verified_badge',
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 7,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFFD1FAE5,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        AppDimensions
                                                            .radiusFull,
                                                      ),
                                                ),
                                                child: const Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.verified_rounded,
                                                      size: 12,
                                                      color: Color(0xFF047857),
                                                    ),
                                                    SizedBox(width: 3),
                                                    Text(
                                                      'Verified Account',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: Color(
                                                          0xFF047857,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.primaryLight,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppDimensions.radiusFull,
                                                  ),
                                            ),
                                            child: const Text(
                                              'Customer',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.primaryDark,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color:
                                                  (_currentUser?.isActive ??
                                                      true)
                                                  ? const Color(0xFFD1FAE5)
                                                  : const Color(0xFFFEE2E2),
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppDimensions.radiusFull,
                                                  ),
                                            ),
                                            child: Text(
                                              (_currentUser?.isActive ?? true)
                                                  ? 'Active'
                                                  : 'Inactive',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w600,
                                                color:
                                                    (_currentUser?.isActive ??
                                                        true)
                                                    ? const Color(0xFF059669)
                                                    : AppColors.error,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),

                                  const SizedBox(
                                    height: AppDimensions.spacingSm,
                                  ),
                                  const Divider(height: 1),

                                  // Edit Profile Action Tile
                                  ListTile(
                                    key: const Key('account_edit_profile_tile'),
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.edit_outlined,
                                      color: AppColors.primary,
                                      size: 20,
                                    ),
                                    title: const Text(
                                      'Edit Profile',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                    subtitle: Text(
                                      (_currentUser?.email
                                                  ?.trim()
                                                  .isNotEmpty ==
                                              true)
                                          ? 'Update your profile name'
                                          : 'Update your name and email address',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    trailing: const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 20,
                                      color: AppColors.textTertiary,
                                    ),
                                    onTap: _navigateToEditProfile,
                                  ),

                                  const Divider(height: 1),

                                  // Wishlist Action Tile
                                  ListTile(
                                    key: const Key('account_wishlist_tile'),
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.favorite_outline_rounded,
                                      color: AppColors.error,
                                      size: 20,
                                    ),
                                    title: Text(
                                      'Wishlist',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                        color: context.textPrimaryColor,
                                      ),
                                    ),
                                    subtitle: wishlist != null
                                        ? ListenableBuilder(
                                            listenable: wishlist,
                                            builder: (_, __) => Text(
                                              wishlist.isEmpty
                                                  ? 'View your saved products'
                                                  : '${wishlist.count} saved ${wishlist.count == 1 ? 'item' : 'items'}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color:
                                                    context.textSecondaryColor,
                                              ),
                                            ),
                                          )
                                        : Text(
                                            'View your saved products',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color:
                                                  context.textSecondaryColor,
                                            ),
                                          ),
                                    trailing: Icon(
                                      Icons.chevron_right_rounded,
                                      size: 20,
                                      color: context.textTertiaryColor,
                                    ),
                                    onTap: _navigateToWishlist,
                                  ),

                                  const Divider(height: 1),

                                  // My Addresses Action Tile
                                  ListTile(
                                    key: const Key('account_my_addresses_tile'),
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.location_on_outlined,
                                      color: AppColors.primary,
                                      size: 20,
                                    ),
                                    title: Text(
                                      'My Addresses',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                        color: context.textPrimaryColor,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Manage saved delivery addresses',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: context.textSecondaryColor,
                                      ),
                                    ),
                                    trailing: Icon(
                                      Icons.chevron_right_rounded,
                                      size: 20,
                                      color: context.textTertiaryColor,
                                    ),
                                    onTap: _navigateToAddresses,
                                  ),

                                  const Divider(height: 1),

                                  // Email row
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6.0,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.email_outlined,
                                          size: 16,
                                          color: context.textSecondaryColor,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Email: ',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: context.textTertiaryColor,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            _currentUser?.email != null &&
                                                    _currentUser!
                                                        .email!
                                                        .isNotEmpty
                                                ? _currentUser!.email!
                                                : 'Not set',
                                            key: const Key(
                                              'account_user_email',
                                            ),
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: context.textPrimaryColor,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (_currentUser?.email != null &&
                                            _currentUser!
                                                .email!
                                                .trim()
                                                .isNotEmpty &&
                                            _currentUser!.hasVerifiedEmail) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            key: const Key(
                                              'account_email_verified_badge',
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.primaryLight,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppDimensions.radiusFull,
                                                  ),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.verified_outlined,
                                                  size: 11,
                                                  color: AppColors.primaryDark,
                                                ),
                                                SizedBox(width: 3),
                                                Text(
                                                  'Verified',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                    color:
                                                        AppColors.primaryDark,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          const SizedBox(height: AppDimensions.spacingSm),

                          // Loyalty Points Card
                          _buildLoyaltyPointsCard(theme),

                          const SizedBox(height: AppDimensions.spacingSm),

                          // Notification Settings Card
                          NotificationSettingsCard(pushService: _pushService),

                          const SizedBox(height: AppDimensions.spacingSm),

                          // Legal & Account Management
                          Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusMd,
                              ),
                              side: BorderSide(
                                color: context.borderSubtleColor,
                              ),
                            ),
                            color: context.surfaceBgColor,
                            child: Column(
                              children: [
                                ListTile(
                                  key: const Key('account_privacy_policy_tile'),
                                  dense: true,
                                  leading: const Icon(
                                    Icons.privacy_tip_outlined,
                                    color: AppColors.primary,
                                    size: 20,
                                  ),
                                  title: Text(
                                    'Privacy Policy',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                      color: context.textPrimaryColor,
                                    ),
                                  ),
                                  trailing: Icon(
                                    Icons.open_in_new_rounded,
                                    size: 18,
                                    color: context.textTertiaryColor,
                                  ),
                                  onTap: () => ExternalUrlHelper.openSafeUrl(
                                    AppConstants.privacyPolicyUrl,
                                  ),
                                ),
                                const Divider(height: 1),
                                ListTile(
                                  key: const Key('account_delete_account_tile'),
                                  dense: true,
                                  enabled:
                                      !_isDeletingAccount && !_isLoggingOut,
                                  leading: _isDeletingAccount
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.error,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.delete_outline_rounded,
                                          color: AppColors.error,
                                          size: 20,
                                        ),
                                  title: const Text(
                                    'Delete Account',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                      color: AppColors.error,
                                    ),
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                    color: AppColors.error,
                                  ),
                                  onTap: (_isDeletingAccount || _isLoggingOut)
                                      ? null
                                      : () async {
                                          setState(
                                            () => _isDeletingAccount = true,
                                          );
                                          await showDeleteAccountFlow(
                                            context,
                                            authRepository: _repository,
                                            onDeletedBeforeNavigate: () {
                                              CustomerScope.maybeOf(
                                                context,
                                              )?.cartNotifier.reset();
                                              _wishlistNotifier?.reset();
                                            },
                                          );
                                          if (mounted) {
                                            setState(
                                              () => _isDeletingAccount = false,
                                            );
                                          }
                                        },
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: AppDimensions.spacingMd),

                          // Sign Out Button
                          SizedBox(
                            height: AppDimensions.buttonHeight,
                            child: OutlinedButton.icon(
                              key: const Key('account_signout_button'),
                              onPressed: _isLoggingOut
                                  ? null
                                  : () => _handleLogout(context),
                              icon: _isLoggingOut
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.logout_rounded, size: 20),
                              label: Text(
                                _isLoggingOut ? 'Signing out...' : 'Sign Out',
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.error,
                                side: const BorderSide(color: AppColors.error),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppDimensions.radiusSm,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildLoyaltyPointsCard(ThemeData theme) {
    final notifier = _pointsNotifier;
    if (notifier == null) {
      return Card(
        key: const Key('account_loyalty_points_card'),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
          side: BorderSide(color: context.borderSubtleColor),
        ),
        color: context.surfaceBgColor,
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingMd),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                ),
                child: const Icon(
                  Icons.stars_rounded,
                  size: 24,
                  color: Color(0xFFD97706),
                ),
              ),
              const SizedBox(width: AppDimensions.spacingSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Loyalty Points',
                      style: AppTextStyles.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Available Points: 0',
                      key: const Key('account_points_balance_text'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFD97706),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: notifier,
      builder: (context, _) {
        final balance = notifier.balance;
        final info = notifier.pointsInfo;
        final monetaryVal = info?.monetaryValue ?? 0.0;
        final rate = info?.pointsPerCurrencyUnit ?? 0.10;

        return Card(
          key: const Key('account_loyalty_points_card'),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
            side: const BorderSide(color: AppColors.borderSubtle),
          ),
          color: AppColors.surface,
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.spacingMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusMd,
                        ),
                      ),
                      child: const Icon(
                        Icons.stars_rounded,
                        size: 24,
                        color: Color(0xFFD97706),
                      ),
                    ),
                    const SizedBox(width: AppDimensions.spacingSm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Loyalty Points',
                            style: AppTextStyles.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          if (notifier.isLoading && info == null)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Color(0xFFD97706),
                                ),
                              ),
                            )
                          else
                            Text(
                              'Available Points: $balance',
                              key: const Key('account_points_balance_text'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFD97706),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (balance > 0) ...[
                  const SizedBox(height: AppDimensions.spacingSm),
                  const Divider(height: 1),
                  const SizedBox(height: AppDimensions.spacingSm),
                  Text(
                    'Worth ${monetaryVal.toStringAsFixed(2)} ${widget.currency} (1 pt = ${rate.toStringAsFixed(2)} ${widget.currency})',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Redeemable at checkout for discounts on eligible orders.',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textTertiary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
