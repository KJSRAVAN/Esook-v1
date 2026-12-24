import 'package:esouq/core/theme/app_theme.dart';
import 'package:esouq/core/widgets/esouq_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EsouqLogo', () {
    test('defines canonical asset path and asset exists in bundle', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(EsouqLogo.assetPath, equals('assets/images/esouq_logo.png'));

      final assetData = await rootBundle.load(EsouqLogo.assetPath);
      expect(assetData.lengthInBytes, greaterThan(0));
    });

    testWidgets(
      'renders the actual supplied logo asset cleanly in light and dark themes without fallback',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(
              body: Center(
                child: EsouqLogo(key: Key('light_logo'), size: 56),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('light_logo')), findsOneWidget);
        final lightImage = tester.widget<Image>(find.byType(Image));
        expect(lightImage.image, isA<AssetImage>());
        expect(
          (lightImage.image as AssetImage).assetName,
          equals(EsouqLogo.assetPath),
        );
        expect(find.byIcon(Icons.shopping_bag_rounded), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: Center(
                child: EsouqLogo(
                  key: Key('dark_logo'),
                  size: 40,
                  fallbackIcon: Icons.storefront_rounded,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dark_logo')), findsOneWidget);
        final darkImage = tester.widget<Image>(find.byType(Image));
        expect(darkImage.image, isA<AssetImage>());
        expect(find.byIcon(Icons.storefront_rounded), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
