/// Keys used for secure credential and session storage.
abstract final class StorageKeys {
  static const String authToken = 'esouq_auth_token';
  static const String refreshToken = 'esouq_refresh_token';
  static const String userId = 'esouq_user_id';
  static const String userRole = 'esouq_user_role';
  static const String fcmToken = 'esouq_fcm_token';
  static const String notificationPermissionPrompted =
      'esouq_notif_permission_prompted';
  static const String locationPermissionPrompted =
      'esouq_location_permission_prompted';
  static const String themeMode = 'esouq_theme_mode';
  static const String wishlistItems = 'esouq_wishlist_items';
}
