import 'package:flutter/material.dart';

import '../../../../core/cache/cached_banner_image.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/esouq_logo.dart';
import '../../../banners/domain/repositories/banner_repository.dart';
import '../../../banners/presentation/widgets/banner_carousel.dart';
import '../../application/points_notifier.dart';
import '../../application/wishlist_notifier.dart';
import '../../cart/application/cart_notifier.dart';
import '../../cart/presentation/screens/cart_screen.dart';
import '../../domain/models/product_model.dart';
import '../../domain/models/store_model.dart';
import '../../domain/repositories/product_repository.dart';
import '../../domain/repositories/store_repository.dart';
import '../widgets/category_filter_bar.dart';
import '../widgets/customer_points_badge.dart';
import '../widgets/customer_scope.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail_sheet.dart';
import '../widgets/store_selection_view.dart';
import 'customer_order_history_screen.dart';
import 'wishlist_screen.dart';

/// Customer Market Screen displaying the cleaned-up customer home (supermarket
/// discovery + global banners) and, once selected, the coordinated Sliver-based
/// store shopping experience with search, banners, categories, Top Deals, and
/// responsive product grid.
class CustomerMarketScreen extends StatefulWidget {
  final ProductRepository? productRepository;
  final StoreRepository? storeRepository;
  final ValueNotifier<StoreModel?>? selectedStoreNotifier;
  final CartNotifier? cartNotifier;
  final PointsNotifier? pointsNotifier;
  final WishlistNotifier? wishlistNotifier;
  final VoidCallback? onViewCart;
  final VoidCallback? onOpenOrderHistory;
  final BannerRepository? bannerRepository;
  final String currency;

  const CustomerMarketScreen({
    super.key,
    this.productRepository,
    this.storeRepository,
    this.selectedStoreNotifier,
    this.cartNotifier,
    this.pointsNotifier,
    this.wishlistNotifier,
    this.onViewCart,
    this.onOpenOrderHistory,
    this.bannerRepository,
    this.currency = AppConstants.defaultCurrency,
  });

  @override
  State<CustomerMarketScreen> createState() => _CustomerMarketScreenState();
}

class _CustomerMarketScreenState extends State<CustomerMarketScreen> {
  final _searchController = TextEditingController();
  final _homeStoreSearchController = TextEditingController();
  final ValueNotifier<int> _homeNearbyTrigger = ValueNotifier<int>(0);

  bool _isLoading = false;
  String? _errorMessage;
  List<ProductModel> _allProducts = [];
  String _selectedCategory = 'All';
  bool _offersOnly = false;
  String _searchQuery = '';
  String _homeStoreSearchQuery = '';
  String? _lastLoadedStoreId;

  ProductRepository get _productRepo =>
      widget.productRepository ?? CustomerScope.productRepositoryOf(context);

  StoreRepository get _storeRepo =>
      widget.storeRepository ?? CustomerScope.storeRepositoryOf(context);

  ValueNotifier<StoreModel?> get _storeNotifier =>
      widget.selectedStoreNotifier ??
      CustomerScope.of(context).selectedStoreNotifier;

  CartNotifier? get _cartNotifier =>
      widget.cartNotifier ?? CustomerScope.maybeOf(context)?.cartNotifier;

  WishlistNotifier? get _wishlistNotifier =>
      widget.wishlistNotifier ?? CustomerScope.wishlistNotifierOf(context);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _homeStoreSearchController.addListener(_onHomeStoreSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _storeNotifier.addListener(_onSelectedStoreChanged);
      _checkAndLoadCatalog();
    });
  }

  @override
  void dispose() {
    _storeNotifier.removeListener(_onSelectedStoreChanged);
    _searchController.removeListener(_onSearchChanged);
    _homeStoreSearchController.removeListener(_onHomeStoreSearchChanged);
    _searchController.dispose();
    _homeStoreSearchController.dispose();
    _homeNearbyTrigger.dispose();
    super.dispose();
  }

  void _onHomeStoreSearchChanged() {
    final query = _homeStoreSearchController.text.trim();
    if (query != _homeStoreSearchQuery) {
      setState(() {
        _homeStoreSearchQuery = query;
      });
    }
  }

  void _onSearchChanged() {
    final query = _searchController.text.trim();
    if (query != _searchQuery) {
      setState(() {
        _searchQuery = query;
      });
    }
  }

  void _onSelectedStoreChanged() {
    final store = _storeNotifier.value;
    if (store != null && store.id != _lastLoadedStoreId) {
      _selectedCategory = 'All';
      _offersOnly = false;
      _searchController.clear();
      _loadCatalog(store.id);
    } else if (store == null) {
      setState(() {
        _allProducts = [];
        _lastLoadedStoreId = null;
        _selectedCategory = 'All';
        _offersOnly = false;
      });
    }
  }

  void _checkAndLoadCatalog() {
    final store = _storeNotifier.value;
    if (store != null) {
      _loadCatalog(store.id);
    }
  }

  Future<void> _loadCatalog(String storeId) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _lastLoadedStoreId = storeId;
    });

    final result = await _productRepo.getProductsByStore(storeId);

    if (!mounted) return;

    if (result.isSuccess) {
      final loaded = result.dataOrNull ?? [];
      _wishlistNotifier?.syncUpdatedProducts(loaded);
      setState(() {
        _isLoading = false;
        _allProducts = loaded;
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage =
            result.failureOrNull?.message ?? 'Failed to load catalog';
      });
    }
  }

  List<String> _extractCategories() {
    final categories = <String>{'All'};
    for (final product in _allProducts) {
      if (product.category != null && product.category!.trim().isNotEmpty) {
        categories.add(product.category!.trim());
      }
    }
    return categories.toList();
  }

  List<ProductModel> _getTopDealProducts() {
    return _allProducts.where((p) => p.hasOffer).toList();
  }

  List<ProductModel> _getFilteredProducts() {
    return _allProducts.where((product) {
      if (_offersOnly && !product.hasOffer) {
        return false;
      }

      if (_selectedCategory != 'All') {
        if (product.category == null ||
            product.category!.toLowerCase() !=
                _selectedCategory.toLowerCase()) {
          return false;
        }
      }

      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final nameMatch = product.name.toLowerCase().contains(query);
        final descMatch =
            product.description != null &&
            product.description!.toLowerCase().contains(query);
        final catMatch =
            product.category != null &&
            product.category!.toLowerCase().contains(query);

        if (!nameMatch && !descMatch && !catMatch) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  void _openStoreSelector() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.surfaceBgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppDimensions.radiusLg),
        ),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.75,
            ),
            child: StoreSelectionView(
              storeRepository: _storeRepo,
              currentSelectedStore: _storeNotifier.value,
              onStoreSelected: (selectedStore) {
                _storeNotifier.value = selectedStore;
                Navigator.of(sheetContext).pop();
              },
              onCancel: () => Navigator.of(sheetContext).pop(),
            ),
          ),
        );
      },
    );
  }

  void _openWishlist() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WishlistScreen(
          wishlistNotifier: _wishlistNotifier,
          cartNotifier: _cartNotifier,
          currency: widget.currency,
        ),
      ),
    );
  }

  void _openOrderHistory() {
    if (widget.onOpenOrderHistory != null) {
      widget.onOpenOrderHistory!();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CustomerOrderHistoryScreen(
          orderRepository: CustomerScope.maybeOf(context)?.orderRepository,
          cartNotifier: _cartNotifier,
        ),
      ),
    );
  }

  Widget _buildOverflowMenu({Color? iconColor}) {
    return PopupMenuButton<String>(
      key: const Key('customer_market_overflow_menu'),
      icon: Icon(Icons.more_vert_rounded, color: iconColor),
      tooltip: 'More options',
      onSelected: (val) {
        if (val == 'wishlist') {
          _openWishlist();
        } else if (val == 'order_history') {
          _openOrderHistory();
        }
      },
      itemBuilder: (ctx) => [
        PopupMenuItem<String>(
          key: const Key('menu_wishlist'),
          value: 'wishlist',
          child: Row(
            children: [
              const Icon(
                Icons.favorite_outline_rounded,
                size: 20,
                color: AppColors.error,
              ),
              const SizedBox(width: 8),
              Text('Wishlist', style: TextStyle(color: ctx.textPrimaryColor)),
            ],
          ),
        ),
        PopupMenuItem<String>(
          key: const Key('menu_order_history'),
          value: 'order_history',
          child: Row(
            children: [
              Icon(
                Icons.receipt_long_outlined,
                size: 20,
                color: ctx.textPrimaryColor,
              ),
              const SizedBox(width: 8),
              Text(
                'Order History',
                style: TextStyle(color: ctx.textPrimaryColor),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWishlistIconButton({
    required Key buttonKey,
    Color? iconColor,
  }) {
    final notifier = _wishlistNotifier;
    if (notifier == null) {
      return IconButton(
        key: buttonKey,
        onPressed: _openWishlist,
        tooltip: 'Wishlist',
        icon: Icon(Icons.favorite_outline_rounded, color: iconColor),
      );
    }

    return ListenableBuilder(
      listenable: notifier,
      builder: (context, _) {
        final count = notifier.count;
        return IconButton(
          key: buttonKey,
          onPressed: _openWishlist,
          tooltip: 'Wishlist',
          icon: Badge(
            isLabelVisible: count > 0,
            label: Text(count > 99 ? '99+' : '$count'),
            backgroundColor: AppColors.error,
            child: Icon(
              count > 0
                  ? Icons.favorite_rounded
                  : Icons.favorite_outline_rounded,
              color: count > 0 ? AppColors.error : iconColor,
            ),
          ),
        );
      },
    );
  }

  /// Compact emerald header + global banners scrolled cleanly with the home store list.
  Widget _buildCustomerHomeHeader(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = isDark ? const Color(0xFF065F46) : AppColors.primary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: headerBg,
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(20),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.spacingMd,
            AppDimensions.spacingSm,
            AppDimensions.spacingSm,
            AppDimensions.spacingMd,
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const EsouqLogo(
                      key: Key('customer_home_logo'),
                      size: 34,
                      borderRadius: AppDimensions.radiusSm,
                      lightOnDark: true,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        AppConstants.appName,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    CustomerPointsBadge(
                      pointsNotifier: widget.pointsNotifier,
                      currency: widget.currency,
                    ),
                    _buildWishlistIconButton(
                      buttonKey: const Key('home_wishlist_button'),
                      iconColor: Colors.white,
                    ),
                    _buildOverflowMenu(iconColor: Colors.white),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: context.surfaceBgColor,
                    borderRadius: BorderRadius.circular(
                      AppDimensions.radiusFull,
                    ),
                    border: Border.all(
                      color: context.borderSubtleColor.withValues(alpha: 0.7),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: TextField(
                    key: const Key('home_store_search_field'),
                    controller: _homeStoreSearchController,
                    textAlignVertical: TextAlignVertical.center,
                    style: TextStyle(
                      color: context.textPrimaryColor,
                      fontSize: 13.5,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search supermarkets by name or area...',
                      hintStyle: AppTextStyles.bodyMedium.copyWith(
                        color: context.textTertiaryColor,
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor: context.surfaceBgColor,
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: context.textTertiaryColor,
                        size: 20,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 42,
                        minHeight: 40,
                      ),
                      suffixIcon: _homeStoreSearchQuery.isNotEmpty
                          ? IconButton(
                              key: const Key('home_store_search_clear'),
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () =>
                                  _homeStoreSearchController.clear(),
                              tooltip: 'Clear',
                            )
                          : null,
                      suffixIconConstraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.only(
                        right: AppDimensions.spacingMd,
                        top: 10,
                        bottom: 10,
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  key: const Key('home_location_trigger'),
                  onTap: () => _homeNearbyTrigger.value++,
                  borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: 15,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Tap to detect nearby supermarkets',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: Colors.white.withValues(alpha: 0.94),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(
                          Icons.my_location_rounded,
                          size: 14,
                          color: Colors.white70,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        BannerCarousel(
          key: const Key('customer_home_global_banners'),
          storeId: null,
          bannerRepository: widget.bannerRepository,
          height: 134,
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.spacingMd,
            AppDimensions.spacingSm,
            AppDimensions.spacingMd,
            2,
          ),
        ),
      ],
    );
  }

  /// Store header + search block placed as an unpinned Sliver at the top of the store page.
  Widget _buildStoreHeaderAndSearch(
    BuildContext context,
    StoreModel currentStore,
  ) {
    final isOpen = currentStore.isActive;

    return Container(
      key: const Key('market_store_header'),
      color: context.surfaceBgColor,
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.spacingMd,
        AppDimensions.spacingSm,
        AppDimensions.spacingSm,
        AppDimensions.spacingSm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  key: const Key('market_store_switcher_button'),
                  onTap: _openStoreSelector,
                  borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4.0,
                      horizontal: 2.0,
                    ),
                    child: Row(
                      children: [
                        StoreIconAvatar(
                          iconUrl: currentStore.iconUrl,
                          cacheVersion: currentStore
                              .updatedAt
                              ?.millisecondsSinceEpoch
                              .toString(),
                          size: 42,
                          isActive: currentStore.isActive,
                        ),
                        const SizedBox(width: AppDimensions.spacingSm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      currentStore.name,
                                      style: AppTextStyles.titleMedium.copyWith(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15.5,
                                        color: context.textPrimaryColor,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 18,
                                    color: context.primaryAccentTextColor,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (currentStore.area.isNotEmpty)
                                    Text(
                                      currentStore.area,
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: context.textSecondaryColor,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  Container(
                                    key: const Key('market_store_status_badge'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isOpen
                                          ? const Color(0xFFD1FAE5)
                                          : context.scaffoldBgColor,
                                      borderRadius: BorderRadius.circular(
                                        AppDimensions.radiusFull,
                                      ),
                                    ),
                                    child: Text(
                                      isOpen ? 'Open' : 'Closed',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: isOpen
                                            ? const Color(0xFF047857)
                                            : context.textTertiaryColor,
                                      ),
                                    ),
                                  ),
                                  if (currentStore.distanceKm != null)
                                    Container(
                                      key: const Key(
                                        'market_store_distance_badge',
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.primarySoftBgColor,
                                        borderRadius: BorderRadius.circular(
                                          AppDimensions.radiusFull,
                                        ),
                                      ),
                                      child: Text(
                                        '${currentStore.distanceKm!.toStringAsFixed(1)} km',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: context.primaryAccentTextColor,
                                        ),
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
              ),
              CustomerPointsBadge(
                pointsNotifier: widget.pointsNotifier,
                currency: widget.currency,
              ),
              _buildWishlistIconButton(
                buttonKey: const Key('market_header_wishlist_button'),
                iconColor: context.textPrimaryColor,
              ),
              _buildOverflowMenu(iconColor: context.textPrimaryColor),
            ],
          ),
          const SizedBox(height: AppDimensions.spacingSm),
          Padding(
            padding: const EdgeInsets.only(right: AppDimensions.spacingSm),
            child: TextField(
              key: const Key('market_search_text_field'),
              controller: _searchController,
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                hintText: 'Search products in ${currentStore.name}...',
                hintStyle: AppTextStyles.bodyMedium.copyWith(
                  color: context.textTertiaryColor,
                  fontSize: 13,
                ),
                filled: true,
                fillColor: context.scaffoldBgColor,
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: context.textTertiaryColor,
                  size: 20,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 42,
                  minHeight: 40,
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        key: const Key('market_search_clear_button'),
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () => _searchController.clear(),
                        tooltip: 'Clear search',
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 40,
                  minHeight: 40,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
                  borderSide: BorderSide(color: context.borderSubtleColor),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
                  borderSide: BorderSide(color: context.borderSubtleColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.5,
                  ),
                ),
                contentPadding: const EdgeInsets.only(
                  right: AppDimensions.spacingMd,
                  top: 10,
                  bottom: 10,
                ),
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopDealsSection(List<ProductModel> topDeals) {
    return Container(
      key: const Key('market_top_deals_section'),
      margin: const EdgeInsets.only(top: AppDimensions.spacingSm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.spacingMd,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Top Deals for You',
                    style: AppTextStyles.titleMedium.copyWith(
                      fontWeight: FontWeight.w800,
                      color: context.textPrimaryColor,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const Key('top_deals_view_all_button'),
                  onPressed: () {
                    setState(() {
                      _offersOnly = !_offersOnly;
                      if (_offersOnly) {
                        _selectedCategory = 'All';
                      }
                    });
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: context.primaryAccentTextColor,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _offersOnly ? 'Show All' : 'View All',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.chevron_right_rounded, size: 18),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 222,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.spacingMd,
              ),
              itemCount: topDeals.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final product = topDeals[index];
                return SizedBox(
                  width: 158,
                  child: ProductCard(
                    key: Key('top_deal_card_${product.id}'),
                    keyPrefix: 'top_deal_',
                    product: product,
                    currency: widget.currency,
                    cartNotifier: _cartNotifier,
                    wishlistNotifier: _wishlistNotifier,
                    onTap: () {
                      ProductDetailSheet.show(
                        context,
                        product: product,
                        cartNotifier: _cartNotifier,
                        wishlistNotifier: _wishlistNotifier,
                        currency: widget.currency,
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogSectionHeader(int count) {
    final title = _offersOnly
        ? 'Top Deals'
        : _selectedCategory == 'All'
            ? 'All Products'
            : _selectedCategory;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.spacingMd,
        AppDimensions.spacingMd,
        AppDimensions.spacingMd,
        AppDimensions.spacingXs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: FontWeight.w800,
                color: context.textPrimaryColor,
              ),
            ),
          ),
          if (_offersOnly)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                label: const Text('All Items'),
                onPressed: () => setState(() => _offersOnly = false),
              ),
            ),
          Text(
            '$count ${count == 1 ? 'item' : 'items'}',
            style: AppTextStyles.bodySmall.copyWith(
              color: context.textSecondaryColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StoreModel?>(
      valueListenable: _storeNotifier,
      builder: (context, currentStore, _) {
        if (currentStore == null) {
          return Scaffold(
            backgroundColor: context.scaffoldBgColor,
            body: StoreSelectionView(
              customScrollViewKey: const Key('customer_home_scroll_view'),
              topHeader: _buildCustomerHomeHeader(context),
              searchQuery: _homeStoreSearchQuery,
              nearbyTrigger: _homeNearbyTrigger,
              storeRepository: _storeRepo,
              currentSelectedStore: null,
              onStoreSelected: (store) {
                _storeNotifier.value = store;
              },
            ),
          );
        }

        final categories = _extractCategories();
        final topDeals = _getTopDealProducts();
        final filteredProducts = _getFilteredProducts();
        final showCatalogChrome =
            !_isLoading && _errorMessage == null && _allProducts.isNotEmpty;

        return Scaffold(
          backgroundColor: context.scaffoldBgColor,
          body: SafeArea(
            child: CustomScrollView(
              key: const Key('market_custom_scroll_view'),
              slivers: [
                SliverToBoxAdapter(
                  child: _buildStoreHeaderAndSearch(context, currentStore),
                ),
                SliverToBoxAdapter(
                  child: BannerCarousel(
                    key: Key('store_banners_${currentStore.id}'),
                    storeId: currentStore.id,
                    bannerRepository: widget.bannerRepository,
                    height: 124,
                  ),
                ),
                if (showCatalogChrome)
                  SliverToBoxAdapter(
                    child: CategoryFilterBar(
                      categories: categories,
                      selectedCategory: _selectedCategory,
                      onCategorySelected: (cat) {
                        setState(() {
                          _selectedCategory = cat;
                          _offersOnly = false;
                        });
                      },
                    ),
                  ),
                if (showCatalogChrome &&
                    topDeals.isNotEmpty &&
                    _selectedCategory == 'All' &&
                    _searchQuery.isEmpty &&
                    !_offersOnly)
                  SliverToBoxAdapter(child: _buildTopDealsSection(topDeals)),
                if (showCatalogChrome)
                  SliverToBoxAdapter(
                    child: _buildCatalogSectionHeader(filteredProducts.length),
                  ),
                ..._buildCatalogSlivers(currentStore, filteredProducts),
              ],
            ),
          ),
          bottomNavigationBar: _buildPersistentCartBar(),
        );
      },
    );
  }

  List<Widget> _buildCatalogSlivers(
    StoreModel store,
    List<ProductModel> products,
  ) {
    if (_isLoading) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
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
                  'Loading products...',
                  style: TextStyle(color: AppColors.textTertiary, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    if (_errorMessage != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppDimensions.spacingLg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 48,
                    color: AppColors.error,
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),
                  Text(
                    'Could Not Load Products',
                    style: AppTextStyles.titleMedium,
                  ),
                  const SizedBox(height: AppDimensions.spacingXs),
                  Text(
                    _errorMessage!,
                    style: AppTextStyles.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppDimensions.spacingMd),
                  ElevatedButton.icon(
                    key: const Key('market_retry_button'),
                    onPressed: () => _loadCatalog(store.id),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Try Again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    if (_allProducts.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppDimensions.spacingXl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.inventory_2_outlined,
                    size: 52,
                    color: AppColors.textTertiary,
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),
                  Text(
                    'No Products in this Store',
                    style: AppTextStyles.titleMedium,
                  ),
                  const SizedBox(height: AppDimensions.spacingXs),
                  Text(
                    'This supermarket has not added catalog items yet. Try selecting another store.',
                    style: AppTextStyles.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppDimensions.spacingMd),
                  OutlinedButton.icon(
                    onPressed: _openStoreSelector,
                    icon: const Icon(Icons.storefront_rounded, size: 18),
                    label: const Text('Change Supermarket'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    if (products.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppDimensions.spacingXl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.search_off_rounded,
                    size: 48,
                    color: AppColors.textTertiary,
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),
                  Text('No Matching Products', style: AppTextStyles.titleMedium),
                  const SizedBox(height: AppDimensions.spacingXs),
                  Text(
                    'No items found matching "$_searchQuery" in $_selectedCategory.',
                    style: AppTextStyles.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppDimensions.spacingMd),
                  TextButton(
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _selectedCategory = 'All';
                        _offersOnly = false;
                      });
                    },
                    child: const Text('Clear Filters'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return [
      SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final crossAxisCount = width >= 900
              ? 4
              : width >= 600
                  ? 3
                  : 2;
          final cardHeight = crossAxisCount == 4
              ? 232.0
              : crossAxisCount == 3
                  ? 236.0
                  : 242.0;

          return SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.spacingMd,
              AppDimensions.spacingXs,
              AppDimensions.spacingMd,
              AppDimensions.spacingLg,
            ),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                mainAxisExtent: cardHeight,
                crossAxisSpacing: 12.0,
                mainAxisSpacing: 12.0,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final product = products[index];
                  return ProductCard(
                    key: Key('product_card_${product.id}'),
                    product: product,
                    currency: widget.currency,
                    cartNotifier: _cartNotifier,
                    wishlistNotifier: _wishlistNotifier,
                    onTap: () {
                      ProductDetailSheet.show(
                        context,
                        product: product,
                        cartNotifier: _cartNotifier,
                        wishlistNotifier: _wishlistNotifier,
                        currency: widget.currency,
                      );
                    },
                  );
                },
                childCount: products.length,
              ),
            ),
          );
        },
      ),
    ];
  }

  Widget? _buildPersistentCartBar() {
    final notifier = _cartNotifier;
    if (notifier == null) return null;

    return ListenableBuilder(
      listenable: notifier,
      builder: (context, _) {
        final itemCount = notifier.itemCount;
        if (itemCount <= 0) return const SizedBox.shrink();

        final subtotal = notifier.subtotal;

        return Container(
          key: const Key('market_persistent_cart_bar'),
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.spacingMd,
            vertical: AppDimensions.spacingSm,
          ),
          decoration: BoxDecoration(
            color: context.surfaceBgColor,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(20),
                blurRadius: 8,
                offset: const Offset(0, -2),
              ),
            ],
            border: Border(
              top: BorderSide(color: context.borderSubtleColor, width: 1),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: context.primarySoftBgColor,
                    borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                  ),
                  child: Icon(
                    Icons.shopping_bag_outlined,
                    color: context.primaryAccentTextColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AppDimensions.spacingSm),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$itemCount ${itemCount == 1 ? 'item' : 'items'} in cart',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: context.textSecondaryColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        CurrencyFormatter.format(
                          subtotal,
                          currency: widget.currency,
                        ),
                        style: AppTextStyles.titleMedium.copyWith(
                          fontWeight: FontWeight.w800,
                          color: context.primaryAccentTextColor,
                        ),
                      ),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  key: const Key('market_view_cart_button'),
                  onPressed: () {
                    if (widget.onViewCart != null) {
                      widget.onViewCart!();
                    } else {
                      final scope = CustomerScope.maybeOf(context);
                      final selectedStore = _storeNotifier.value;
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CartScreen(
                            cartNotifier: notifier,
                            orderRepository: scope?.orderRepository,
                            storeName: selectedStore?.name,
                            storeArea: selectedStore?.area,
                            currency: widget.currency,
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                  label: const Text('View Cart'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.spacingMd,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
