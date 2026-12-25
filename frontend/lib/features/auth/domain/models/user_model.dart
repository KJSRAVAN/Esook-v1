import 'user_role.dart';

/// User entity model aligned directly with backend User schema.
class UserModel {
  final String id;
  final String phoneNumber;
  final String? email;
  final String fullName;
  final UserRole role;
  final String? storeId;
  final String? address;
  final bool isPhoneVerified;
  final bool? isEmailVerified;
  final DateTime? emailVerifiedAt;
  final bool isActive;
  final DateTime? createdAt;

  String get name => fullName;
  String get phone => phoneNumber;
  bool get hasVerifiedEmail =>
      isEmailVerified == true || emailVerifiedAt != null;

  const UserModel({
    required this.id,
    required this.phoneNumber,
    this.email,
    required this.fullName,
    required this.role,
    this.storeId,
    this.address,
    this.isPhoneVerified = false,
    this.isEmailVerified,
    this.emailVerifiedAt,
    this.isActive = true,
    this.createdAt,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic raw) {
      if (raw is String && raw.trim().isNotEmpty) {
        return DateTime.tryParse(raw.trim());
      }
      return null;
    }

    bool? parseNullableBool(dynamic raw) {
      if (raw is bool) return raw;
      if (raw is String) {
        final lower = raw.trim().toLowerCase();
        if (lower == 'true') return true;
        if (lower == 'false') return false;
      }
      return null;
    }

    final parsedCreatedAt = parseDate(json['created_at'] ?? json['createdAt']);
    final parsedEmailVerifiedAt = parseDate(
      json['emailVerifiedAt'] ?? json['email_verified_at'],
    );
    final parsedEmailVerified = parseNullableBool(
      json['isEmailVerified'] ??
          json['is_email_verified'] ??
          json['emailVerified'] ??
          json['email_verified'],
    );

    return UserModel(
      id: json['id'] as String? ?? '',
      phoneNumber:
          json['phone_number'] as String? ?? json['phone'] as String? ?? '',
      email: json['email'] as String?,
      fullName: json['full_name'] as String? ?? json['name'] as String? ?? '',
      role: UserRole.fromString(json['role'] as String?),
      storeId: json['store_id'] as String? ?? json['storeId'] as String?,
      address: json['address'] as String?,
      isPhoneVerified:
          parseNullableBool(
            json['isPhoneVerified'] ?? json['is_phone_verified'],
          ) ??
          false,
      isEmailVerified: parsedEmailVerified,
      emailVerifiedAt: parsedEmailVerifiedAt,
      isActive: json['is_active'] as bool? ?? json['isActive'] as bool? ?? true,
      createdAt: parsedCreatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'phone_number': phoneNumber,
      if (email != null) 'email': email,
      'full_name': fullName,
      'role': role.value,
      if (storeId != null) 'store_id': storeId,
      if (address != null) 'address': address,
      'is_phone_verified': isPhoneVerified,
      if (isEmailVerified != null) 'is_email_verified': isEmailVerified,
      if (emailVerifiedAt != null)
        'email_verified_at': emailVerifiedAt?.toIso8601String(),
      'is_active': isActive,
      if (createdAt != null) 'created_at': createdAt?.toIso8601String(),
    };
  }

  UserModel copyWith({
    String? id,
    String? phoneNumber,
    String? email,
    String? fullName,
    UserRole? role,
    String? storeId,
    String? address,
    bool? isPhoneVerified,
    bool? isEmailVerified,
    DateTime? emailVerifiedAt,
    bool? isActive,
    DateTime? createdAt,
  }) {
    return UserModel(
      id: id ?? this.id,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      email: email ?? this.email,
      fullName: fullName ?? this.fullName,
      role: role ?? this.role,
      storeId: storeId ?? this.storeId,
      address: address ?? this.address,
      isPhoneVerified: isPhoneVerified ?? this.isPhoneVerified,
      isEmailVerified: isEmailVerified ?? this.isEmailVerified,
      emailVerifiedAt: emailVerifiedAt ?? this.emailVerifiedAt,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserModel &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          phoneNumber == other.phoneNumber &&
          email == other.email &&
          fullName == other.fullName &&
          role == other.role &&
          storeId == other.storeId &&
          address == other.address &&
          isPhoneVerified == other.isPhoneVerified &&
          isEmailVerified == other.isEmailVerified &&
          emailVerifiedAt == other.emailVerifiedAt &&
          isActive == other.isActive;

  @override
  int get hashCode =>
      id.hashCode ^
      phoneNumber.hashCode ^
      email.hashCode ^
      fullName.hashCode ^
      role.hashCode ^
      storeId.hashCode ^
      address.hashCode ^
      isPhoneVerified.hashCode ^
      isEmailVerified.hashCode ^
      emailVerifiedAt.hashCode ^
      isActive.hashCode;

  @override
  String toString() =>
      'UserModel(id: $id, phoneNumber: $phoneNumber, fullName: $fullName, role: ${role.value}, storeId: $storeId)';
}
