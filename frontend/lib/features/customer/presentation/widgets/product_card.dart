import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../application/wishlist_notifier.dart';
import '../../cart/application/cart_notifier.dart';
import '../../domain/models/product_model.dart';
import 'customer_scope.dart';

/// Card widget presenting a single product in the Market catalog grid with shared cart and wishlist integration.
class ProductCard extends StatelessWidget {
  final ProductModel product;
  final VoidCallback? onTap;
  final String currency;
  final CartNotifier? cartNotifier;
  final WishlistNotifier? wishlistNotifier;
  final String keyPrefix;

  const ProductCard({
    super.key,
    required this.product,
    this.onTap,
    this.currency = AppConstants.defaultCurrency,
    this.cartNotifier,
    this.wishlistNotifier,
    this.keyPrefix = '',
  });

  @override
  Widget build(BuildContext context) {
    final effectiveCartNotifier =
        cartNotifier ?? CustomerScope.maybeOf(context)?.cartNotifier;
    final effectiveWishlistNotifier =
        wishlistNotifier ?? CustomerScope.wishlistNotifierOf(context);

    return Card(
      clipBehavior: Clip.antiAlias,
      color: context.surfaceBgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(color: context.borderSubtleColor, width: 1.0),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Product Image / Fallback Area (compact 40% vertical proportion)
            Expanded(
              flex: 2,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: context.scaffoldBgColor,
                    child:
                        product.imageUrl != null && product.imageUrl!.isNotEmpty
                        ? Image.network(
                            product.imageUrl!,
                            fit: BoxFit.cover,
                            cacheWidth: 400,
                            gaplessPlayback: true,
                            errorBuilder: (_, __, ___) => _buildFallbackImage(),
                            loadingBuilder: (context, child, loadingProgress) {
                              if (loadingProgress == null) return child;
                              return Center(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    value:
                                        loadingProgress.expectedTotalBytes !=
                                            null
                                        ? loadingProgress
                                                  .cumulativeBytesLoaded /
                                              loadingProgress
                                                  .expectedTotalBytes!
                                        : null,
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                          AppColors.primary,
                                        ),
                                  ),
                                ),
                              );
                            },
                          )
                        : _buildFallbackImage(),
                  ),

                  // Promotional Discount Badge (Top-Left)
                  if (product.hasOffer && product.discountPercentage != null)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(4),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(30),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Text(
                          '-${product.discountPercentage}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),

                  // Loyalty Points Badge (Top-Right, Non-overlapping)
                  if (product.loyaltyPointsPerUnit > 0)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6.0,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(
                            AppDimensions.radiusFull,
                          ),
                          border: Border.all(
                            color: AppColors.primary.withAlpha(100),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(25),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.stars_rounded,
                              size: 12,
                              color: AppColors.primaryDark,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '+${product.loyaltyPointsPerUnit} pts',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.primaryDark,
                                fontWeight: FontWeight.w700,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Unavailable Dimmed Overlay
                  if (!product.isAvailable)
                    Container(
                      color: Colors.black.withAlpha(115),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppDimensions.spacingSm,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: context.surfaceBgColor,
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusSm,
                            ),
                          ),
                          child: Text(
                            'Unavailable',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: context.textSecondaryColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Wishlist Heart Button (Bottom-Right, clear of top badges)
                  if (effectiveWishlistNotifier != null)
                    Positioned(
                      bottom: 6,
                      right: 6,
                      child: _buildWishlistButton(effectiveWishlistNotifier),
                    ),
                ],
              ),
            ),

            // Product Details Area (compact 60% vertical proportion)
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (product.category != null &&
                            product.category!.isNotEmpty) ...[
                          Text(
                            product.category!,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: context.textTertiaryColor,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                        ],
                        Text(
                          product.name,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w600,
                            color: context.textPrimaryColor,
                            fontSize: 13.5,
                            height: 1.2,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: product.hasOffer
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      CurrencyFormatter.format(
                                        product.offerPrice!,
                                        currency: currency,
                                      ),
                                      style: AppTextStyles.titleMedium.copyWith(
                                        color: context.primaryAccentTextColor,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      CurrencyFormatter.format(
                                        product.price,
                                        currency: currency,
                                      ),
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: context.textTertiaryColor,
                                        fontSize: 10,
                                        decoration: TextDecoration.lineThrough,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                )
                              : Text(
                                  CurrencyFormatter.format(
                                    product.price,
                                    currency: currency,
                                  ),
                                  style: AppTextStyles.titleMedium.copyWith(
                                    color: context.primaryAccentTextColor,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                        const SizedBox(width: 4),
                        if (effectiveCartNotifier != null &&
                            product.isAvailable)
                          _buildCartControl(effectiveCartNotifier),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCartControl(CartNotifier notifier) {
    return ListenableBuilder(
      listenable: notifier,
      builder: (context, _) {
        final quantity = notifier.quantityForProduct(product.id);
        final isPending = notifier.isProductPending(product.id);

        if (isPending) {
          return const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          );
        }

        if (quantity == 0) {
          return Material(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
            child: InkWell(
              key: Key('${keyPrefix}add_to_cart_${product.id}'),
              onTap: () => notifier.addItem(
                product.primaryVariantOrProductId,
                1,
                product.storeId,
              ),
              borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 32, minWidth: 64),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11.0,
                    vertical: 6.0,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add, color: Colors.white, size: 15),
                      const SizedBox(width: 3),
                      Text(
                        'Add',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final canIncrement = quantity < 99;

        return Container(
          decoration: BoxDecoration(
            color: context.scaffoldBgColor,
            borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
            border: Border.all(color: context.borderSubtleColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                key: Key('${keyPrefix}cart_decrement_${product.id}'),
                onTap: () => notifier.setQuantity(product.id, quantity - 1),
                borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7.0,
                    vertical: 6.0,
                  ),
                  child: Icon(
                    Icons.remove,
                    size: 14,
                    color: context.textPrimaryColor,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3.0),
                child: Text(
                  '$quantity',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w700,
                    color: context.textPrimaryColor,
                    fontSize: 12,
                  ),
                ),
              ),
              InkWell(
                key: Key('${keyPrefix}cart_increment_${product.id}'),
                onTap: canIncrement
                    ? () => notifier.setQuantity(product.id, quantity + 1)
                    : null,
                borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7.0,
                    vertical: 6.0,
                  ),
                  child: Icon(
                    Icons.add,
                    size: 14,
                    color: canIncrement
                        ? context.textPrimaryColor
                        : context.textTertiaryColor,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWishlistButton(WishlistNotifier notifier) {
    return ListenableBuilder(
      listenable: notifier,
      builder: (context, _) {
        final isWishlisted = notifier.contains(product.id);
        return Material(
          color: context.surfaceBgColor.withValues(alpha: 0.92),
          shape: const CircleBorder(),
          elevation: 1.5,
          child: InkWell(
            key: Key('${keyPrefix}wishlist_toggle_${product.id}'),
            onTap: () => notifier.toggle(product),
            customBorder: const CircleBorder(),
            child: Tooltip(
              message: isWishlisted
                  ? 'Remove from wishlist'
                  : 'Add to wishlist',
              child: Padding(
                padding: const EdgeInsets.all(5.5),
                child: Icon(
                  isWishlisted
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 17,
                  color: isWishlisted
                      ? const Color(0xFFEF4444)
                      : context.textSecondaryColor,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFallbackImage() {
    return Container(
      color: AppColors.primaryLight.withAlpha(100),
      child: const Center(
        child: Icon(
          Icons.shopping_basket_outlined,
          color: AppColors.primaryDark,
          size: 28,
        ),
      ),
    );
  }
}
