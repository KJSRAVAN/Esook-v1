import 'package:flutter/material.dart';

import '../../../../core/notifications/fcm_push_service.dart';
import '../../../banners/domain/repositories/banner_repository.dart';
import '../../domain/repositories/auth_repository.dart';

/// Pure Flutter InheritedWidget providing [AuthRepository], [FcmPushService], and [BannerRepository].
class AuthScope extends InheritedWidget {
  final AuthRepository repository;
  final FcmPushService? pushService;
  final BannerRepository? bannerRepository;

  const AuthScope({
    super.key,
    required this.repository,
    this.pushService,
    this.bannerRepository,
    required super.child,
  });

  /// Retrieves the [AuthRepository] from the nearest ancestor [AuthScope].
  static AuthRepository of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AuthScope>();
    if (scope == null) {
      throw StateError('No AuthScope found in widget tree.');
    }
    return scope.repository;
  }

  /// Retrieves the [AuthRepository] from the nearest ancestor [AuthScope], or null if not found.
  static AuthRepository? maybeOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AuthScope>();
    return scope?.repository;
  }

  /// Retrieves the [FcmPushService] from the nearest ancestor [AuthScope], or null if absent.
  static FcmPushService? pushServiceOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AuthScope>();
    return scope?.pushService;
  }

  /// Retrieves the [BannerRepository] from the nearest ancestor [AuthScope], or null if absent.
  static BannerRepository? bannerRepositoryOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AuthScope>();
    return scope?.bannerRepository;
  }

  @override
  bool updateShouldNotify(AuthScope oldWidget) =>
      repository != oldWidget.repository ||
      pushService != oldWidget.pushService ||
      bannerRepository != oldWidget.bannerRepository;
}
