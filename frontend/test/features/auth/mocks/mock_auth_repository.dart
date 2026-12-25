import 'package:esouq/core/error/failures.dart';
import 'package:esouq/features/auth/domain/models/auth_response_model.dart';
import 'package:esouq/features/auth/domain/models/user_model.dart';
import 'package:esouq/features/auth/domain/models/user_role.dart';
import 'package:esouq/features/auth/domain/repositories/auth_repository.dart';

/// Test mock/fake repository providing controllable responses for UI testing.
class MockAuthRepository implements AuthRepository {
  Result<String>? sendOtpResult;
  Result<AuthResponseModel>? verifyOtpResult;
  Result<String>? signupCustomerResult;
  Result<AuthResponseModel>? customerLoginResult;
  Result<AuthResponseModel>? loginResult;
  Result<String>? requestMagicLinkResult;
  Result<AuthResponseModel>? verifyMagicLinkResult;
  Result<UserModel>? getCurrentUserResult;
  Result<UserModel?>? checkSessionResult;

  int sendOtpCallCount = 0;
  int verifyOtpCallCount = 0;
  int signupCallCount = 0;
  int customerLoginCallCount = 0;
  int loginCallCount = 0;
  int requestMagicLinkCallCount = 0;
  int verifyMagicLinkCallCount = 0;
  int checkSessionCallCount = 0;
  int logoutCallCount = 0;

  String? lastSendOtpPhone;
  String? lastSendOtpEmail;
  String? lastSendOtpName;
  String? lastVerifyOtpPhone;
  String? lastVerifyOtpCode;
  String? lastCustomerLoginEmail;
  String? lastCustomerLoginPhone;
  String? lastCustomerLoginPassword;
  String? lastLoginPhone;
  String? lastLoginEmail;
  String? lastLoginPassword;
  String? lastSignupPhone;
  String? lastSignupEmail;
  String? lastSignupName;
  String? lastSignupPassword;
  String? lastMagicLinkEmail;
  String? lastVerifyToken;

  UserModel? currentUser;

  @override
  Future<Result<String>> sendOtp({
    required String phone,
    String? email,
    String? name,
  }) async {
    sendOtpCallCount++;
    lastSendOtpPhone = phone;
    lastSendOtpEmail = email;
    lastSendOtpName = name;

    if (sendOtpResult != null) return sendOtpResult!;
    return Result.success('Mock OTP sent to $phone');
  }

  @override
  Future<Result<AuthResponseModel>> verifyOtp({
    required String phone,
    required String code,
  }) async {
    verifyOtpCallCount++;
    lastVerifyOtpPhone = phone;
    lastVerifyOtpCode = code;

    if (verifyOtpResult != null) return verifyOtpResult!;

    final user = UserModel(
      id: 'cust_1',
      phoneNumber: phone,
      fullName: 'Customer User',
      role: UserRole.customer,
    );
    currentUser = user;
    return Result.success(
      AuthResponseModel(user: user, token: 'mock_jwt_token'),
    );
  }

  @override
  Future<Result<String>> signupCustomer({
    required String fullName,
    required String email,
    required String phoneNumber,
    required String password,
  }) async {
    signupCallCount++;
    lastSignupPhone = phoneNumber;
    lastSignupEmail = email;
    lastSignupName = fullName;
    lastSignupPassword = password;

    if (signupCustomerResult != null) return signupCustomerResult!;

    return Result.success(
      'Account created successfully. You can now log in.',
    );
  }

  @override
  Future<Result<AuthResponseModel>> customerLogin({
    String? email,
    String? phoneNumber,
    required String password,
  }) async {
    customerLoginCallCount++;
    lastCustomerLoginEmail = email;
    lastCustomerLoginPhone = phoneNumber;
    lastCustomerLoginPassword = password;

    if (customerLoginResult != null) return customerLoginResult!;

    final user = UserModel(
      id: 'cust_1',
      phoneNumber: phoneNumber ?? '+966501234567',
      email: email ?? 'customer@example.com',
      fullName: 'Customer User',
      role: UserRole.customer,
    );
    currentUser = user;
    return Result.success(
      AuthResponseModel(user: user, token: 'mock_jwt_token'),
    );
  }

  @override
  Future<Result<AuthResponseModel>> login({
    String? phoneNumber,
    String? email,
    required String password,
  }) async {
    loginCallCount++;
    lastLoginPhone = phoneNumber;
    lastLoginEmail = email;
    lastLoginPassword = password;

    if (loginResult != null) return loginResult!;

    final user = UserModel(
      id: 'usr_1',
      phoneNumber: phoneNumber ?? '',
      email: email,
      fullName: 'Test User',
      role: UserRole.customer,
    );
    currentUser = user;
    return Result.success(
      AuthResponseModel(user: user, token: 'mock_jwt_token'),
    );
  }

  @override
  Future<Result<String>> requestAdminMagicLink({required String email}) async {
    requestMagicLinkCallCount++;
    lastMagicLinkEmail = email;

    if (requestMagicLinkResult != null) return requestMagicLinkResult!;
    return Result.success('Login link requested successfully');
  }

  @override
  Future<Result<AuthResponseModel>> verifyAdminMagicLink({
    required String token,
  }) async {
    verifyMagicLinkCallCount++;
    lastVerifyToken = token;

    if (verifyMagicLinkResult != null) return verifyMagicLinkResult!;

    final user = UserModel(
      id: 'admin_1',
      phoneNumber: '+96890000000',
      email: 'admin@esouq.com',
      fullName: 'Super Admin',
      role: UserRole.superAdmin,
    );
    currentUser = user;
    return Result.success(
      AuthResponseModel(user: user, token: 'mock_admin_jwt'),
    );
  }

  @override
  Future<Result<UserModel>> getCurrentUser() async {
    if (getCurrentUserResult != null) return getCurrentUserResult!;
    if (currentUser != null) return Result.success(currentUser!);
    return Result.failure(
      const UnauthorizedFailure(message: 'Not authenticated'),
    );
  }

  @override
  Future<Result<UserModel?>> checkSession() async {
    checkSessionCallCount++;
    if (checkSessionResult != null) return checkSessionResult!;
    return Result.success(currentUser);
  }

  Result<AuthResponseModel>? refreshTokenResult;
  int refreshTokenCallCount = 0;

  @override
  Future<Result<AuthResponseModel>> refreshToken() async {
    refreshTokenCallCount++;
    if (refreshTokenResult != null) return refreshTokenResult!;
    final user =
        currentUser ??
        const UserModel(
          id: 'cust_refresh_1',
          phoneNumber: '+966501234567',
          fullName: 'Customer',
          role: UserRole.customer,
        );
    return Result.success(
      AuthResponseModel(
        user: user,
        token: 'mock_refreshed_jwt_token',
        refreshToken: 'mock_new_refresh_token',
      ),
    );
  }

  Result<UserModel>? updateProfileResult;
  int updateProfileCallCount = 0;
  String? lastUpdateName;
  String? lastUpdateEmail;

  @override
  Future<Result<UserModel>> updateProfile({String? name, String? email}) async {
    updateProfileCallCount++;
    lastUpdateName = name;
    lastUpdateEmail = email;

    if (updateProfileResult != null) return updateProfileResult!;

    if (currentUser != null) {
      final updated = UserModel(
        id: currentUser!.id,
        phoneNumber: currentUser!.phoneNumber,
        fullName: name ?? currentUser!.fullName,
        email: email ?? currentUser!.email,
        role: currentUser!.role,
        isActive: currentUser!.isActive,
        storeId: currentUser!.storeId,
        address: currentUser!.address,
        createdAt: currentUser!.createdAt,
      );
      currentUser = updated;
      return Result.success(updated);
    }

    final fallback = UserModel(
      id: 'cust_updated',
      phoneNumber: '+966501234567',
      fullName: name ?? 'Updated Name',
      email: email,
      role: UserRole.customer,
    );
    currentUser = fallback;
    return Result.success(fallback);
  }

  Result<void>? deleteAccountResult;
  int deleteAccountCallCount = 0;

  @override
  Future<Result<void>> deleteAccount() async {
    deleteAccountCallCount++;
    if (deleteAccountResult != null) return deleteAccountResult!;
    currentUser = null;
    return Result.success(null);
  }

  @override
  Future<void> logout() async {
    logoutCallCount++;
    currentUser = null;
  }
}
