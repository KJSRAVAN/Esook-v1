import '../../../../core/utils/result.dart';
import '../models/customer_address_model.dart';

/// Contract for authenticated customer saved delivery addresses (`/users/me/addresses`).
abstract interface class CustomerAddressRepository {
  /// Fetches saved addresses sorted with default first.
  Future<Result<List<CustomerAddressModel>>> getAddresses();

  /// Creates a new saved address.
  Future<Result<CustomerAddressModel>> createAddress({
    required String label,
    required String address,
    bool isDefault = false,
  });

  /// Updates an existing saved address.
  Future<Result<CustomerAddressModel>> updateAddress({
    required String addressId,
    String? label,
    String? address,
    bool? isDefault,
  });

  /// Deletes a saved address by [addressId].
  Future<Result<void>> deleteAddress(String addressId);
}
