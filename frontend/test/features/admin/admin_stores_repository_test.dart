import 'dart:convert';

import 'package:esouq/core/network/api_client.dart';
import 'package:esouq/core/network/http_method.dart';
import 'package:esouq/core/network/http_transport.dart';
import 'package:esouq/features/admin/data/repositories/admin_stores_repository_impl.dart';
import 'package:esouq/features/customer/domain/models/store_model.dart';
import 'package:flutter_test/flutter_test.dart';

class MockHttpTransport implements HttpTransport, MultipartHttpTransport {
  int statusCode = 200;
  String responseBody = '[]';
  Uri? lastUri;
  HttpMethod? lastMethod;
  String? lastBody;
  List<int>? lastFileBytes;
  String? lastFilename;
  String? lastFileField;

  @override
  Future<HttpResponseData> send({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
  }) async {
    lastUri = uri;
    lastMethod = method;
    lastBody = body;

    return HttpResponseData(
      statusCode: statusCode,
      body: responseBody,
      headers: {},
    );
  }

  @override
  Future<HttpResponseData> sendMultipart({
    required Uri uri,
    required HttpMethod method,
    required Map<String, String> headers,
    required List<int> fileBytes,
    required String filename,
    required String fileField,
    Map<String, String>? fields,
    Duration? timeout,
  }) async {
    lastUri = uri;
    lastMethod = method;
    lastFileBytes = fileBytes;
    lastFilename = filename;
    lastFileField = fileField;

    return HttpResponseData(
      statusCode: statusCode,
      body: responseBody,
      headers: {},
    );
  }
}

void main() {
  group('AdminStoresRepositoryImpl', () {
    late MockHttpTransport mockTransport;
    late DefaultApiClient apiClient;
    late AdminStoresRepositoryImpl storesRepository;

    setUp(() {
      mockTransport = MockHttpTransport();
      apiClient = DefaultApiClient(
        baseUrl: 'https://api.esouq.com',
        transport: mockTransport,
      );
      storesRepository = AdminStoresRepositoryImpl(apiClient: apiClient);
    });

    test(
      'getStores parses store list from GET /stores with area, phone_number, is_active',
      () async {
        mockTransport.statusCode = 200;
        mockTransport.responseBody = jsonEncode({
          'stores': [
            {
              'id': 'store-1',
              'name': 'Fresh Mart Riyadh',
              'area': 'Riyadh-North',
              'address': 'King Fahd Road',
              'phone_number': '+966112345678',
              'is_active': true,
            },
          ],
        });

        final result = await storesRepository.getStores();

        expect(result.isSuccess, isTrue);
        final stores = result.dataOrNull!;
        expect(stores.length, 1);
        expect(stores.first.id, 'store-1');
        expect(stores.first.name, 'Fresh Mart Riyadh');
        expect(stores.first.area, 'Riyadh-North');
        expect(stores.first.phone, '+966112345678');
        expect(stores.first.isActive, isTrue);
        expect(mockTransport.lastUri?.path, '/stores');
      },
    );

    test('getAreas calls GET /stores/areas and parses area list', () async {
      mockTransport.statusCode = 200;
      mockTransport.responseBody = jsonEncode([
        {'id': 'area-1', 'name': 'Riyadh-North'},
        {'id': 'area-2', 'name': 'Jeddah-Corniche'},
      ]);

      final result = await storesRepository.getAreas();

      expect(result.isSuccess, isTrue);
      final areas = result.dataOrNull!;
      expect(areas.length, 2);
      expect(areas[0].id, 'area-1');
      expect(areas[0].name, 'Riyadh-North');
      expect(mockTransport.lastUri?.path, '/stores/areas');
    });

    test('createArea calls POST /stores/areas with city name', () async {
      mockTransport.statusCode = 201;
      mockTransport.responseBody = jsonEncode({
        'id': 'area-dammam-1',
        'name': 'Dammam',
      });

      final result = await storesRepository.createArea(name: '  Dammam  ');

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.id, 'area-dammam-1');
      expect(result.dataOrNull?.name, 'Dammam');
      expect(mockTransport.lastUri?.path, '/stores/areas');
      expect(mockTransport.lastMethod, HttpMethod.post);
      expect(jsonDecode(mockTransport.lastBody!), {'name': 'Dammam'});
    });

    test('createStore sends POST /stores with areaId and phone', () async {
      mockTransport.statusCode = 201;
      mockTransport.responseBody = jsonEncode({
        'store': {
          'id': 'store-2',
          'name': 'Green Basket Jeddah',
          'areaId': 'area-2',
          'address': 'Tahlia Street',
          'phone': '+966122345678',
          'isActive': true,
        },
      });

      final result = await storesRepository.createStore(
        name: 'Green Basket Jeddah',
        area: 'area-2',
        address: 'Tahlia Street',
        phone: '+966122345678',
        isActive: true,
      );

      expect(result.isSuccess, isTrue);
      final store = result.dataOrNull!;
      expect(store.id, 'store-2');
      expect(store.name, 'Green Basket Jeddah');
      expect(mockTransport.lastUri?.path, '/stores');
      expect(mockTransport.lastMethod, HttpMethod.post);

      final sentBody =
          jsonDecode(mockTransport.lastBody!) as Map<String, dynamic>;
      expect(sentBody['name'], 'Green Basket Jeddah');
      expect(sentBody['areaId'], 'area-2');
      expect(sentBody['address'], 'Tahlia Street');
      expect(sentBody['phone'], '+966122345678');
      expect(sentBody.containsKey('phone_number'), isFalse);
    });

    test(
      'createStore passes exact live areaId without rewriting to hardcoded CUIDs',
      () async {
        mockTransport.statusCode = 201;
        mockTransport.responseBody = jsonEncode({
          'store': {
            'id': 'store-riyadh',
            'name': 'Riyadh Store',
            'areaId': 'cmxfg8iyu0000d9zw107d9poz',
          },
        });

        await storesRepository.createStore(
          name: 'Riyadh Store',
          areaId: 'cmxfg8iyu0000d9zw107d9poz',
        );
        var sentBody =
            jsonDecode(mockTransport.lastBody!) as Map<String, dynamic>;
        expect(sentBody['areaId'], 'cmxfg8iyu0000d9zw107d9poz');

        await storesRepository.createStore(
          name: 'Jeddah Store',
          areaId: 'cmxfg8k7k0001d9zwi72qp24f',
        );
        sentBody = jsonDecode(mockTransport.lastBody!) as Map<String, dynamic>;
        expect(sentBody['areaId'], 'cmxfg8k7k0001d9zwi72qp24f');
      },
    );

    test(
      'updateStore sends PATCH /stores/:storeId with areaId, phone, isActive',
      () async {
        mockTransport.statusCode = 200;
        mockTransport.responseBody = jsonEncode({
          'store': {
            'id': 'store-2',
            'name': 'Green Basket Jeddah Updated',
            'areaId': 'area-2',
            'phone': '+966129999999',
            'isActive': false,
          },
        });

        final result = await storesRepository.updateStore(
          storeId: 'store-2',
          name: 'Green Basket Jeddah Updated',
          area: 'area-2',
          phone: '+966129999999',
          isActive: false,
        );

        expect(result.isSuccess, isTrue);
        final store = result.dataOrNull!;
        expect(store.name, 'Green Basket Jeddah Updated');
        expect(store.isActive, isFalse);
        expect(mockTransport.lastUri?.path, '/stores/store-2');
        expect(mockTransport.lastMethod, HttpMethod.patch);

        final sentBody =
            jsonDecode(mockTransport.lastBody!) as Map<String, dynamic>;
        expect(sentBody['name'], 'Green Basket Jeddah Updated');
        expect(sentBody['areaId'], 'area-2');
        expect(sentBody['phone'], '+966129999999');
        expect(sentBody['isActive'], isFalse);
        expect(sentBody.containsKey('phone_number'), isFalse);
        expect(sentBody.containsKey('is_active'), isFalse);
      },
    );

    test(
      'updateStore preserves live areaId passed from fetched areas',
      () async {
        mockTransport.statusCode = 200;
        mockTransport.responseBody = jsonEncode({
          'store': {
            'id': 'store-3',
            'name': 'Store 3',
            'areaId': 'cmxfg8iyu0000d9zw107d9poz',
          },
        });

        await storesRepository.updateStore(
          storeId: 'store-3',
          areaId: 'cmxfg8iyu0000d9zw107d9poz',
        );
        var sentBody =
            jsonDecode(mockTransport.lastBody!) as Map<String, dynamic>;
        expect(sentBody['areaId'], 'cmxfg8iyu0000d9zw107d9poz');

        await storesRepository.updateStore(
          storeId: 'store-3',
          areaId: 'cmxfg8k7k0001d9zwi72qp24f',
        );
        sentBody = jsonDecode(mockTransport.lastBody!) as Map<String, dynamic>;
        expect(sentBody['areaId'], 'cmxfg8k7k0001d9zwi72qp24f');
      },
    );

    test(
      'uploadStoreIcon sends multipart/form-data to POST /stores/:storeId/upload-icon and extracts iconUrl',
      () async {
        mockTransport.statusCode = 201;
        mockTransport.responseBody = jsonEncode({
          'iconUrl': 'https://cdn.esouqstore.com/stores/store-1/logo.png',
        });

        final bytes = [137, 80, 78, 71, 1, 2, 3, 4];
        final result = await storesRepository.uploadStoreIcon(
          storeId: 'store-1',
          fileBytes: bytes,
          fileName: 'logo.png',
        );

        expect(result.isSuccess, isTrue);
        expect(
          result.dataOrNull,
          'https://cdn.esouqstore.com/stores/store-1/logo.png',
        );
        expect(mockTransport.lastUri?.path, '/stores/store-1/upload-icon');
        expect(mockTransport.lastMethod, HttpMethod.post);
        expect(mockTransport.lastFileField, 'file');
        expect(mockTransport.lastFilename, 'logo.png');
        expect(mockTransport.lastFileBytes, equals(bytes));
      },
    );

    test('uploadStoreIcon rejects unsupported extensions and >5MB files locally', () async {
      final badExt = await storesRepository.uploadStoreIcon(
        storeId: 'store-1',
        fileBytes: [1, 2, 3],
        fileName: 'logo.gif',
      );
      expect(badExt.isFailure, isTrue);
      expect(mockTransport.lastUri, isNull);

      final tooBig = await storesRepository.uploadStoreIcon(
        storeId: 'store-1',
        fileBytes: List<int>.filled(5 * 1024 * 1024 + 1, 1),
        fileName: 'logo.jpg',
      );
      expect(tooBig.isFailure, isTrue);
      expect(mockTransport.lastUri, isNull);
    });

    test('StoreModel & AdminStoreModel parse iconUrl, latitude, longitude, and distanceKm', () {
      final customerStore = StoreModel.fromJson({
        'id': 'store-geo',
        'name': 'Geo Store',
        'area': 'Riyadh',
        'isActive': true,
        'iconUrl': 'https://cdn.esouqstore.com/icon.webp',
        'latitude': 24.7136,
        'longitude': 46.6753,
        'distanceKm': 3.25,
      });

      expect(customerStore.iconUrl, 'https://cdn.esouqstore.com/icon.webp');
      expect(customerStore.latitude, closeTo(24.7136, 0.0001));
      expect(customerStore.longitude, closeTo(46.6753, 0.0001));
      expect(customerStore.distanceKm, closeTo(3.25, 0.0001));
    });
  });
}
