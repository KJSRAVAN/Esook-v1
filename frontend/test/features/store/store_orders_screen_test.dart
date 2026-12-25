import 'dart:async';

import 'package:esouq/core/utils/result.dart';
import 'package:esouq/features/customer/domain/models/order_model.dart';
import 'package:esouq/features/store/domain/repositories/store_orders_repository.dart';
import 'package:esouq/features/store/presentation/screens/store_orders_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStoreOrdersRepository implements StoreOrdersRepository {
  final List<OrderModel> orders;
  final Map<String, Completer<Result<OrderModel>>> pendingUpdates = {};
  int updateCallCount = 0;

  _FakeStoreOrdersRepository(this.orders);

  @override
  Future<Result<List<OrderModel>>> getStoreOrders({
    required String storeId,
    String? status,
    int page = 1,
    int limit = 20,
  }) async {
    return Result.success(orders);
  }

  @override
  Future<Result<OrderModel>> getOrderById(String orderId) async {
    return Result.success(orders.firstWhere((o) => o.id == orderId));
  }

  @override
  Future<Result<OrderModel>> updateOrderStatus({
    required String orderId,
    required OrderStatus status,
    String? rejectedReason,
  }) {
    updateCallCount++;
    final completer = Completer<Result<OrderModel>>();
    pendingUpdates[orderId] = completer;
    return completer.future;
  }
}

void main() {
  testWidgets(
    'shows per-order loading state and disables only active order while updating',
    (tester) async {
      final order1 = const OrderModel(
        id: 'ord-1',
        orderNumber: 'ORD-101',
        customerId: 'cust-1',
        storeId: 'store-1',
        status: OrderStatus.pending,
        fulfillment: FulfillmentType.delivery,
        paymentMethod: PaymentMethod.cash,
        subtotal: 50,
        discount: 0,
        total: 50,
        items: [],
      );
      final order2 = const OrderModel(
        id: 'ord-2',
        orderNumber: 'ORD-102',
        customerId: 'cust-2',
        storeId: 'store-1',
        status: OrderStatus.pending,
        fulfillment: FulfillmentType.delivery,
        paymentMethod: PaymentMethod.cash,
        subtotal: 30,
        discount: 0,
        total: 30,
        items: [],
      );

      final repo = _FakeStoreOrdersRepository([order1, order2]);

      await tester.pumpWidget(
        MaterialApp(
          home: StoreOrdersScreen(
            storeId: 'store-1',
            ordersRepository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Accept on order 1
      await tester.tap(find.byKey(const Key('order_accept_btn_ord-1')));
      await tester.pump();

      // Order 1 buttons are disabled with a spinner; order 2 stays enabled
      final accept1 = tester.widget<ElevatedButton>(
        find.byKey(const Key('order_accept_btn_ord-1')),
      );
      final reject1 = tester.widget<OutlinedButton>(
        find.byKey(const Key('order_reject_btn_ord-1')),
      );
      final accept2 = tester.widget<ElevatedButton>(
        find.byKey(const Key('order_accept_btn_ord-2')),
      );

      expect(accept1.onPressed, isNull);
      expect(reject1.onPressed, isNull);
      expect(accept2.onPressed, isNotNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(repo.updateCallCount, equals(1));

      // Attempt duplicate tap on order 1 — ignored
      await tester.tap(find.byKey(const Key('order_accept_btn_ord-1')));
      await tester.pump();
      expect(repo.updateCallCount, equals(1));

      // Complete order 1 update
      repo.pendingUpdates['ord-1']!.complete(
        Result.success(order1.copyWith(status: OrderStatus.accepted)),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('store_order_card_ord-1')),
          matching: find.text('Accepted'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('order_prepare_btn_ord-1')), findsOneWidget);
    },
  );
}
