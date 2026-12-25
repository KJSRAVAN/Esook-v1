import 'package:esouq/core/error/failures.dart';
import 'package:esouq/core/utils/result.dart';
import 'package:esouq/features/admin/domain/models/admin_area_model.dart';
import 'package:esouq/features/admin/domain/models/admin_store_model.dart';
import 'package:esouq/features/admin/domain/repositories/admin_stores_repository.dart';
import 'package:esouq/features/admin/presentation/widgets/create_store_dialog.dart';
import 'package:esouq/features/admin/presentation/widgets/edit_store_dialog.dart';
import 'package:esouq/features/admin/presentation/widgets/store_area_dropdown_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String _liveRiyadhId = 'cmxfg8iyu0000d9zw107d9poz';
const String _liveJeddahId = 'cmxfg8k7k0001d9zwi72qp24f';

class FakeAdminStoresRepository implements AdminStoresRepository {
  String? lastCreatedName;
  String? lastCreatedAreaId;
  String? lastCreatedAddress;
  String? lastCreatedPhone;

  String? lastUpdatedStoreId;
  String? lastUpdatedName;
  String? lastUpdatedAreaId;
  String? lastUpdatedAddress;
  String? lastUpdatedPhone;
  bool? lastUpdatedIsActive;
  String? lastCreatedAreaName;

  Result<List<AdminAreaModel>> areasResult = Result.success(
    const [
      AdminAreaModel(id: _liveRiyadhId, name: 'Riyadh'),
      AdminAreaModel(id: _liveJeddahId, name: 'Jeddah'),
    ],
  );

  @override
  Future<Result<List<AdminAreaModel>>> getAreas() async => areasResult;

  @override
  Future<Result<AdminAreaModel>> createArea({required String name}) async {
    lastCreatedAreaName = name;
    final clean = name.trim();
    return Result.success(
      AdminAreaModel(id: 'area-created-${clean.toLowerCase()}', name: clean),
    );
  }

  Result<AdminStoreModel> createResult = Result.success(
    const AdminStoreModel(id: 'new-store-1', name: 'New Store'),
  );

  Result<AdminStoreModel> updateResult = Result.success(
    const AdminStoreModel(id: 'updated-store-1', name: 'Updated Store'),
  );

  @override
  Future<Result<AdminStoreModel>> createStore({
    required String name,
    String? area,
    String? areaId,
    String? address,
    String? phone,
    bool? isActive,
  }) async {
    lastCreatedName = name;
    lastCreatedAreaId = areaId;
    lastCreatedAddress = address;
    lastCreatedPhone = phone;
    return createResult;
  }

  @override
  Future<Result<AdminStoreModel>> updateStore({
    required String storeId,
    String? name,
    String? area,
    String? areaId,
    String? address,
    String? phone,
    bool? isActive,
  }) async {
    lastUpdatedStoreId = storeId;
    lastUpdatedName = name;
    lastUpdatedAreaId = areaId;
    lastUpdatedAddress = address;
    lastUpdatedPhone = phone;
    lastUpdatedIsActive = isActive;
    return updateResult;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeAdminStoresRepository repository;

  setUp(() {
    repository = FakeAdminStoresRepository();
  });

  void setupViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1024, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Widget buildTestableWidget(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: child,
        ),
      ),
    );
  }

  group('CreateStoreDialog', () {
    testWidgets('shows Riyadh and Jeddah options in dropdown', (tester) async {
      setupViewport(tester);
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );

      await tester.pumpAndSettle();

      final dropdownFinder = find.byKey(const Key('store_area_dropdown'));
      expect(dropdownFinder, findsOneWidget);

      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle();

      expect(find.text('Riyadh').hitTestable(), findsOneWidget);
      expect(find.text('Jeddah').hitTestable(), findsOneWidget);
    });

    testWidgets('shows error and retries when loading areas fails', (tester) async {
      setupViewport(tester);
      repository.areasResult = Result.failure(
        const ServerFailure(message: 'Unable to load areas'),
      );
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unable to load areas'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      repository.areasResult = Result.success(
        const [AdminAreaModel(id: _liveRiyadhId, name: 'Riyadh')],
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('store_area_dropdown')), findsOneWidget);
    });

    testWidgets('requires delivery area selection', (tester) async {
      setupViewport(tester);
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_name_field')),
        'My Test Store',
      );

      await tester.tap(find.byKey(const Key('submit_store_button')));
      await tester.pumpAndSettle();

      expect(find.text('Please select a delivery area'), findsOneWidget);
      expect(repository.lastCreatedName, isNull);
    });

    testWidgets('selecting Riyadh sends exact Riyadh areaId CUID', (tester) async {
      setupViewport(tester);
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_name_field')),
        'Fresh Mart Riyadh',
      );

      await tester.tap(find.byKey(const Key('store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Riyadh').hitTestable());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('submit_store_button')));
      await tester.pumpAndSettle();

      expect(repository.lastCreatedName, 'Fresh Mart Riyadh');
      expect(repository.lastCreatedAreaId, _liveRiyadhId);
      expect(repository.lastCreatedAreaId, isNot('Riyadh'));
    });

    testWidgets('selecting Jeddah sends exact Jeddah areaId CUID', (tester) async {
      setupViewport(tester);
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_name_field')),
        'Fresh Mart Jeddah',
      );

      await tester.tap(find.byKey(const Key('store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jeddah').hitTestable());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('submit_store_button')));
      await tester.pumpAndSettle();

      expect(repository.lastCreatedName, 'Fresh Mart Jeddah');
      expect(repository.lastCreatedAreaId, _liveJeddahId);
      expect(repository.lastCreatedAreaId, isNot('Jeddah'));
    });

    testWidgets('accepts valid Saudi landline with spaces and normalizes it', (tester) async {
      setupViewport(tester);
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_name_field')),
        'Riyadh Landline Store',
      );

      await tester.tap(find.byKey(const Key('store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Riyadh').hitTestable());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_phone_field')),
        '011 234 5678',
      );

      await tester.tap(find.byKey(const Key('submit_store_button')));
      await tester.pumpAndSettle();

      expect(repository.lastCreatedPhone, '+966112345678');
    });

    testWidgets('accepts valid Saudi mobile number and normalizes it', (tester) async {
      setupViewport(tester);
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_name_field')),
        'Mobile Store',
      );

      await tester.tap(find.byKey(const Key('store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jeddah').hitTestable());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_phone_field')),
        '051 234 5678',
      );

      await tester.tap(find.byKey(const Key('submit_store_button')));
      await tester.pumpAndSettle();

      expect(repository.lastCreatedPhone, '+966512345678');
    });

    testWidgets('rejects phone exceeding 20 characters with validation error', (tester) async {
      setupViewport(tester);
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_name_field')),
        'Long Phone Store',
      );

      await tester.tap(find.byKey(const Key('store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Riyadh').hitTestable());
      await tester.pumpAndSettle();

      // 21 characters normalized
      await tester.enterText(
        find.byKey(const Key('store_phone_field')),
        '+96611234567890123456',
      );

      await tester.tap(find.byKey(const Key('submit_store_button')));
      await tester.pumpAndSettle();

      expect(find.text('Phone number cannot exceed 20 characters'), findsOneWidget);
      expect(repository.lastCreatedPhone, isNull);
    });

    testWidgets('rejects invalid phone containing letters', (tester) async {
      setupViewport(tester);
      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_name_field')),
        'Bad Phone Store',
      );

      await tester.tap(find.byKey(const Key('store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Riyadh').hitTestable());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('store_phone_field')),
        '011234bad',
      );

      await tester.tap(find.byKey(const Key('submit_store_button')));
      await tester.pumpAndSettle();

      expect(find.text('Please enter a valid contact phone number'), findsOneWidget);
      expect(repository.lastCreatedPhone, isNull);
    });

    testWidgets('keeps Cancel and Create Store inside dialog bounds on mobile width (360px)', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final dialogRect = tester.getRect(find.byType(Dialog));
      final cancelRect = tester.getRect(find.text('Cancel'));
      final submitRect = tester.getRect(find.byKey(const Key('submit_store_button')));

      expect(cancelRect.left, greaterThanOrEqualTo(dialogRect.left));
      expect(cancelRect.right, lessThanOrEqualTo(dialogRect.right));
      expect(submitRect.left, greaterThanOrEqualTo(dialogRect.left));
      expect(submitRect.right, lessThanOrEqualTo(dialogRect.right));
      expect(cancelRect.top, greaterThanOrEqualTo(submitRect.bottom));
    });

    testWidgets('stacks actions and stays scrollable on extra narrow short mobile (280x420)', (tester) async {
      tester.view.physicalSize = const Size(280, 420);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final submitFinder = find.byKey(const Key('submit_store_button'));
      await tester.ensureVisible(submitFinder);
      await tester.pumpAndSettle();

      final dialogRect = tester.getRect(find.byType(Dialog));
      final submitRect = tester.getRect(submitFinder);
      final cancelRect = tester.getRect(find.text('Cancel'));

      expect(submitRect.left, greaterThanOrEqualTo(dialogRect.left));
      expect(submitRect.right, lessThanOrEqualTo(dialogRect.right));
      expect(cancelRect.left, greaterThanOrEqualTo(dialogRect.left));
      expect(cancelRect.right, lessThanOrEqualTo(dialogRect.right));
      expect(cancelRect.top, greaterThanOrEqualTo(submitRect.bottom));
    });

    testWidgets('preserves 240px Create Store button on desktop layout (1280x800)', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        buildTestableWidget(
          CreateStoreDialog(storesRepository: repository),
        ),
      );
      await tester.pumpAndSettle();

      final dialogRect = tester.getRect(find.byType(Dialog));
      final cancelRect = tester.getRect(find.text('Cancel'));
      final submitRect = tester.getRect(find.byKey(const Key('submit_store_button')));

      expect(submitRect.width, 240);
      expect(submitRect.right, lessThanOrEqualTo(dialogRect.right));
      expect(submitRect.left, greaterThan(cancelRect.right));
    });

    testWidgets(
      'lists all predefined Saudi cities and creates new city area via POST /stores/areas on submit',
      (tester) async {
        setupViewport(tester);
        await tester.pumpWidget(
          buildTestableWidget(
            CreateStoreDialog(storesRepository: repository),
          ),
        );
        await tester.pumpAndSettle();

        expect(kPredefinedSaudiCities.length, 17);

        await tester.enterText(
          find.byKey(const Key('store_name_field')),
          'Al Khobar Express',
        );

        await tester.tap(find.byKey(const Key('store_area_dropdown')));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Al Khobar'),
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('Al Khobar').hitTestable());
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('submit_store_button')));
        await tester.pumpAndSettle();

        expect(repository.lastCreatedAreaName, 'Al Khobar');
        expect(repository.lastCreatedAreaId, 'area-created-al khobar');
        expect(repository.lastCreatedName, 'Al Khobar Express');
      },
    );

    testWidgets(
      'supports manual city/area entry, validates empty input, and sends created areaId',
      (tester) async {
        setupViewport(tester);
        await tester.pumpWidget(
          buildTestableWidget(
            CreateStoreDialog(storesRepository: repository),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('store_name_field')),
          'Qassim Mart',
        );

        await tester.tap(find.byKey(const Key('store_area_dropdown')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Other (Enter manually)'),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Other (Enter manually)').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Other (Enter manually)').last);
        await tester.pumpAndSettle();

        // Empty manual field fails validation
        await tester.tap(find.byKey(const Key('submit_store_button')));
        await tester.pumpAndSettle();
        expect(find.text('Please enter a city or area name'), findsOneWidget);
        expect(repository.lastCreatedName, isNull);

        // Valid manual city name creates area and submits store
        await tester.enterText(
          find.byKey(const Key('store_manual_area_field')),
          'Buraydah',
        );
        await tester.tap(find.byKey(const Key('submit_store_button')));
        await tester.pumpAndSettle();

        expect(repository.lastCreatedAreaName, 'Buraydah');
        expect(repository.lastCreatedAreaId, 'area-created-buraydah');
        expect(repository.lastCreatedName, 'Qassim Mart');
      },
    );
  });

  group('EditStoreDialog', () {
    testWidgets('preselects Riyadh for store with area Riyadh', (tester) async {
      setupViewport(tester);
      const existingRiyadhStore = AdminStoreModel(
        id: 'store-1',
        name: 'Riyadh Branch',
        area: 'Riyadh',
        areaId: _liveRiyadhId,
        phone: '+966112345678',
        isActive: true,
      );

      await tester.pumpWidget(
        buildTestableWidget(
          EditStoreDialog(
            store: existingRiyadhStore,
            storesRepository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Riyadh'), findsOneWidget);
    });

    testWidgets('preselects Jeddah for store with area Jeddah', (tester) async {
      setupViewport(tester);
      const existingJeddahStore = AdminStoreModel(
        id: 'store-2',
        name: 'Jeddah Branch',
        area: 'Jeddah',
        areaId: _liveJeddahId,
        phone: '+966126543210',
        isActive: true,
      );

      await tester.pumpWidget(
        buildTestableWidget(
          EditStoreDialog(
            store: existingJeddahStore,
            storesRepository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Jeddah'), findsOneWidget);
    });

    testWidgets('changing Riyadh -> Jeddah sends Jeddah CUID', (tester) async {
      setupViewport(tester);
      const existingStore = AdminStoreModel(
        id: 'store-1',
        name: 'Branch 1',
        area: 'Riyadh',
        areaId: _liveRiyadhId,
        isActive: true,
      );

      await tester.pumpWidget(
        buildTestableWidget(
          EditStoreDialog(
            store: existingStore,
            storesRepository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('edit_store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jeddah').hitTestable());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('submit_edit_store_button')));
      await tester.pumpAndSettle();

      expect(repository.lastUpdatedStoreId, 'store-1');
      expect(repository.lastUpdatedAreaId, _liveJeddahId);
      expect(repository.lastUpdatedAreaId, isNot('Jeddah'));
    });

    testWidgets('supports manual area entry in EditStoreDialog', (tester) async {
      setupViewport(tester);
      const existingStore = AdminStoreModel(
        id: 'store-1',
        name: 'Branch 1',
        area: 'Riyadh',
        areaId: _liveRiyadhId,
        isActive: true,
      );

      await tester.pumpWidget(
        buildTestableWidget(
          EditStoreDialog(
            store: existingStore,
            storesRepository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('edit_store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Other (Enter manually)'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('Other (Enter manually)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other (Enter manually)').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('edit_store_manual_area_field')),
        'Al-Kharj',
      );
      await tester.tap(find.byKey(const Key('submit_edit_store_button')));
      await tester.pumpAndSettle();

      expect(repository.lastCreatedAreaName, 'Al-Kharj');
      expect(repository.lastUpdatedAreaId, 'area-created-al-kharj');
    });

    testWidgets('changing Jeddah -> Riyadh sends Riyadh CUID', (tester) async {
      setupViewport(tester);
      const existingStore = AdminStoreModel(
        id: 'store-2',
        name: 'Branch 2',
        area: 'Jeddah',
        areaId: _liveJeddahId,
        isActive: true,
      );

      await tester.pumpWidget(
        buildTestableWidget(
          EditStoreDialog(
            store: existingStore,
            storesRepository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('edit_store_area_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Riyadh').hitTestable());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('submit_edit_store_button')));
      await tester.pumpAndSettle();

      expect(repository.lastUpdatedStoreId, 'store-2');
      expect(repository.lastUpdatedAreaId, _liveRiyadhId);
      expect(repository.lastUpdatedAreaId, isNot('Riyadh'));
    });

    testWidgets('normalizes updated phone in EditStoreDialog', (tester) async {
      setupViewport(tester);
      const existingStore = AdminStoreModel(
        id: 'store-1',
        name: 'Branch 1',
        area: 'Riyadh',
        areaId: _liveRiyadhId,
        phone: '+966112345678',
        isActive: true,
      );

      await tester.pumpWidget(
        buildTestableWidget(
          EditStoreDialog(
            store: existingStore,
            storesRepository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('edit_store_phone_field')),
        '012 987 6543',
      );

      await tester.tap(find.byKey(const Key('submit_edit_store_button')));
      await tester.pumpAndSettle();

      expect(repository.lastUpdatedPhone, '+966129876543');
    });

    testWidgets('rejects phone exceeding 20 characters in EditStoreDialog', (tester) async {
      setupViewport(tester);
      const existingStore = AdminStoreModel(
        id: 'store-1',
        name: 'Branch 1',
        area: 'Riyadh',
        areaId: _liveRiyadhId,
        phone: '+966112345678',
        isActive: true,
      );

      await tester.pumpWidget(
        buildTestableWidget(
          EditStoreDialog(
            store: existingStore,
            storesRepository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('edit_store_phone_field')),
        '+96611234567890123456',
      );

      await tester.tap(find.byKey(const Key('submit_edit_store_button')));
      await tester.pumpAndSettle();

      expect(find.text('Phone number cannot exceed 20 characters'), findsOneWidget);
      expect(repository.lastUpdatedPhone, isNull);
    });

    testWidgets(
      'keeps Cancel and Save Changes within dialog bounds on 360x800 mobile viewport',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const existingStore = AdminStoreModel(
          id: 'store-mobile-1',
          name: 'Mobile Branch',
          area: 'Riyadh',
          areaId: _liveRiyadhId,
          phone: '+966112345678',
          isActive: true,
        );

        await tester.pumpWidget(
          buildTestableWidget(
            EditStoreDialog(
              store: existingStore,
              storesRepository: repository,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final dialogRect = tester.getRect(find.byType(Dialog));
        final cancelRect = tester.getRect(find.text('Cancel'));
        final saveButtonFinder = find.byKey(
          const Key('submit_edit_store_button'),
        );
        final saveRect = tester.getRect(saveButtonFinder);

        expect(cancelRect.left, greaterThanOrEqualTo(dialogRect.left));
        expect(cancelRect.right, lessThanOrEqualTo(dialogRect.right));
        expect(saveRect.left, greaterThanOrEqualTo(dialogRect.left));
        expect(saveRect.right, lessThanOrEqualTo(dialogRect.right));

        await tester.tap(saveButtonFinder);
        await tester.pumpAndSettle();
        expect(repository.lastUpdatedStoreId, 'store-mobile-1');
      },
    );

    testWidgets(
      'stacks Cancel and Save Changes cleanly without overflow on 320x640 viewport',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const existingStore = AdminStoreModel(
          id: 'store-mobile-2',
          name: 'Compact Branch',
          area: 'Jeddah',
          areaId: _liveJeddahId,
          phone: '+966122345678',
          isActive: true,
        );

        await tester.pumpWidget(
          buildTestableWidget(
            EditStoreDialog(
              store: existingStore,
              storesRepository: repository,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final dialogRect = tester.getRect(find.byType(Dialog));
        final cancelRect = tester.getRect(find.text('Cancel'));
        final saveButtonFinder = find.byKey(
          const Key('submit_edit_store_button'),
        );
        final saveRect = tester.getRect(saveButtonFinder);

        expect(cancelRect.left, greaterThanOrEqualTo(dialogRect.left));
        expect(cancelRect.right, lessThanOrEqualTo(dialogRect.right));
        expect(saveRect.left, greaterThanOrEqualTo(dialogRect.left));
        expect(saveRect.right, lessThanOrEqualTo(dialogRect.right));

        await tester.tap(saveButtonFinder);
        await tester.pumpAndSettle();
        expect(repository.lastUpdatedStoreId, 'store-mobile-2');
      },
    );
  });
}
