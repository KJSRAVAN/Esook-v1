import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_theme.dart';

/// Centralized reusable ESOUQ brand logo widget.
///
/// Renders [assetPath] cleanly with `BoxFit.contain` when the final production
/// PNG asset is supplied, and falls back deterministically to the crisp
/// vector brand mark while preserving layout dimensions, aspect ratio, and
/// light/dark theme contrast.
class EsouqLogo extends StatelessWidget {
  /// Expected project asset path once the final logo PNG is supplied and
  /// registered in `pubspec.yaml` under `flutter -> assets`.
  static const String assetPath = 'assets/images/esouq_logo.png';

  final double size;
  final double borderRadius;
  final bool lightOnDark;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? iconColor;
  final IconData fallbackIcon;
  final List<BoxShadow>? boxShadow;

  const EsouqLogo({
    super.key,
    this.size = 48,
    this.borderRadius = AppDimensions.radiusMd,
    this.lightOnDark = false,
    this.backgroundColor,
    this.borderColor,
    this.iconColor,
    this.fallbackIcon = Icons.shopping_bag_rounded,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedBg =
        backgroundColor ??
        (lightOnDark
            ? Colors.white.withValues(alpha: 0.18)
            : (isDark ? context.primarySoftBgColor : AppColors.primaryLight));
    final resolvedIconColor =
        iconColor ??
        (lightOnDark ? Colors.white : context.primaryAccentTextColor);
    final resolvedBorder =
        borderColor ??
        (lightOnDark ? Colors.white.withValues(alpha: 0.28) : null);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: boxShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: resolvedBg,
            borderRadius: BorderRadius.circular(borderRadius),
            border: resolvedBorder != null
                ? Border.all(color: resolvedBorder)
                : null,
          ),
          padding: EdgeInsets.all(size * 0.16),
          child: FittedBox(
            fit: BoxFit.contain,
            child: Icon(
              fallbackIcon,
              color: resolvedIconColor,
              size: size * 0.58,
            ),
          ),
        ),
      ),
    );
  }
}
