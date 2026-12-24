import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../core/cache/banner_image_cache.dart';
import '../../../../core/cache/cached_banner_image.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/external_url_helper.dart';
import '../../../../core/utils/file_picker/image_file_picker.dart';
import '../../../../core/utils/file_picker/image_upload_helper.dart';
import '../../domain/models/banner_model.dart';
import '../../domain/repositories/banner_repository.dart';

/// Shared dialog for creating or editing Global (`storeId == null`) and
/// Per-Store (`storeId != null`) banners.
class BannerFormDialog extends StatefulWidget {
  final String? storeId;
  final BannerRepository bannerRepository;
  final BannerModel? initialBanner;
  final Future<SelectedImageFile?> Function()? onPickImage;

  const BannerFormDialog({
    super.key,
    this.storeId,
    required this.bannerRepository,
    this.initialBanner,
    this.onPickImage,
  });

  static Future<BannerModel?> show(
    BuildContext context, {
    String? storeId,
    required BannerRepository bannerRepository,
    BannerModel? initialBanner,
    Future<SelectedImageFile?> Function()? onPickImage,
  }) {
    return showDialog<BannerModel>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BannerFormDialog(
        storeId: storeId,
        bannerRepository: bannerRepository,
        initialBanner: initialBanner,
        onPickImage: onPickImage,
      ),
    );
  }

  @override
  State<BannerFormDialog> createState() => _BannerFormDialogState();
}

class _BannerFormDialogState extends State<BannerFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _imageUrlController;
  late final TextEditingController _linkUrlController;
  late final TextEditingController _sortOrderController;

  late bool _isActive;
  DateTime? _startsAt;
  DateTime? _endsAt;
  SelectedImageFile? _pendingSelectedImage;
  bool _uploadFailed = false;
  bool _isUploadingImage = false;
  bool _isSubmitting = false;
  String? _errorMessage;

  bool get _isEdit => widget.initialBanner != null;

  @override
  void initState() {
    super.initState();
    final b = widget.initialBanner;
    _titleController = TextEditingController(text: b?.title ?? '');
    _imageUrlController = TextEditingController(text: b?.imageUrl ?? '');
    _linkUrlController = TextEditingController(text: b?.linkUrl ?? '');
    _sortOrderController = TextEditingController(
      text: '${b?.sortOrder ?? 0}',
    );
    _isActive = b?.isActive ?? true;
    _startsAt = b?.startsAt?.toLocal();
    _endsAt = b?.endsAt?.toLocal();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _imageUrlController.dispose();
    _linkUrlController.dispose();
    _sortOrderController.dispose();
    super.dispose();
  }

  Future<void> _handleUploadImage() async {
    setState(() {
      _errorMessage = null;
      _uploadFailed = false;
    });

    SelectedImageFile? picked;
    try {
      picked = widget.onPickImage != null
          ? await widget.onPickImage!()
          : await pickBannerImageFile();
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Failed to pick banner image: $e');
      return;
    }

    if (picked == null || !mounted) return;

    final validationError = ImageUploadHelper.validateImage(
      fileName: picked.name,
      fileBytes: picked.bytes,
      extensions: ImageUploadHelper.bannerAllowedExtensions,
    );
    if (validationError != null) {
      setState(() => _errorMessage = validationError);
      return;
    }

    setState(() {
      _pendingSelectedImage = picked;
      _uploadFailed = false;
    });
    await _uploadPickedImage(picked);
  }

  Future<void> _uploadPickedImage(SelectedImageFile picked) async {
    if (_isUploadingImage || _isSubmitting) return;
    setState(() {
      _isUploadingImage = true;
      _uploadFailed = false;
      _errorMessage = null;
    });

    final result = await widget.bannerRepository.uploadBannerImage(
      storeId: widget.storeId,
      fileBytes: picked.bytes,
      fileName: picked.name,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      final url = result.dataOrNull!;
      await BannerImageCache.instance.invalidate(url);
      if (!mounted) return;
      setState(() {
        _isUploadingImage = false;
        _uploadFailed = false;
        _pendingSelectedImage = null;
        _imageUrlController.text = url;
        _errorMessage = null;
      });
    } else {
      final rawMsg =
          result.failureOrNull?.message ?? 'Failed to upload banner image';
      setState(() {
        _isUploadingImage = false;
        _uploadFailed = true;
        _errorMessage = 'Image upload failed: $rawMsg';
      });
    }
  }

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final firstDate = DateTime(2020);
    final lastDate = DateTime(2035, 12, 31);
    var initial = (isStart ? _startsAt : _endsAt)?.toLocal() ?? now;
    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startsAt = DateTime(picked.year, picked.month, picked.day);
      } else {
        _endsAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          23,
          59,
          59,
          999,
        );
      }
      _errorMessage = null;
    });
  }

  Future<void> _handleSubmit() async {
    setState(() => _errorMessage = null);
    if (!_formKey.currentState!.validate()) return;

    if (_startsAt != null && _endsAt != null) {
      final startDay = DateTime(
        _startsAt!.year,
        _startsAt!.month,
        _startsAt!.day,
      );
      final endDay = DateTime(_endsAt!.year, _endsAt!.month, _endsAt!.day);
      if (endDay.isBefore(startDay) || _endsAt!.isBefore(_startsAt!)) {
        setState(() {
          _errorMessage = 'End date must be on or after the start date.';
        });
        return;
      }
    }

    final sortOrder = int.tryParse(_sortOrderController.text.trim()) ?? 0;
    final title = _titleController.text.trim();
    final imageUrl = _imageUrlController.text.trim();
    final linkUrl = _linkUrlController.text.trim();

    final initial = widget.initialBanner;
    final initialTitle = initial?.title?.trim() ?? '';
    final initialLink = initial?.linkUrl?.trim() ?? '';
    final initialImage = initial?.imageUrl.trim() ?? '';

    setState(() => _isSubmitting = true);

    final result = _isEdit
        ? await widget.bannerRepository.updateBanner(
            storeId: widget.storeId,
            bannerId: initial!.id,
            imageUrl: imageUrl == initialImage ? null : imageUrl,
            title: title.isEmpty ? null : title,
            linkUrl: linkUrl.isEmpty ? null : linkUrl,
            sortOrder: sortOrder,
            isActive: _isActive,
            startsAt: _startsAt,
            endsAt: _endsAt,
            clearTitle: title.isEmpty && initialTitle.isNotEmpty,
            clearLinkUrl: linkUrl.isEmpty && initialLink.isNotEmpty,
            clearStartsAt: _startsAt == null && initial.startsAt != null,
            clearEndsAt: _endsAt == null && initial.endsAt != null,
          )
        : await widget.bannerRepository.createBanner(
            storeId: widget.storeId,
            imageUrl: imageUrl,
            title: title.isEmpty ? null : title,
            linkUrl: linkUrl.isEmpty ? null : linkUrl,
            sortOrder: sortOrder,
            isActive: _isActive,
            startsAt: _startsAt,
            endsAt: _endsAt,
          );

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() => _isSubmitting = false);
      Navigator.of(context).pop(result.dataOrNull);
    } else {
      final rawMsg = result.failureOrNull?.message ?? 'Failed to save banner';
      final actionLabel = _isEdit ? 'Banner update' : 'Banner creation';
      setState(() {
        _isSubmitting = false;
        _errorMessage = '$actionLabel failed: $rawMsg';
      });
    }
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return 'Not set';
    final local = dt.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  Widget _buildDateRow({
    required Key pickKey,
    required Key clearKey,
    required String label,
    required IconData icon,
    required DateTime? value,
    required VoidCallback onPick,
    required VoidCallback onClear,
  }) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            key: pickKey,
            onPressed: _isSubmitting ? null : onPick,
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            icon: Icon(icon, size: 16),
            label: Text(
              '$label: ${_formatDate(value)}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (value != null)
          IconButton(
            key: clearKey,
            tooltip: 'Clear $label',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: _isSubmitting ? null : onClear,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusLg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingMd),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _isEdit ? 'Edit Banner' : 'Create Banner',
                          style: AppTextStyles.titleMedium.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: (_isSubmitting || _isUploadingImage)
                            ? null
                            : () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),

                  if (_errorMessage != null)
                    Container(
                      key: const Key('banner_form_error'),
                      margin: const EdgeInsets.only(
                        bottom: AppDimensions.spacingSm,
                      ),
                      padding: const EdgeInsets.all(AppDimensions.spacingSm),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusSm,
                        ),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                    ),

                  if (_imageUrlController.text.trim().isNotEmpty) ...[
                    SizedBox(
                      height: 110,
                      child: CachedBannerImage(
                        imageUrl: _imageUrlController.text.trim(),
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusSm,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spacingSm),
                  ] else if (_pendingSelectedImage != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                      child: SizedBox(
                        height: 110,
                        child: Image.memory(
                          Uint8List.fromList(_pendingSelectedImage!.bytes),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Center(
                            child: Text(_pendingSelectedImage!.name),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spacingXs),
                    Text(
                      'Selected file: ${_pendingSelectedImage!.name}',
                      key: const Key('banner_pending_file_label'),
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppDimensions.spacingSm),
                  ],

                  if (_pendingSelectedImage != null && _uploadFailed) ...[
                    ElevatedButton.icon(
                      key: const Key('banner_retry_upload_btn'),
                      onPressed: (_isSubmitting || _isUploadingImage)
                          ? null
                          : () => _uploadPickedImage(_pendingSelectedImage!),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 42),
                      ),
                      icon: _isUploadingImage
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(
                        _isUploadingImage
                            ? 'Retrying Upload...'
                            : 'Retry Upload (${_pendingSelectedImage!.name})',
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spacingXs),
                  ],

                  OutlinedButton.icon(
                    key: const Key('banner_upload_image_btn'),
                    onPressed: (_isSubmitting || _isUploadingImage)
                        ? null
                        : _handleUploadImage,
                    icon: _isUploadingImage
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(
                      _isUploadingImage
                          ? 'Uploading Banner Image...'
                          : (_pendingSelectedImage != null
                                ? 'Choose Different Image'
                                : 'Upload Banner Image (JPEG/PNG/WebP, max 5 MB)'),
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),

                  TextFormField(
                    key: const Key('banner_image_url_field'),
                    controller: _imageUrlController,
                    enabled: !_isSubmitting && !_isUploadingImage,
                    decoration: const InputDecoration(
                      labelText: 'Banner Image URL *',
                      hintText: 'https://...',
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (val) {
                      if (val == null || val.trim().isEmpty) {
                        return 'Banner image URL is required';
                      }
                      if (!ExternalUrlHelper.isSafeHttpUrl(val)) {
                        return 'Enter a valid HTTP/HTTPS image URL';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),

                  TextFormField(
                    key: const Key('banner_title_field'),
                    controller: _titleController,
                    enabled: !_isSubmitting,
                    decoration: const InputDecoration(
                      labelText: 'Title (optional)',
                      hintText: 'Weekend Fresh Deals',
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),

                  TextFormField(
                    key: const Key('banner_link_url_field'),
                    controller: _linkUrlController,
                    enabled: !_isSubmitting,
                    decoration: const InputDecoration(
                      labelText: 'Link URL (optional)',
                      hintText: 'https://esouqstore.com/offers',
                    ),
                    validator: (val) {
                      if (val != null &&
                          val.trim().isNotEmpty &&
                          !ExternalUrlHelper.isSafeHttpUrl(val)) {
                        return 'Link URL must start with http:// or https://';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),

                  TextFormField(
                    key: const Key('banner_sort_order_field'),
                    controller: _sortOrderController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Sort Order',
                      hintText: '0',
                    ),
                    validator: (val) {
                      if (val != null && val.trim().isNotEmpty) {
                        final parsed = int.tryParse(val.trim());
                        if (parsed == null) {
                          return 'Enter a valid whole number';
                        }
                        if (parsed < 0) {
                          return 'Sort order must be 0 or greater';
                        }
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),

                  _buildDateRow(
                    pickKey: const Key('banner_start_date_btn'),
                    clearKey: const Key('banner_clear_start_date_btn'),
                    label: 'Start Date (optional)',
                    icon: Icons.calendar_today_outlined,
                    value: _startsAt,
                    onPick: () => _pickDate(isStart: true),
                    onClear: () => setState(() => _startsAt = null),
                  ),
                  const SizedBox(height: AppDimensions.spacingXs),
                  _buildDateRow(
                    pickKey: const Key('banner_end_date_btn'),
                    clearKey: const Key('banner_clear_end_date_btn'),
                    label: 'End Date (optional)',
                    icon: Icons.event_outlined,
                    value: _endsAt,
                    onPick: () => _pickDate(isStart: false),
                    onClear: () => setState(() => _endsAt = null),
                  ),

                  SwitchListTile(
                    key: const Key('banner_active_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active Banner'),
                    value: _isActive,
                    onChanged: _isSubmitting
                        ? null
                        : (v) => setState(() => _isActive = v),
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),

                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: AppDimensions.spacingSm,
                    runSpacing: AppDimensions.spacingSm,
                    children: [
                      TextButton(
                        onPressed: (_isSubmitting || _isUploadingImage)
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                      ElevatedButton(
                        key: const Key('banner_submit_btn'),
                        onPressed: (_isSubmitting || _isUploadingImage)
                            ? null
                            : _handleSubmit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                        ),
                        child: Text(
                          _isSubmitting
                              ? 'Saving...'
                              : (_isEdit ? 'Save Banner' : 'Create Banner'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
