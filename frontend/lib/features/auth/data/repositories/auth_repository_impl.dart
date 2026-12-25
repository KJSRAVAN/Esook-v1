import 'dart:async';

import '../../../../core/constants/storage_keys.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/notifications/fcm_push_service.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../domain/models/auth_response_model.dart';
import '../../domain/models/user_model.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/auth_repository.dart';

/// Concrete [AuthRepository] implementation communicating with backend endpoints and secure storage.
class AuthRepositoryImpl implements AuthRepository {
  final ApiClient _apiClient;
  final SecureStorage _secureStorage;
  final FcmPushService? _pushService;
  UserModel? _currentUser;

  AuthRepositoryImpl({
    required ApiClient apiClient,
    required SecureStorage secureStorage,
    FcmPushService? pushService,
  }) : _apiClient = apiClient,
       _secureStorage = secureStorage,
       _pushService = pushService;

  UserModel? get currentUser => _currentUser;

  @override
  Future<Result<String>> sendOtp({
    required String phone,
    String? email,
    String? name,
  }) async {
    try {
      final response = await _apiClient.post<dynamic>(
        '/auth/otp/send',
        body: {
          'phone': phone,
          if (email != null && email.isNotEmpty) 'email': email,
          if (name != null && name.isNotEmpty) 'name': name,
        },
      );

      String message = 'Verification code sent';
      final data = response.data;
      if (data is Map) {
        message = data['message']?.toString() ?? message;
      } else if (data is String && data.isNotEmpty) {
        message = data;
      }
      return Result.success(message);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(UnknownFailure(message: 'Failed to send OTP: $e'));
    }
  }

  @override
  Future<Result<AuthResponseModel>> verifyOtp({
    required String phone,
    required String code,
  }) async {
    try {
      final response = await _apiClient.post<Map<String, dynamic>>(
        '/auth/otp/verify',
        body: {'phone': phone, 'code': code},
      );

      final authResponse = AuthResponseModel.fromJson(response.data);
      if (authResponse.token.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.authToken,
          value: authResponse.token,
        );
      }
      if (authResponse.refreshToken != null &&
          authResponse.refreshToken!.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.refreshToken,
          value: authResponse.refreshToken!,
        );
      }
      if (authResponse.user.id.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.userId,
          value: authResponse.user.id,
        );
      }
      await _secureStorage.write(
        key: StorageKeys.userRole,
        value: authResponse.user.role.value,
      );

      _currentUser = authResponse.user;
      if (authResponse.token.isNotEmpty) {
        unawaited(_pushService?.syncAfterAuthentication());
      }
      return Result.success(authResponse);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to verify OTP: $e'),
      );
    }
  }

  @override
  Future<Result<String>> signupCustomer({
    required String fullName,
    required String email,
    required String phoneNumber,
    required String password,
  }) async {
    try {
      final response = await _apiClient.post<Map<String, dynamic>>(
        '/auth/customer/signup',
        body: {
          'name': fullName.trim(),
          'email': email.trim().toLowerCase(),
          'phone': phoneNumber.trim(),
          'password': password,
        },
      );

      final message = response.data['message'] as String? ??
          'Account created successfully.';
      return Result.success(message);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(UnknownFailure(message: 'Signup failed: $e'));
    }
  }

  @override
  Future<Result<AuthResponseModel>> customerLogin({
    String? email,
    String? phoneNumber,
    required String password,
  }) async {
    try {
      final body = <String, dynamic>{
        'password': password,
        if (email != null && email.trim().isNotEmpty)
          'email': email.trim().toLowerCase(),
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
          'phone': phoneNumber.trim(),
      };

      final response = await _apiClient.post<Map<String, dynamic>>(
        '/auth/customer/login',
        body: body,
      );

      final authResponse = AuthResponseModel.fromJson(response.data);
      if (authResponse.token.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.authToken,
          value: authResponse.token,
        );
      }
      if (authResponse.refreshToken != null &&
          authResponse.refreshToken!.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.refreshToken,
          value: authResponse.refreshToken!,
        );
      }
      if (authResponse.user.id.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.userId,
          value: authResponse.user.id,
        );
      }
      await _secureStorage.write(
        key: StorageKeys.userRole,
        value: authResponse.user.role.value,
      );

      _currentUser = authResponse.user;
      if (authResponse.token.isNotEmpty) {
        unawaited(_pushService?.syncAfterAuthentication());
      }
      return Result.success(authResponse);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Customer login failed: $e'),
      );
    }
  }

  @override
  Future<Result<AuthResponseModel>> login({
    String? phoneNumber,
    String? email,
    required String password,
  }) async {
    try {
      final body = <String, dynamic>{
        'password': password,
        if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
          'phone': phoneNumber.trim(),
      };

      final response = await _apiClient.post<Map<String, dynamic>>(
        '/auth/staff/login',
        body: body,
      );

      final authResponse = AuthResponseModel.fromJson(response.data);
      if (authResponse.token.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.authToken,
          value: authResponse.token,
        );
      }
      if (authResponse.refreshToken != null &&
          authResponse.refreshToken!.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.refreshToken,
          value: authResponse.refreshToken!,
        );
      }
      if (authResponse.user.id.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.userId,
          value: authResponse.user.id,
        );
      }
      await _secureStorage.write(
        key: StorageKeys.userRole,
        value: authResponse.user.role.value,
      );

      _currentUser = authResponse.user;
      if (authResponse.token.isNotEmpty) {
        unawaited(_pushService?.syncAfterAuthentication());
      }
      return Result.success(authResponse);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(UnknownFailure(message: 'Login failed: $e'));
    }
  }

  @override
  Future<Result<AuthResponseModel>> refreshToken() async {
    try {
      final storedRefreshToken = await _secureStorage.read(
        key: StorageKeys.refreshToken,
      );
      if (storedRefreshToken == null || storedRefreshToken.isEmpty) {
        return Result.failure(
          const UnauthorizedFailure(message: 'No refresh token stored'),
        );
      }

      final response = await _apiClient.post<Map<String, dynamic>>(
        '/auth/refresh',
        body: {'refreshToken': storedRefreshToken},
      );

      final newAccessToken =
          response.data['accessToken'] as String? ??
          response.data['token'] as String? ??
          '';
      final newRefreshToken =
          response.data['refreshToken'] as String? ?? storedRefreshToken;

      if (newAccessToken.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.authToken,
          value: newAccessToken,
        );
      }
      if (newRefreshToken.isNotEmpty) {
        await _secureStorage.write(
          key: StorageKeys.refreshToken,
          value: newRefreshToken,
        );
      }

      final user =
          _currentUser ??
          const UserModel(
            id: '',
            phoneNumber: '',
            fullName: '',
            role: UserRole.customer,
          );

      final authResponse = AuthResponseModel(
        user: user,
        token: newAccessToken,
        refreshToken: newRefreshToken,
      );
      return Result.success(authResponse);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to refresh token: $e'),
      );
    }
  }

  @override
  Future<Result<String>> requestAdminMagicLink({required String email}) async {
    return Result.failure(
      const ValidationFailure(
        message:
            'Magic link authentication is no longer supported. Please use staff/admin login.',
      ),
    );
  }

  @override
  Future<Result<AuthResponseModel>> verifyAdminMagicLink({
    required String token,
  }) async {
    return Result.failure(
      const ValidationFailure(
        message:
            'Magic link authentication is no longer supported. Please use staff/admin login.',
      ),
    );
  }

  @override
  Future<Result<UserModel>> getCurrentUser() async {
    try {
      final response = await _apiClient.get<Map<String, dynamic>>('/users/me');
      final userJson =
          response.data['user'] as Map<String, dynamic>? ?? response.data;
      final user = UserModel.fromJson(userJson);
      _currentUser = user;
      if (user.id.isNotEmpty) {
        await _secureStorage.write(key: StorageKeys.userId, value: user.id);
      }

      return Result.success(user);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to fetch user profile: $e'),
      );
    }
  }

  @override
  Future<Result<UserModel?>> checkSession() async {
    String? token;
    try {
      token = await _secureStorage.read(key: StorageKeys.authToken);
    } catch (_) {
      // Storage corrupted, Keystore reset, or unreadable -> purge corrupted storage and treat as no session
      try {
        await _secureStorage.deleteAll();
      } catch (_) {}
      _currentUser = null;
      return Result.success(null);
    }

    if (token == null || token.trim().isEmpty || token.trim() == 'null') {
      _currentUser = null;
      return Result.success(null);
    }

    final userResult = await getCurrentUser();
    if (userResult.isSuccess) {
      unawaited(_pushService?.syncAfterAuthentication());
      return Result.success(userResult.dataOrNull);
    }

    final failure = userResult.failureOrNull;
    // Temporary network or server error -> retain session and allow user to retry
    if (failure is NetworkFailure || failure is ServerFailure) {
      return Result.failure(failure!);
    }

    // Invalid, expired, unauthenticated, forbidden, or corrupted profile payload:
    // Safely clear credentials and route cleanly to login
    await logout();
    return Result.success(null);
  }

  @override
  Future<Result<UserModel>> updateProfile({String? name, String? email}) async {
    try {
      final trimmedName = name?.trim();
      final trimmedEmail = email?.trim().toLowerCase();
      final body = <String, dynamic>{
        if (trimmedName != null && trimmedName.isNotEmpty) 'name': trimmedName,
        if (trimmedEmail != null && trimmedEmail.isNotEmpty)
          'email': trimmedEmail,
      };

      final response = await _apiClient.patch<Map<String, dynamic>>(
        '/users/me',
        body: body,
      );

      final userJson =
          response.data['user'] as Map<String, dynamic>? ?? response.data;
      final updatedUser = UserModel.fromJson(userJson);
      _currentUser = updatedUser;

      return Result.success(updatedUser);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to update profile: $e'),
      );
    }
  }

  @override
  Future<Result<void>> deleteAccount() async {
    try {
      await _apiClient.delete<dynamic>('/users/me');
      await _clearLocalSession();
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(AppFailure.fromException(e));
    } catch (e) {
      return Result.failure(
        UnknownFailure(message: 'Failed to delete account: $e'),
      );
    }
  }

  Future<void> _clearLocalSession() async {
    await _pushService?.clearSession();
    await _secureStorage.delete(key: StorageKeys.authToken);
    await _secureStorage.delete(key: StorageKeys.refreshToken);
    await _secureStorage.delete(key: StorageKeys.userId);
    await _secureStorage.delete(key: StorageKeys.userRole);
    await _secureStorage.delete(key: StorageKeys.wishlistItems);
    _currentUser = null;
  }

  @override
  Future<void> logout() async {
    String? fcmToken;
    try {
      fcmToken = await _pushService?.getCurrentTokenForLogout();
    } catch (_) {
      // Best-effort FCM lookup; must not prevent logout
    }
    try {
      await _pushService?.unregisterTokenBeforeLogout();
    } catch (_) {
      // Best-effort FCM cleanup; must not prevent logout
    }
    try {
      final refreshToken = await _secureStorage.read(
        key: StorageKeys.refreshToken,
      );
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await _apiClient.post<dynamic>(
          '/auth/logout',
          body: {
            'refreshToken': refreshToken,
            if (fcmToken != null && fcmToken.isNotEmpty) 'fcmToken': fcmToken,
          },
        );
      }
    } catch (_) {
      // Best-effort server notification; local credentials must always be cleared
    } finally {
      await _clearLocalSession();
    }
  }
}
