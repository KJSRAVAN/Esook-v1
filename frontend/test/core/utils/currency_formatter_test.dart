import 'package:esouq/core/constants/app_constants.dart';
import 'package:esouq/core/utils/currency_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CurrencyFormatter', () {
    test('defaults to AppConstants.defaultCurrency (SAR) without conversion', () {
      expect(AppConstants.defaultCurrency, equals('SAR'));
      expect(CurrencyFormatter.format(12.5), equals('12.50 SAR'));
      expect(CurrencyFormatter.format(0), equals('0.00 SAR'));
      expect(CurrencyFormatter.formatDiscount(15), equals('-15.00 SAR'));
      expect(CurrencyFormatter.formatDiscount(-7.25), equals('-7.25 SAR'));
    });

    test('honors explicit currency override when non-empty', () {
      expect(CurrencyFormatter.format(9.5, currency: 'USD'), equals('9.50 USD'));
      expect(CurrencyFormatter.format(9.5, currency: '  '), equals('9.50 SAR'));
    });
  });
}
