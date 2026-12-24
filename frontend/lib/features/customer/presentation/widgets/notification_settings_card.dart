import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/notifications/fcm_push_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_theme.dart';

/// Account Settings card separating real OS notification permission status
/// (with lifecycle-aware refresh and Settings recovery) from in-app preferences.
class NotificationSettingsCard extends StatefulWidget {
  final FcmPushService? pushService;

  const NotificationSettingsCard({super.key, this.pushService});

  @override
  State<NotificationSettingsCard> createState() =>
      _NotificationSettingsCardState();
}

class _NotificationSettingsCardState extends State<NotificationSettingsCard>
    with WidgetsBindingObserver {
  NotificationPermissionState _status =
      NotificationPermissionState.unavailable;
  bool _isChecking = false;
  bool _isActionInProgress = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachAndRefresh(widget.pushService);
  }

  @override
  void didUpdateWidget(covariant NotificationSettingsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pushService != widget.pushService) {
      oldWidget.pushService?.permissionStateNotifier.removeListener(
        _onServiceStatusChanged,
      );
      _attachAndRefresh(widget.pushService);
    }
  }

  void _attachAndRefresh(FcmPushService? service) {
    if (service == null) {
      _status = NotificationPermissionState.unavailable;
      return;
    }
    service.permissionStateNotifier.addListener(_onServiceStatusChanged);
    unawaited(_refreshStatus(syncTokenIfGranted: false));
  }

  void _onServiceStatusChanged() {
    final service = widget.pushService;
    if (!mounted || service == null) return;
    setState(() {
      _status = service.permissionStateNotifier.value;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.pushService != null) {
      unawaited(_refreshStatus(syncTokenIfGranted: true));
    }
  }

  Future<void> _refreshStatus({required bool syncTokenIfGranted}) async {
    final service = widget.pushService;
    if (service == null) return;

    if (mounted) {
      setState(() => _isChecking = true);
    }

    final nextState = syncTokenIfGranted
        ? await service.refreshPermissionAndSyncToken()
        : await service.refreshPermissionStatus();

    if (!mounted) return;
    setState(() {
      _status = nextState;
      _isChecking = false;
    });
  }

  Future<void> _handleEnablePressed() async {
    final service = widget.pushService;
    if (service == null || _isActionInProgress) return;

    setState(() => _isActionInProgress = true);
    final nextState = await service.enableNotifications();
    if (!mounted) return;
    setState(() {
      _status = nextState;
      _isActionInProgress = false;
    });
  }

  Future<void> _handleOpenSettingsPressed() async {
    final service = widget.pushService;
    if (service == null || _isActionInProgress) return;

    setState(() => _isActionInProgress = true);
    await service.openNotificationSettings();
    if (!mounted) return;
    setState(() => _isActionInProgress = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.pushService?.permissionStateNotifier.removeListener(
      _onServiceStatusChanged,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badge = _badgeStyle(_status);

    return Card(
      key: const Key('notification_permission_card'),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(color: context.borderSubtleColor),
      ),
      color: context.surfaceBgColor,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: context.primarySoftBgColor,
                    borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                  ),
                  child: Icon(
                    Icons.notifications_outlined,
                    size: 19,
                    color: context.primaryAccentTextColor,
                  ),
                ),
                const SizedBox(width: AppDimensions.spacingSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Notification Settings',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.textPrimaryColor,
                        ),
                      ),
                      Text(
                        _statusDescription(_status),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: context.textSecondaryColor,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  key: const Key('notification_permission_status_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: badge.backgroundColor,
                    borderRadius: BorderRadius.circular(
                      AppDimensions.radiusFull,
                    ),
                  ),
                  child: Text(
                    badge.label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: badge.textColor,
                    ),
                  ),
                ),
              ],
            ),

            if (_status == NotificationPermissionState.denied) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: ElevatedButton.icon(
                  key: const Key('enable_notifications_button'),
                  onPressed: (_isActionInProgress || _isChecking)
                      ? null
                      : _handleEnablePressed,
                  icon: const Icon(
                    Icons.notifications_active_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _isActionInProgress
                        ? 'Requesting...'
                        : 'Enable Notifications',
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ] else if (_status ==
                NotificationPermissionState.permanentlyDenied) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: OutlinedButton.icon(
                  key: const Key('open_device_settings_button'),
                  onPressed: _isActionInProgress
                      ? null
                      : _handleOpenSettingsPressed,
                  icon: const Icon(Icons.settings_outlined, size: 16),
                  label: const Text(
                    'Open Device Settings',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    side: const BorderSide(color: AppColors.primary),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 8),
            const Divider(height: 1),
            const SizedBox(height: 6),

            // In-app preferences separated cleanly from device permission
            Row(
              key: const Key('notification_order_updates_row'),
              children: [
                const Icon(
                  Icons.local_shipping_outlined,
                  size: 14,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _status == NotificationPermissionState.granted
                        ? 'Order Updates: Active via push notifications'
                        : 'Order Updates: Requires device permission',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            const Row(
              key: Key('notification_promotions_row'),
              children: [
                Icon(
                  Icons.campaign_outlined,
                  size: 14,
                  color: AppColors.textTertiary,
                ),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Promotional Alerts: Not configured on server',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textTertiary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _statusDescription(NotificationPermissionState state) {
    switch (state) {
      case NotificationPermissionState.granted:
        return 'Push alerts enabled on this device';
      case NotificationPermissionState.denied:
        return 'Disabled — tap Enable for order updates';
      case NotificationPermissionState.permanentlyDenied:
        return 'Blocked in Android Settings';
      case NotificationPermissionState.unavailable:
        return 'Unavailable on this platform/build';
    }
  }

  ({String label, Color backgroundColor, Color textColor}) _badgeStyle(
    NotificationPermissionState state,
  ) {
    switch (state) {
      case NotificationPermissionState.granted:
        return (
          label: 'Enabled',
          backgroundColor: const Color(0xFFD1FAE5),
          textColor: const Color(0xFF059669),
        );
      case NotificationPermissionState.denied:
        return (
          label: 'Denied',
          backgroundColor: const Color(0xFFFEF3C7),
          textColor: const Color(0xFFB45309),
        );
      case NotificationPermissionState.permanentlyDenied:
        return (
          label: 'Blocked in Settings',
          backgroundColor: const Color(0xFFFEE2E2),
          textColor: AppColors.error,
        );
      case NotificationPermissionState.unavailable:
        return (
          label: 'Unavailable',
          backgroundColor: AppColors.background,
          textColor: AppColors.textTertiary,
        );
    }
  }
}
