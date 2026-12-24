import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/constants/storage_keys.dart';
import '../../../core/storage/secure_storage.dart';
import '../domain/models/product_model.dart';

/// Shared local-persisted wishlist state notifier for customer browsing and WishlistScreen.
///
/// Stores serialized [ProductModel] snapshots in [SecureStorage] scoped by the
/// authenticated customer's ID (`esouq_wishlist_items_<userId>`) because the
/// backend does not expose wishlist APIs.
class WishlistNotifier extends ChangeNotifier {
  final SecureStorage? _secureStorage;
  final Future<String?> Function()? _userIdProvider;
  final List<ProductModel> _items = [];
  String? _userId;
  bool _loaded = false;

  WishlistNotifier({
    SecureStorage? secureStorage,
    String? userId,
    Future<String?> Function()? userIdProvider,
    List<ProductModel> initialItems = const [],
  }) : _secureStorage = secureStorage,
       _userId = _normalizeUserId(userId),
       _userIdProvider = userIdProvider {
    if (initialItems.isNotEmpty) {
      _items.addAll(initialItems);
    }
  }

  /// Storage key scoped to [userId] so different customer accounts stay isolated.
  static String storageKeyForUser(String userId) =>
      '${StorageKeys.wishlistItems}_${Uri.encodeComponent(userId.trim())}';

  static String? _normalizeUserId(String? raw) {
    final clean = raw?.trim();
    if (clean == null || clean.isEmpty || clean == 'null') return null;
    return clean;
  }

  UnmodifiableListView<ProductModel> get items => UnmodifiableListView(_items);

  int get count => _items.length;

  bool get isEmpty => _items.isEmpty;

  bool get isLoaded => _loaded;

  String? get activeUserId => _userId;

  bool contains(String productId) => _items.any((item) => item.id == productId);

  Future<String?> _resolveUserId({String? overrideUserId}) async {
    final explicit = _normalizeUserId(overrideUserId);
    if (explicit != null) {
      if (_userId != null && _userId != explicit) {
        _items.clear();
        _loaded = false;
      }
      _userId = explicit;
      return explicit;
    }

    if (_userId != null) return _userId;

    try {
      final provided = _normalizeUserId(await _userIdProvider?.call());
      if (provided != null) {
        _userId = provided;
        return provided;
      }
    } catch (_) {}

    final storage = _secureStorage;
    if (storage != null) {
      try {
        final stored = _normalizeUserId(
          await storage.read(key: StorageKeys.userId),
        );
        if (stored != null) {
          _userId = stored;
          return stored;
        }
      } catch (_) {}
    }

    return null;
  }

  /// Loads persisted wishlist products for the authenticated customer.
  Future<void> load({String? userId}) async {
    final resolvedUserId = await _resolveUserId(overrideUserId: userId);
    final storage = _secureStorage;
    if (storage == null || resolvedUserId == null) {
      _items.clear();
      _loaded = true;
      notifyListeners();
      return;
    }

    try {
      final raw = await storage.read(key: storageKeyForUser(resolvedUserId));
      _loaded = true;
      if (raw == null || raw.trim().isEmpty) {
        if (_items.isNotEmpty) {
          _items.clear();
          notifyListeners();
        }
        return;
      }

      final decoded = jsonDecode(raw);
      if (decoded is! List) return;

      final parsed = <ProductModel>[];
      final seenIds = <String>{};
      for (final entry in decoded) {
        if (entry is Map) {
          final map = Map<String, dynamic>.from(entry);
          final product = ProductModel.fromJson(map);
          if (product.id.isNotEmpty && seenIds.add(product.id)) {
            parsed.add(product);
          }
        }
      }

      _items
        ..clear()
        ..addAll(parsed);
      notifyListeners();
    } catch (_) {
      _loaded = true;
    }
  }

  /// Clears in-memory wishlist state on logout without deleting persisted user entries.
  void reset() {
    final hadItems = _items.isNotEmpty;
    _items.clear();
    _userId = null;
    _loaded = false;
    if (hadItems) {
      notifyListeners();
    }
  }

  /// Toggles [product] in the wishlist and returns `true` if now saved, `false` if removed.
  Future<bool> toggle(ProductModel product) async {
    if (product.id.isEmpty) return false;

    final existingIdx = _items.indexWhere((item) => item.id == product.id);
    final bool added;
    if (existingIdx >= 0) {
      _items.removeAt(existingIdx);
      added = false;
    } else {
      _items.insert(0, product);
      added = true;
    }

    notifyListeners();
    await _persist();
    return added;
  }

  /// Removes a product by ID from the wishlist if present.
  Future<void> remove(String productId) async {
    final before = _items.length;
    _items.removeWhere((item) => item.id == productId);
    if (_items.length != before) {
      notifyListeners();
      await _persist();
    }
  }

  /// Refreshes metadata of already-saved products when live catalog items load.
  Future<void> syncUpdatedProducts(List<ProductModel> latestProducts) async {
    if (_items.isEmpty || latestProducts.isEmpty) return;

    final byId = <String, ProductModel>{
      for (final p in latestProducts)
        if (p.id.isNotEmpty) p.id: p,
    };

    var changed = false;
    for (var i = 0; i < _items.length; i++) {
      final fresh = byId[_items[i].id];
      if (fresh != null && fresh != _items[i]) {
        _items[i] = fresh;
        changed = true;
      }
    }

    if (changed) {
      notifyListeners();
      await _persist();
    }
  }

  Future<void> _persist() async {
    final storage = _secureStorage;
    final resolvedUserId = await _resolveUserId();
    if (storage == null || resolvedUserId == null) return;

    try {
      final payload = jsonEncode(
        _items.map((item) => item.toJson()).toList(growable: false),
      );
      await storage.write(
        key: storageKeyForUser(resolvedUserId),
        value: payload,
      );
    } catch (_) {
      // Preserve in-memory wishlist state if local storage write fails.
    }
  }
}
