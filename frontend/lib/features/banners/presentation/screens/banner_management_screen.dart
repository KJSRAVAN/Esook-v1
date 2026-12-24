import 'package:flutter/material.dart';

import '../../../../core/cache/banner_image_cache.dart';
import '../../../../core/cache/cached_banner_image.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../domain/models/banner_model.dart';
import '../../domain/repositories/banner_repository.dart';
import '../widgets/banner_form_dialog.dart';

/// Shared banner management screen for Super Admin (Global & Per-Store) and
/// Store Manager (Per-Store own store only).
class BannerManagementScreen extends StatefulWidget {
  final String? storeId;
  final String title;
  final BannerRepository bannerRepository;

  const BannerManagementScreen({
    super.key,
    this.storeId,
    required this.title,
    required this.bannerRepository,
  });

  @override
  State<BannerManagementScreen> createState() => _BannerManagementScreenState();
}

class _BannerManagementScreenState extends State<BannerManagementScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<BannerModel> _banners = const [];

  @override
  void initState() {
    super.initState();
    _loadBanners();
  }

  Future<void> _loadBanners() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await widget.bannerRepository.getManagedBanners(
      storeId: widget.storeId,
    );
    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _banners = BannerModel.sortForDisplay(result.dataOrNull ?? const []);
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage =
            result.failureOrNull?.message ?? 'Failed to load banners';
      });
    }
  }

  Future<void> _openCreateOrEditDialog({BannerModel? existing}) async {
    final saved = await BannerFormDialog.show(
      context,
      storeId: widget.storeId,
      bannerRepository: widget.bannerRepository,
      initialBanner: existing,
    );
    if (saved != null && mounted) {
      _loadBanners();
    }
  }

  Future<void> _toggleBannerActive(BannerModel banner) async {
    final result = await widget.bannerRepository.updateBanner(
      storeId: widget.storeId,
      bannerId: banner.id,
      isActive: !banner.isActive,
    );
    if (!mounted) return;

    if (result.isSuccess) {
      _loadBanners();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.failureOrNull?.message ?? 'Failed to update banner status',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _deleteBanner(BannerModel banner) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Banner'),
        content: Text(
          'Delete banner "${banner.title?.isNotEmpty == true ? banner.title : banner.id}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: Key('confirm_delete_banner_${banner.id}'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    final result = await widget.bannerRepository.deleteBanner(
      storeId: widget.storeId,
      bannerId: banner.id,
    );
    if (!mounted) return;

    if (result.isSuccess) {
      await BannerImageCache.instance.invalidate(
        banner.imageUrl,
        cacheVersion: banner.cacheVersion,
      );
      if (mounted) _loadBanners();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.failureOrNull?.message ?? 'Failed to delete banner',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  String _statusLabel(BannerModel banner) {
    switch (banner.scheduleStatus()) {
      case BannerScheduleStatus.active:
        return 'Active';
      case BannerScheduleStatus.inactive:
        return 'Inactive';
      case BannerScheduleStatus.scheduled:
        return 'Scheduled';
      case BannerScheduleStatus.expired:
        return 'Expired';
    }
  }

  String _dateSummary(BannerModel banner) {
    if (banner.startsAt == null && banner.endsAt == null) return '';
    final start = banner.startsAt != null
        ? 'Start: ${_formatDate(banner.startsAt!)}'
        : 'Start: Immediate';
    final end = banner.endsAt != null
        ? 'End: ${_formatDate(banner.endsAt!)}'
        : 'End: No expiry';
    return '$start · $end';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            key: const Key('banner_management_refresh_btn'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadBanners,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('add_banner_fab'),
        heroTag: 'banner_management_fab_${widget.storeId ?? 'global'}',
        onPressed: () => _openCreateOrEditDialog(),
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: const Text('Add Banner'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: AppColors.error, size: 42),
              const SizedBox(height: AppDimensions.spacingSm),
              Text(_errorMessage!, textAlign: TextAlign.center),
              const SizedBox(height: AppDimensions.spacingMd),
              ElevatedButton(
                onPressed: _loadBanners,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_banners.isEmpty) {
      return const Center(
        child: Text(
          'No banners created yet.\nTap Add Banner to create one.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 84),
      itemCount: _banners.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final banner = _banners[index];
        return Card(
          key: Key('managed_banner_card_${banner.id}'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 110,
                  width: double.infinity,
                  child: CachedBannerImage(
                    imageUrl: banner.imageUrl,
                    cacheVersion: banner.cacheVersion,
                    borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            banner.title?.isNotEmpty == true
                                ? banner.title!
                                : 'Untitled Banner',
                            style: AppTextStyles.titleMedium.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Sort: ${banner.sortOrder} · ${_statusLabel(banner)}',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (_dateSummary(banner).isNotEmpty)
                            Text(
                              _dateSummary(banner),
                              key: Key('managed_banner_dates_${banner.id}'),
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textTertiary,
                                fontSize: 11.5,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Switch(
                      key: Key('toggle_banner_${banner.id}'),
                      value: banner.isActive,
                      onChanged: (_) => _toggleBannerActive(banner),
                    ),
                    IconButton(
                      key: Key('edit_banner_${banner.id}'),
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: () =>
                          _openCreateOrEditDialog(existing: banner),
                    ),
                    IconButton(
                      key: Key('delete_banner_${banner.id}'),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: AppColors.error,
                      ),
                      onPressed: () => _deleteBanner(banner),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
