import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../application/wishlist_notifier.dart';
import '../../cart/application/cart_notifier.dart';
import '../widgets/customer_scope.dart';
import '../widgets/product_card.dart';
import '../widgets/product_detail_sheet.dart';

/// Dedicated screen displaying the customer's saved wishlist products.
class WishlistScreen extends StatelessWidget {
  final WishlistNotifier? wishlistNotifier;
  final CartNotifier? cartNotifier;
  final String currency;
  final VoidCallback? onBrowseProducts;

  const WishlistScreen({
    super.key,
    this.wishlistNotifier,
    this.cartNotifier,
    this.currency = AppConstants.defaultCurrency,
    this.onBrowseProducts,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveWishlist =
        wishlistNotifier ?? CustomerScope.wishlistNotifierOf(context);
    final effectiveCart =
        cartNotifier ?? CustomerScope.maybeOf(context)?.cartNotifier;

    return Scaffold(
      backgroundColor: context.scaffoldBgColor,
      appBar: AppBar(
        title: const Text(
          'Wishlist',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        actions: [
          if (effectiveWishlist != null)
            ListenableBuilder(
              listenable: effectiveWishlist,
              builder: (context, _) {
                if (effectiveWishlist.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Center(
                  child: Container(
                    key: const Key('wishlist_count_badge'),
                    margin: const EdgeInsets.only(right: AppDimensions.spacingMd),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.primarySoftBgColor,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusFull,
                      ),
                    ),
                    child: Text(
                      '${effectiveWishlist.count} saved',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.primaryAccentTextColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      body: SafeArea(
        child: effectiveWishlist == null
            ? _buildEmptyState(context)
            : ListenableBuilder(
                listenable: effectiveWishlist,
                builder: (context, _) {
                  final items = effectiveWishlist.items;
                  if (items.isEmpty) {
                    return _buildEmptyState(context);
                  }

                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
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

                      return GridView.builder(
                        key: const Key('wishlist_grid'),
                        padding: const EdgeInsets.all(AppDimensions.spacingMd),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          mainAxisExtent: cardHeight,
                          crossAxisSpacing: 12.0,
                          mainAxisSpacing: 12.0,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final product = items[index];
                          return ProductCard(
                            key: Key('wishlist_product_card_${product.id}'),
                            product: product,
                            currency: currency,
                            cartNotifier: effectiveCart,
                            wishlistNotifier: effectiveWishlist,
                            onTap: () {
                              ProductDetailSheet.show(
                                context,
                                product: product,
                                cartNotifier: effectiveCart,
                                wishlistNotifier: effectiveWishlist,
                                currency: currency,
                              );
                            },
                          );
                        },
                      );
                    },
                  );
                },
              ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final canPop = Navigator.of(context).canPop();

    return Center(
      key: const Key('wishlist_empty_state'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppDimensions.spacingLg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.spacingXl,
              vertical: AppDimensions.spacingXl,
            ),
            decoration: BoxDecoration(
              color: context.surfaceBgColor,
              borderRadius: BorderRadius.circular(AppDimensions.radiusXl),
              border: Border.all(color: context.borderSubtleColor),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: context.primarySoftBgColor,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.favorite_border_rounded,
                    size: 38,
                    color: context.primaryAccentTextColor,
                  ),
                ),
                const SizedBox(height: AppDimensions.spacingMd),
                Text(
                  'Your Wishlist is Empty',
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: context.textPrimaryColor,
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppDimensions.spacingSm),
                Text(
                  'Tap the heart icon on any product to save your favourites here for quick access.',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: context.textSecondaryColor,
                    height: 1.45,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (onBrowseProducts != null || canPop) ...[
                  const SizedBox(height: AppDimensions.spacingLg),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const Key('wishlist_browse_button'),
                      onPressed: () {
                        if (onBrowseProducts != null) {
                          onBrowseProducts!();
                        } else if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        }
                      },
                      icon: const Icon(Icons.storefront_outlined, size: 18),
                      label: const Text('Browse Products'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
