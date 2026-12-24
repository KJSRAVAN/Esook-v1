import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/result.dart';
import '../../domain/models/customer_address_model.dart';
import '../../domain/repositories/customer_address_repository.dart';

/// Concrete [CustomerAddressRepository] backed by `/users/me/addresses`.
class CustomerAddressRepositoryImpl implements CustomerAddressRepository {
  final ApiClient _apiClient;

  const CustomerAddressRepositoryImpl({required ApiClient apiClient})
    : _apiClient = apiClient;

  @override
  Future<Result<List<CustomerAddressModel>>> getAddresses() async {
    try {
      final response = await _apiClient.get<dynamic>('/users/me/addresses');
      final raw = response.data;
      final List<dynamic> list;
      if (raw is List) {
        list = raw;
      } else if (raw is Map<String, dynamic>) {
        list = (raw['addresses'] ?? raw['data']) as List<dynamic>? ?? const [];
      } else {
        list = const [];
      }

      final addresses = list
          .whereType<Map<String, dynamic>>()
          .map(CustomerAddressModel.fromJson)
          .toList();
      return Result.success(addresses);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to load saved addresses: $e'),
      );
    }
  }

  @override
  Future<Result<CustomerAddressModel>> createAddress({
    required String label,
    required String address,
    bool isDefault = false,
  }) async {
    try {
      final response = await _apiClient.post<dynamic>(
        '/users/me/addresses',
        body: {
          'label': label.trim(),
          'address': address.trim(),
          'isDefault': isDefault,
        },
      );
      return Result.success(_parseAddress(response.data));
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to save address: $e'),
      );
    }
  }

  @override
  Future<Result<CustomerAddressModel>> updateAddress({
    required String addressId,
    String? label,
    String? address,
    bool? isDefault,
  }) async {
    try {
      final body = <String, dynamic>{
        if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
        if (address != null && address.trim().isNotEmpty)
          'address': address.trim(),
        if (isDefault != null) 'isDefault': isDefault,
      };
      final response = await _apiClient.patch<dynamic>(
        '/users/me/addresses/$addressId',
        body: body,
      );
      return Result.success(_parseAddress(response.data));
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to update address: $e'),
      );
    }
  }

  @override
  Future<Result<void>> deleteAddress(String addressId) async {
    try {
      await _apiClient.delete<dynamic>('/users/me/addresses/$addressId');
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to delete address: $e'),
      );
    }
  }

  CustomerAddressModel _parseAddress(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      if (raw['address'] is Map<String, dynamic>) {
        return CustomerAddressModel.fromJson(
          raw['address'] as Map<String, dynamic>,
        );
      }
      if (raw['data'] is Map<String, dynamic>) {
        return CustomerAddressModel.fromJson(
          raw['data'] as Map<String, dynamic>,
        );
      }
      return CustomerAddressModel.fromJson(raw);
    }
    return const CustomerAddressModel(id: '', label: 'Home', address: '');
  }
}
