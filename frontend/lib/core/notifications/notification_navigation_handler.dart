import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../features/auth/domain/models/user_role.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/customer/data/repositories/order_repository_impl.dart';
import '../../features/customer/presentation/screens/customer_order_tracking_screen.dart';
import '../constants/storage_keys.dart';
import '../network/api_client.dart';
import '../routing/app_routes.dart';
import '../storage/secure_storage.dart';
import 'fcm_push_service.dart';
import 'notification_order_detail_screen.dart';

/// Parsed and validated deep-link target extracted from a push notification tap.
@immutable
class NotificationOrderTarget {
  final String orderId;
  final String? status;
  final String dedupeKey;

  const NotificationOrderTarget({
    required this.orderId,
    this.status,
    required this.dedupeKey,
  });

  static final RegExp _validOrderIdPattern = RegExp(r'^[A-Za-z0-9_-]{3,128}$');

  static NotificationOrderTarget? parse(PushNotificationMessage message) {
    final rawOrderId =
        message.data['orderId'] ?? message.data['order_id'];
    final orderId = rawOrderId?.toString().trim();
    if (orderId == null ||
        orderId.isEmpty ||
        !_validOrderIdPattern.hasMatch(orderId)) {
      return null;
    }

    final rawStatus = message.data['status']?.toString().trim();
    final status =
        (rawStatus != null && rawStatus.isNotEmpty) ? rawStatus : null;
    final msgId = message.messageId?.trim();
    final dedupeKey = (msgId != null && msgId.isNotEmpty)
        ? 'id:$msgId'
        : 'order:$orderId:${status ?? ''}';

    return NotificationOrderTarget(
      orderId: orderId,
      status: status,
      dedupeKey: dedupeKey,
    );
  }
}

/// Observes top-level Navigator transitions so terminated-app notification taps
/// wait for [SessionBootstrapScreen] to finish routing onto an authenticated role
/// shell before pushing the target order screen, and clears pending state on logout.
class NotificationNavigatorObserver extends NavigatorObserver {
  final ValueChanged<String?>? onTopRouteChanged;
  final VoidCallback? onRouteCleared;

  Route<dynamic>? _topRoute;

  NotificationNavigatorObserver({
    this.onTopRouteChanged,
    this.onRouteCleared,
  });

  String? get topRouteName => _topRoute?.settings.name;

  void _setTopRoute(Route<dynamic>? route) {
    _topRoute = route;
    onTopRouteChanged?.call(route?.settings.name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _setTopRoute(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (_topRoute == null || identical(oldRoute, _topRoute)) {
      _setTopRoute(newRoute);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (identical(route, _topRoute)) {
      _setTopRoute(previousRoute);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    if (identical(route, _topRoute)) {
      _setTopRoute(previousRoute);
    }
    onRouteCleared?.call();
  }
}

/// Coordinates safe, deduplicated, role-aware navigation when users tap a
/// background or terminated-app push notification.
class NotificationNavigationHandler {
  static const String orderDetailRoutePrefix = '/notifications/order/';
  static const Duration _duplicateWindow = Duration(seconds: 5);

  static const Set<String> _authenticatedShellRoutes = {
    AppRoutes.customerHome,
    AppRoutes.storeHome,
    AppRoutes.riderHome,
    AppRoutes.adminHome,
  };

  static const Set<String> _unauthenticatedRoutes = {
    AppRoutes.login,
    AppRoutes.signup,
    AppRoutes.staffLogin,
    AppRoutes.riderLogin,
    AppRoutes.adminMagicLink,
    AppRoutes.adminPending,
    AppRoutes.adminVerify,
  };

  final GlobalKey<NavigatorState> navigatorKey;
  final SecureStorage secureStorage;
  final ApiClient apiClient;
  final AuthRepository? authRepository;
  final Widget Function(
    BuildContext context,
    UserRole role,
    NotificationOrderTarget target,
  )? screenBuilder;

  late final NotificationNavigatorObserver navigatorObserver;

  PushNotificationMessage? _pendingColdStartMessage;
  final Set<String> _handledMessageIds = <String>{};
  String? _lastDispatchedKey;
  DateTime? _lastDispatchedAt;
  bool _isDispatching = false;

  NotificationNavigationHandler({
    required this.navigatorKey,
    required this.secureStorage,
    required this.apiClient,
    this.authRepository,
    this.screenBuilder,
  }) {
    navigatorObserver = NotificationNavigatorObserver(
      onTopRouteChanged: _onTopRouteChanged,
    );
  }

  @visibleForTesting
  bool get hasPendingMessage => _pendingColdStartMessage != null;

  void _onTopRouteChanged(String? routeName) {
    if (routeName == null) return;
    if (_unauthenticatedRoutes.contains(routeName)) {
      resetSession();
      return;
    }
    if (_authenticatedShellRoutes.contains(routeName) &&
        _pendingColdStartMessage != null) {
      final pending = _pendingColdStartMessage!;
      _pendingColdStartMessage = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(handleNotificationTap(pending));
      });
    }
  }

  /// Handles an incoming opened notification (from background tap or
  /// terminated-app initial message).
  Future<bool> handleNotificationTap(PushNotificationMessage message) async {
    final target = NotificationOrderTarget.parse(message);
    if (target == null) {
      _debugLog('Ignored notification tap with missing/invalid orderId.');
      return false;
    }

    if (_isDuplicate(message, target)) {
      _debugLog('Ignored duplicate notification tap (${target.dedupeKey}).');
      return false;
    }

    final topRoute = navigatorObserver.topRouteName;
    if (topRoute == null || topRoute == AppRoutes.initial) {
      // App is still on SessionBootstrapScreen on cold launch: queue until
      // authentication finishes routing to a role shell.
      _pendingColdStartMessage = message;
      return false;
    }

    if (_unauthenticatedRoutes.contains(topRoute)) {
      _debugLog('Ignored notification tap while on unauthenticated route.');
      return false;
    }

    if (topRoute == '$orderDetailRoutePrefix${target.orderId}') {
      _debugLog('Order ${target.orderId} detail route already active.');
      return false;
    }

    if (_isDispatching) return false;
    _isDispatching = true;

    try {
      final hasToken = await _hasValidAccessToken();
      if (!hasToken) {
        _debugLog('Ignored notification tap: user is not authenticated.');
        return false;
      }

      final role = await _resolveAuthenticatedRole();
      if (role == UserRole.unknown) {
        _debugLog('Ignored notification tap: user role is unknown.');
        return false;
      }

      final navState = navigatorKey.currentState;
      if (navState == null || !navState.mounted) {
        return false;
      }

      final routeName = '$orderDetailRoutePrefix${target.orderId}';
      _markDispatched(message, target);

      unawaited(
        navState.push<void>(
          MaterialPageRoute<void>(
            settings: RouteSettings(name: routeName),
            builder: (ctx) => _buildDestinationScreen(ctx, role, target),
          ),
        ),
      );
      return true;
    } finally {
      _isDispatching = false;
    }
  }

  Widget _buildDestinationScreen(
    BuildContext context,
    UserRole role,
    NotificationOrderTarget target,
  ) {
    if (screenBuilder != null) {
      return screenBuilder!(context, role, target);
    }

    switch (role) {
      case UserRole.customer:
        return CustomerOrderTrackingScreen(
          orderId: target.orderId,
          orderRepository: OrderRepositoryImpl(apiClient: apiClient),
        );
      case UserRole.storeStaff:
      case UserRole.storeManager:
      case UserRole.deliveryRider:
      case UserRole.superAdmin:
        return NotificationOrderDetailScreen(
          orderId: target.orderId,
          initialStatusHint: target.status,
          role: role,
          apiClient: apiClient,
        );
      case UserRole.unknown:
        return const SizedBox.shrink();
    }
  }

  bool _isDuplicate(
    PushNotificationMessage message,
    NotificationOrderTarget target,
  ) {
    final msgId = message.messageId?.trim();
    if (msgId != null && msgId.isNotEmpty && _handledMessageIds.contains(msgId)) {
      return true;
    }
    if (_lastDispatchedKey == target.dedupeKey &&
        _lastDispatchedAt != null &&
        DateTime.now().difference(_lastDispatchedAt!) < _duplicateWindow) {
      return true;
    }
    return false;
  }

  void _markDispatched(
    PushNotificationMessage message,
    NotificationOrderTarget target,
  ) {
    final msgId = message.messageId?.trim();
    if (msgId != null && msgId.isNotEmpty) {
      if (_handledMessageIds.length >= 50) {
        _handledMessageIds.remove(_handledMessageIds.first);
      }
      _handledMessageIds.add(msgId);
    }
    _lastDispatchedKey = target.dedupeKey;
    _lastDispatchedAt = DateTime.now();
  }

  Future<bool> _hasValidAccessToken() async {
    try {
      final token = await secureStorage.read(key: StorageKeys.authToken);
      return token != null &&
          token.trim().isNotEmpty &&
          token.trim() != 'null';
    } catch (_) {
      return false;
    }
  }

  Future<UserRole> _resolveAuthenticatedRole() async {
    try {
      final storedRole = await secureStorage.read(key: StorageKeys.userRole);
      final parsed = UserRole.fromString(storedRole);
      if (parsed != UserRole.unknown) {
        return parsed;
      }
    } catch (_) {}

    if (authRepository != null) {
      final userRes = await authRepository!.getCurrentUser();
      if (userRes.isSuccess && userRes.dataOrNull != null) {
        return userRes.dataOrNull!.role;
      }
    }
    return UserRole.unknown;
  }

  void resetSession() {
    _pendingColdStartMessage = null;
    _lastDispatchedKey = null;
    _lastDispatchedAt = null;
  }

  void _debugLog(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }
}
