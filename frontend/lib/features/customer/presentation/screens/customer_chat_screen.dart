import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';

/// Polished, lightweight "Chat is Coming Soon" screen for the Chat tab.
class CustomerChatScreen extends StatelessWidget {
  final VoidCallback? onBackToMarket;

  const CustomerChatScreen({super.key, this.onBackToMarket});

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: context.scaffoldBgColor,
      appBar: AppBar(
        title: const Text(
          'Chat',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        centerTitle: false,
        backgroundColor: context.surfaceBgColor,
        elevation: 0,
        leading: onBackToMarket != null
            ? IconButton(
                key: const Key('chat_back_button'),
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: context.textPrimaryColor,
                ),
                tooltip: 'Back to Market',
                onPressed: onBackToMarket,
              )
            : (canPop
                  ? IconButton(
                      key: const Key('chat_back_button'),
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: context.textPrimaryColor,
                      ),
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).pop(),
                    )
                  : null),
      ),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                context.primarySoftBgColor.withValues(
                  alpha: context.isDarkMode ? 0.35 : 0.45,
                ),
                context.scaffoldBgColor,
              ],
            ),
          ),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppDimensions.spacingLg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  key: const Key('chat_coming_soon_card'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.spacingXl,
                    vertical: AppDimensions.spacingXl + 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.surfaceBgColor,
                    borderRadius: BorderRadius.circular(AppDimensions.radiusXl),
                    border: Border.all(
                      color: context.isDarkMode
                          ? context.borderSubtleColor
                          : AppColors.primary.withValues(alpha: 0.14),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0A0F172A),
                        blurRadius: 24,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Soft layered chat visual with support accent badge
                      SizedBox(
                        width: 96,
                        height: 92,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: context.isDarkMode
                                      ? const [
                                          Color(0xFF064E3B),
                                          Color(0xFF065F46),
                                        ]
                                      : const [
                                          AppColors.primaryLight,
                                          Color(0xFFD1FAE5),
                                        ],
                                ),
                                border: Border.all(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.18,
                                  ),
                                ),
                              ),
                              child: Icon(
                                Icons.chat_bubble_outline_rounded,
                                key: const Key('chat_coming_soon_icon'),
                                size: 38,
                                color: context.primaryAccentTextColor,
                              ),
                            ),
                            Positioned(
                              top: 4,
                              right: 4,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: context.surfaceBgColor,
                                    width: 2.5,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.support_agent_rounded,
                                  size: 15,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacingMd),
                      // Subtle green accent bar
                      Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(
                            AppDimensions.radiusFull,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spacingMd),
                      Text(
                        'Chat is Coming Soon',
                        style: AppTextStyles.headlineSmall.copyWith(
                          color: context.textPrimaryColor,
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppDimensions.spacingSm),
                      Text(
                        'Customer support and live chat will be available here soon to help with your orders.',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: context.textSecondaryColor,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
