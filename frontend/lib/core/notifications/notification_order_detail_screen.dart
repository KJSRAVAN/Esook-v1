import 'package:flutter/material.dart';

import '../../features/auth/domain/models/user_role.dart';
import '../../features/customer/domain/models/order_model.dart';
import '../../features/rider/data/repositories/rider_repository_impl.dart';
import '../../features/rider/domain/models/rider_order_model.dart';
import '../../features/rider/domain/repositories/rider_repository.dart';
import '../../features/rider/presentation/widgets/rider_order_card.dart';
import '../../features/store/data/repositories/store_orders_repository_impl.dart';
import '../../features/store/domain/repositories/store_orders_repository.dart';
import '../../features/store/presentation/widgets/store_order_details_sheet.dart';
import '../constants/app_constants.dart';
import '../network/api_client.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_text_styles.dart';

/// Role-scoped order detail destination opened from push notification taps
/// for Store Staff/Manager, Delivery Rider, and Super Admin accounts.
class NotificationOrderDetailScreen extends StatefulWidget {
  final String orderId;
  final String? initialStatusHint;
  final UserRole role;
  final ApiClient apiClient;
  final StoreOrdersRepository? storeOrdersRepository;
  final RiderRepository? riderRepository;

  const NotificationOrderDetailScreen({
    super.key,
    required this.orderId,
    this.initialStatusHint,
    required this.role,
    required this.apiClient,
    this.storeOrdersRepository,
    this.riderRepository,
  });

  @override
  State<NotificationOrderDetailScreen> createState() =>
      _NotificationOrderDetailScreenState();
}

class _NotificationOrderDetailScreenState
    extends State<NotificationOrderDetailScreen> {
  late final StoreOrdersRepository _storeOrdersRepo;
  late final RiderRepository _riderRepo;

  bool _isLoading = true;
  bool _isSubmittingRiderAction = false;
  String? _errorMessage;
  OrderModel? _storeOrder;
  RiderOrderModel? _riderOrder;

  @override
  void initState() {
    super.initState();
    _storeOrdersRepo =
        widget.storeOrdersRepository ??
        StoreOrdersRepositoryImpl(apiClient: widget.apiClient);
    _riderRepo =
        widget.riderRepository ?? RiderRepositoryImpl(apiClient: widget.apiClient);
    _loadOrder();
  }

  Future<void> _loadOrder() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    if (widget.role.isDeliveryRider) {
      await _loadRiderOrder();
      return;
    }

    final result = await _storeOrdersRepo.getOrderById(widget.orderId);
    if (!mounted) return;
    result.fold(
      onSuccess: (order) {
        setState(() {
          _storeOrder = order;
          _isLoading = false;
        });
      },
      onFailure: (failure) {
        setState(() {
          _errorMessage = failure.message;
          _isLoading = false;
        });
      },
    );
  }

  Future<void> _loadRiderOrder() async {
    RiderOrderModel? matched;
    String? error;

    final activeRes = await _riderRepo.getActiveOrder();
    if (!mounted) return;
    activeRes.fold(
      onSuccess: (active) {
        if (active != null && active.id == widget.orderId) {
          matched = active;
        }
      },
      onFailure: (f) => error ??= f.message,
    );

    if (matched == null) {
      final availRes = await _riderRepo.getAvailableOrders();
      if (!mounted) return;
      availRes.fold(
        onSuccess: (list) {
          for (final item in list) {
            if (item.id == widget.orderId) {
              matched = item;
              break;
            }
          }
        },
        onFailure: (f) => error ??= f.message,
      );
    }

    if (matched == null) {
      final historyRes = await _riderRepo.getHistory();
      if (!mounted) return;
      historyRes.fold(
        onSuccess: (list) {
          for (final item in list) {
            if (item.id == widget.orderId) {
              matched = item;
              break;
            }
          }
        },
        onFailure: (f) => error ??= f.message,
      );
    }

    if (!mounted) return;
    if (matched != null) {
      setState(() {
        _riderOrder = matched;
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage =
            error ??
            'Delivery #${_shortId(widget.orderId)} is no longer available or is assigned to another driver.';
        _isLoading = false;
      });
    }
  }

  Future<void> _handleRiderAction(RiderOrderModel order) async {
    if (_isSubmittingRiderAction) return;
    setState(() => _isSubmittingRiderAction = true);

    final result = order.status == RiderOrderStatus.ready
        ? await _riderRepo.acceptOrder(order.id)
        : await _riderRepo.markDelivered(order.id);

    if (!mounted) return;
    setState(() => _isSubmittingRiderAction = false);

    result.fold(
      onSuccess: (updated) {
        setState(() => _riderOrder = updated);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Order updated to ${updated.status.displayName}'),
            backgroundColor: AppColors.success,
          ),
        );
      },
      onFailure: (failure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failure.message),
            backgroundColor: AppColors.error,
          ),
        );
      },
    );
  }

  String _shortId(String id) {
    final trimmed = id.trim();
    if (trimmed.length <= 8) return trimmed.toUpperCase();
    return trimmed.substring(trimmed.length - 6).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('Order #${_shortId(widget.orderId)}'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadOrder,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
            if (widget.initialStatusHint != null &&
                widget.initialStatusHint!.isNotEmpty) ...[
              const SizedBox(height: AppDimensions.spacingMd),
              Text(
                'Loading order (${widget.initialStatusHint})...',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spacingXl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                size: 48,
                color: AppColors.textTertiary,
              ),
              const SizedBox(height: AppDimensions.spacingMd),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppDimensions.spacingLg),
              ElevatedButton.icon(
                onPressed: _loadOrder,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_riderOrder != null) {
      final order = _riderOrder!;
      String? actionLabel;
      if (order.status == RiderOrderStatus.ready) {
        actionLabel = 'Accept Delivery';
      } else if (order.status == RiderOrderStatus.outForDelivery) {
        actionLabel = 'Mark as Delivered';
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppDimensions.spacingMd),
        child: RiderOrderCard(
          order: order,
          actionLabel: actionLabel,
          isActionLoading: _isSubmittingRiderAction,
          onAction: actionLabel == null ? null : () => _handleRiderAction(order),
        ),
      );
    }

    final order = _storeOrder;
    if (order == null) {
      return const Center(child: Text('Order details unavailable.'));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppDimensions.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppDimensions.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          order.orderNumber?.isNotEmpty == true
                              ? 'Order ${order.orderNumber}'
                              : 'Order #${_shortId(order.id)}',
                          style: AppTextStyles.titleMedium.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Chip(
                        label: Text(order.status.displayName),
                        backgroundColor: AppColors.primaryLight,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),
                  if (order.storeName != null && order.storeName!.isNotEmpty)
                    Text(
                      'Store: ${order.storeName}',
                      style: AppTextStyles.bodyMedium,
                    ),
                  Text(
                    'Fulfillment: ${order.fulfillment.displayName} • ${order.paymentMethod.displayName}',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (order.deliveryAddress != null &&
                      order.deliveryAddress!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Address: ${order.deliveryAddress}',
                      style: AppTextStyles.bodySmall,
                    ),
                  ],
                  if (order.notes != null && order.notes!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Notes: ${order.notes}',
                      style: AppTextStyles.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.spacingSm),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppDimensions.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Items (${order.itemCount})',
                    style: AppTextStyles.titleMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacingSm),
                  if (order.items.isEmpty)
                    Text(
                      'No line items attached.',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    )
                  else
                    ...order.items.map(
                      (item) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text('${item.quantity}x ${item.name}'),
                            ),
                            Text(
                              '${item.subtotal.toStringAsFixed(2)} ${AppConstants.defaultCurrency}',
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const Divider(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${order.total.toStringAsFixed(2)} ${AppConstants.defaultCurrency}',
                        style: AppTextStyles.titleMedium.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (widget.role.isStoreStaff) ...[
            const SizedBox(height: AppDimensions.spacingMd),
            ElevatedButton.icon(
              key: const Key('notification_manage_store_order_btn'),
              onPressed: () async {
                final updated = await StoreOrderDetailsSheet.show(
                  context,
                  order: order,
                  ordersRepository: _storeOrdersRepo,
                );
                if (updated != null && mounted) {
                  setState(() => _storeOrder = updated);
                }
              },
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Manage Order Status'),
            ),
          ],
        ],
      ),
    );
  }
}
