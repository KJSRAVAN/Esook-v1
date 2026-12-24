import '../constants/app_constants.dart';

/// Shared currency formatting helpers backed by [AppConstants.defaultCurrency] (`SAR`).
///
/// Formats display strings consistently across Customer, Store, Admin, and
/// Rider portals without performing any numeric conversion.
abstract final class CurrencyFormatter {
  static String resolveCode([String? currency]) {
    final trimmed = currency?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }
    return AppConstants.defaultCurrency;
  }

  /// Formats [amount] with two decimal places and the currency code (e.g. `12.50 SAR`).
  static String format(
    num amount, {
    String? currency,
    int decimals = 2,
  }) {
    final code = resolveCode(currency);
    return '${amount.toStringAsFixed(decimals)} $code';
  }

  /// Formats a positive [amount] as a discount line item (e.g. `-5.00 SAR`).
  static String formatDiscount(
    num amount, {
    String? currency,
    int decimals = 2,
  }) {
    final absValue = amount < 0 ? -amount : amount;
    final code = resolveCode(currency);
    return '-${absValue.toStringAsFixed(decimals)} $code';
  }
}
