import 'package:flutter/material.dart';

/// Supported saved address label categories matching backend `UserAddress`.
const List<String> kAddressLabels = ['Home', 'Work', 'Other'];

/// Entity representing a customer's saved delivery address from `/users/me/addresses`.
class CustomerAddressModel {
  final String id;
  final String userId;
  final String label;
  final String address;
  final bool isDefault;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const CustomerAddressModel({
    required this.id,
    this.userId = '',
    required this.label,
    required this.address,
    this.isDefault = false,
    this.createdAt,
    this.updatedAt,
  });

  factory CustomerAddressModel.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value);
      }
      return null;
    }

    return CustomerAddressModel(
      id: json['id'] as String? ?? '',
      userId: json['userId'] as String? ?? json['user_id'] as String? ?? '',
      label: json['label'] as String? ?? 'Home',
      address: json['address'] as String? ?? '',
      isDefault:
          json['isDefault'] as bool? ?? json['is_default'] as bool? ?? false,
      createdAt: parseDate(json['createdAt'] ?? json['created_at']),
      updatedAt: parseDate(json['updatedAt'] ?? json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (userId.isNotEmpty) 'userId': userId,
      'label': label,
      'address': address,
      'isDefault': isDefault,
      if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    };
  }

  /// Returns an appropriate Material icon for standard `Home` / `Work` / `Other` labels.
  static IconData iconForLabel(String label) {
    switch (label.trim().toLowerCase()) {
      case 'home':
        return Icons.home_outlined;
      case 'work':
        return Icons.work_outline_rounded;
      default:
        return Icons.location_on_outlined;
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomerAddressModel &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          userId == other.userId &&
          label == other.label &&
          address == other.address &&
          isDefault == other.isDefault;

  @override
  int get hashCode =>
      id.hashCode ^
      userId.hashCode ^
      label.hashCode ^
      address.hashCode ^
      isDefault.hashCode;
}

/// Structured representation of a customer delivery address for form editing
/// and reverse-geocoded prefill while persisting cleanly in the single
/// backend `address` string field (max 500 chars).
class DeliveryAddressParts {
  final String building;
  final String street;
  final String landmark;

  const DeliveryAddressParts({
    this.building = '',
    required this.street,
    this.landmark = '',
  });

  static final RegExp _landmarkPattern = RegExp(
    r'\s*\(Landmark:\s*([^)]+)\)\s*$',
    caseSensitive: false,
  );

  /// Formats non-empty structured fields into a clean single delivery address string.
  static String format({
    String? building,
    required String street,
    String? landmark,
  }) {
    final cleanStreet = street.trim();
    final cleanBuilding = (building ?? '').trim();
    final cleanLandmark = (landmark ?? '').trim();

    if (cleanStreet.isEmpty && cleanBuilding.isEmpty && cleanLandmark.isEmpty) {
      return '';
    }

    final baseParts = <String>[];
    if (cleanBuilding.isNotEmpty &&
        !cleanStreet.toLowerCase().startsWith(cleanBuilding.toLowerCase())) {
      baseParts.add(cleanBuilding);
    }
    if (cleanStreet.isNotEmpty) {
      baseParts.add(cleanStreet);
    }

    var formatted = baseParts.join(', ');
    if (cleanLandmark.isNotEmpty &&
        !formatted.toLowerCase().contains(cleanLandmark.toLowerCase())) {
      formatted = formatted.isEmpty
          ? 'Landmark: $cleanLandmark'
          : '$formatted (Landmark: $cleanLandmark)';
    }

    if (formatted.length > 500) {
      formatted = formatted.substring(0, 500).trimRight();
    }
    return formatted;
  }

  /// Extracts landmark suffix (if formatted) and keeps street editable cleanly.
  static DeliveryAddressParts parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const DeliveryAddressParts(street: '');
    }

    var working = trimmed;
    var landmark = '';
    final match = _landmarkPattern.firstMatch(working);
    if (match != null) {
      landmark = (match.group(1) ?? '').trim();
      working = working.substring(0, match.start).trim();
    }

    return DeliveryAddressParts(street: working, landmark: landmark);
  }
}
