/// Lifecycle visibility status computed from active flag and optional date window.
enum BannerScheduleStatus { active, inactive, scheduled, expired }

/// Domain model representing a global or per-store promotional banner.
class BannerModel {
  final String id;
  final String? title;
  final String imageUrl;
  final String? linkUrl;
  final int sortOrder;
  final bool isActive;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String? storeId;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const BannerModel({
    required this.id,
    this.title,
    required this.imageUrl,
    this.linkUrl,
    this.sortOrder = 0,
    this.isActive = true,
    this.startsAt,
    this.endsAt,
    this.storeId,
    this.createdAt,
    this.updatedAt,
  });

  /// Version token passed to [BannerImageCache] so updated banners invalidate cleanly.
  String? get cacheVersion =>
      updatedAt?.millisecondsSinceEpoch.toString() ??
      createdAt?.millisecondsSinceEpoch.toString();

  /// Computes whether this banner is active and within `[startsAt, endsAt]` at [at].
  BannerScheduleStatus scheduleStatus({DateTime? at}) {
    if (!isActive) return BannerScheduleStatus.inactive;
    final nowUtc = (at ?? DateTime.now()).toUtc();
    if (startsAt != null && nowUtc.isBefore(startsAt!.toUtc())) {
      return BannerScheduleStatus.scheduled;
    }
    if (endsAt != null && nowUtc.isAfter(endsAt!.toUtc())) {
      return BannerScheduleStatus.expired;
    }
    return BannerScheduleStatus.active;
  }

  /// True only when active and currently inside any configured date bounds.
  bool isCurrentlyVisible({DateTime? at}) =>
      scheduleStatus(at: at) == BannerScheduleStatus.active;

  /// Comparator sorting by `sortOrder` ascending, then `createdAt` descending.
  static int compareForDisplay(BannerModel a, BannerModel b) {
    final orderCompare = a.sortOrder.compareTo(b.sortOrder);
    if (orderCompare != 0) return orderCompare;

    final aCreated = a.createdAt?.millisecondsSinceEpoch;
    final bCreated = b.createdAt?.millisecondsSinceEpoch;
    if (aCreated != null && bCreated != null) {
      final createdCompare = bCreated.compareTo(aCreated);
      if (createdCompare != 0) return createdCompare;
    } else if (aCreated != null || bCreated != null) {
      return aCreated == null ? 1 : -1;
    }
    return a.id.compareTo(b.id);
  }

  /// Returns a newly sorted copy using [compareForDisplay].
  static List<BannerModel> sortForDisplay(Iterable<BannerModel> banners) {
    final list = banners.toList();
    list.sort(compareForDisplay);
    return list;
  }

  factory BannerModel.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic raw) {
      if (raw is String && raw.trim().isNotEmpty) {
        return DateTime.tryParse(raw.trim())?.toLocal();
      }
      return null;
    }

    int parseInt(dynamic raw) {
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      if (raw is String) return int.tryParse(raw) ?? 0;
      return 0;
    }

    return BannerModel(
      id: (json['id'] ?? json['bannerId'] ?? json['banner_id'] ?? '')
          .toString(),
      title: (json['title'] as String?)?.trim(),
      imageUrl:
          (json['imageUrl'] ?? json['image_url'] ?? '') as String? ?? '',
      linkUrl: (json['linkUrl'] ?? json['link_url']) as String?,
      sortOrder: parseInt(json['sortOrder'] ?? json['sort_order']),
      isActive:
          json['isActive'] as bool? ?? json['is_active'] as bool? ?? true,
      startsAt: parseDate(
        json['startsAt'] ??
            json['startDate'] ??
            json['starts_at'] ??
            json['start_date'],
      ),
      endsAt: parseDate(
        json['endsAt'] ??
            json['endDate'] ??
            json['ends_at'] ??
            json['end_date'],
      ),
      storeId: (json['storeId'] ?? json['store_id']) as String?,
      createdAt: parseDate(json['createdAt'] ?? json['created_at']),
      updatedAt: parseDate(json['updatedAt'] ?? json['updated_at']),
    );
  }
}
