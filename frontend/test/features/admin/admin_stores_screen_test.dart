import 'package:esouq/core/theme/app_theme.dart';
import 'package:esouq/core/utils/result.dart';
import 'package:esouq/features/admin/domain/models/admin_area_model.dart';
import 'package:esouq/features/admin/domain/models/admin_store_model.dart';
import 'package:esouq/features/admin/domain/repositories/admin_stores_repository.dart';
import 'package:esouq/features/admin/presentation/screens/admin_stores_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdminStoresRepo implements AdminStoresRepository {
  @override
  Future<Result<List<AdminStoreModel>>> getStores() async => Result.success([
    const AdminStoreModel(
      id: 's-1',
      name: 'Fresh Mart Riyadh',
      area: 'Riyadh',
      areaId: 'area-1',
      address: 'King Fahd Rd',
      phone: '+966112345678',
      isActive: true,
    ),
  ]);

  @override
  Future<Result<List<AdminAreaModel>>> getAreas() async => Result.success([
    const AdminAreaModel(id: 'area-1', name: 'Riyadh'),
  ]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'AdminStoresScreen groups Store Configuration (Icon, Banners, Loyalty) cleanly without overflow on mobile',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AdminStoresScreen(storesRepository: _FakeAdminStoresRepo()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Store Configuration'), findsOneWidget);
      expect(find.byKey(const Key('upload_store_icon_btn_s-1')), findsOneWidget);
      expect(find.byKey(const Key('manage_banners_btn_s-1')), findsOneWidget);
      expect(find.byKey(const Key('manage_loyalty_btn_s-1')), findsOneWidget);
      expect(find.byKey(const Key('manage_staff_btn_s-1')), findsOneWidget);
      expect(find.byKey(const Key('manage_catalog_btn_s-1')), findsOneWidget);
    },
  );
}
